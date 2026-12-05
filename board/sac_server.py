#!/usr/bin/env python3
"""
sac_server.py - bridge between the FPGA and the PC dashboard.

Runs ON the PYNQ-Z2 (Linux on the Zynq ARM cores). It loads the bitstream
(sac.bit + sac.hwh), reads and writes the controller's AXI4-Lite registers
50 times a second, drains the hardware event logger, and serves the state to
the dashboard on the PC over the Ethernet cable (HTTP + JSON on port 8765).

    On the board:   sudo -E python3 sac_server.py            (see run_server.sh)
    On a PC/WSL:    python3 sac_server.py --sim               (RTL in Icarus, no board)

Only the Python standard library is used (plus the 'pynq' package that is
already installed on the PYNQ image).
"""
import argparse
import collections
import glob
import json
import os
import random
import shutil
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

HERE = os.path.dirname(os.path.abspath(__file__))

# ---------------- register map (must match rtl/sac_overlay_top.v) ----------------
R = dict(ID=0x00, VERSION=0x04, UNLOCK_MS=0x08, LOCK_MS=0x0C, TEMP_MS=0x10, CLK_HZ=0x14,
         STATUS=0x18, IO=0x1C, RGB4=0x20, RGB5=0x24, UPTIME=0x28, UNLOCK_LEFT=0x2C,
         LOCK_LEFT=0x30, TEMP_LEFT=0x34, TEMP_CODE=0x38, EVT_STAT=0x3C, EVT_TS=0x40,
         EVT_DATA=0x44, KEY=0x48, CTRL=0x4C, GLITCH=0x50, SCRATCH=0x54, PRESSES=0x58)
POLL = ['STATUS', 'IO', 'RGB4', 'RGB5', 'UPTIME', 'UNLOCK_LEFT', 'LOCK_LEFT', 'TEMP_LEFT',
        'TEMP_CODE', 'EVT_STAT', 'CTRL', 'PRESSES', 'SCRATCH']
DESIGN_ID = 0x5AC20261
KEY_STAR, KEY_HASH, KEY_ADMIN, KEY_EXIT, KEY_DIAL, KEY_NEXT = 10, 11, 12, 13, 14, 15
S_IDLE, S_GRANT, S_LOCKOUT = 0, 3, 5


# =============================================================================
# Hardware back ends
# =============================================================================
class PynqBackend:
    """The real FPGA: PYNQ Overlay + MMIO on the AXI GP0 port."""
    source = 'fpga'

    def __init__(self, bitfile):
        from pynq import MMIO
        if not os.path.exists(bitfile):
            sys.exit('Bitstream not found: %s (copy sac.bit and sac.hwh next to this script)' % bitfile)
        addr = None
        try:
            from pynq import Overlay
            self.overlay = Overlay(bitfile)            # loads sac.bit, reads sac.hwh
            for name, ip in self.overlay.ip_dict.items():
                if name.startswith('sac'):
                    addr = ip['phys_addr']
                    break
        except Exception as e:
            # Fallback if this PYNQ version cannot parse a .hwh from a newer Vivado:
            # download the bitstream directly and set FCLK0 to 100 MHz ourselves.
            print('Overlay() failed (%s); loading the bitstream directly' % e)
            from pynq import Bitstream
            Bitstream(bitfile).download()
            try:
                from pynq.ps import Clocks
                Clocks.fclk0_mhz = 100
            except Exception as ce:
                print('Could not set FCLK0 (%s); continuing' % ce)
        if addr is None:
            addr = 0x43C00000          # address set in vivado/build_overlay.tcl
        self.addr = addr
        self.mmio = MMIO(addr, 0x100)
        self.name = 'PYNQ-Z2 xc7z020, AXI @ 0x%08X, bitstream %s' % (addr, os.path.basename(bitfile))

    def read(self, off):
        return int(self.mmio.read(off)) & 0xFFFFFFFF

    def write(self, off, val):
        self.mmio.write(off, int(val) & 0xFFFFFFFF)

    def set_inputs(self, value):
        raise RuntimeError('physical inputs exist only on the board')

    def close(self):
        pass


class SimBackend:
    """RTL-in-the-loop: sac_overlay_top running in Icarus Verilog (sim_bridge/tb_bridge.v).
    Design time is kept in step with wall-clock time (10 clocks = 1 ms)."""
    source = 'sim'
    CLK_HZ = 10000

    def __init__(self, root):
        vvp = os.path.join(root, 'sim', 'tb_bridge')
        srcs = sorted(glob.glob(os.path.join(root, 'rtl', '*.v'))) + \
            [os.path.join(root, 'sim_bridge', 'tb_bridge.v')]
        if not shutil.which('iverilog'):
            sys.exit('iverilog not found (sudo apt install iverilog)')
        os.makedirs(os.path.dirname(vvp), exist_ok=True)
        subprocess.check_call(['iverilog', '-g2005', '-o', vvp] + srcs)
        self.p = subprocess.Popen(['vvp', '-n', vvp], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, text=True, bufsize=1)
        assert self.p.stdout.readline().strip() == 'READY'
        self.lock = threading.Lock()
        self.t0 = time.time()
        self.inputs = 0
        self.name = 'Icarus Verilog RTL simulation of sac_overlay_top (no FPGA)'
        threading.Thread(target=self._clock, daemon=True).start()

    def _cmd(self, line):
        self.p.stdin.write(line + '\n')
        self.p.stdin.flush()
        return self.p.stdout.readline().strip()

    def _clock(self):
        # keep design time equal to wall-clock time (the testbench counts clocks)
        while True:
            time.sleep(0.005)
            with self.lock:
                self._cmd('T %d' % int((time.time() - self.t0) * self.CLK_HZ))

    def read(self, off):
        with self.lock:
            r = self._cmd('R %x' % off)
        return int(r.split()[1], 16)

    def write(self, off, val):
        with self.lock:
            self._cmd('W %x %x' % (off, val & 0xFFFFFFFF))

    def set_inputs(self, value):
        with self.lock:
            self.inputs = value & 0x3F
            self._cmd('I %x' % self.inputs)

    def close(self):
        try:
            self.p.stdin.write('Q\n')
            self.p.stdin.flush()
        except Exception:
            pass


# =============================================================================
# Bridge: polling, event log, commands
# =============================================================================
def die_sensors():
    """Zynq on-chip XADC (Linux iio driver): die temperature and VCCINT."""
    out = {}
    for dev in glob.glob('/sys/bus/iio/devices/iio:device*'):
        try:
            if 'xadc' not in open(os.path.join(dev, 'name')).read():
                continue

            def rd(f):
                return float(open(os.path.join(dev, f)).read())
            if os.path.exists(os.path.join(dev, 'in_temp0_raw')):
                out['temp_c'] = round((rd('in_temp0_raw') + rd('in_temp0_offset')) *
                                      rd('in_temp0_scale') / 1000.0, 1)
            for f in glob.glob(os.path.join(dev, 'in_voltage*_vccint_raw')):
                scale = f.replace('_raw', '_scale')
                out['vccint_v'] = round(rd(os.path.basename(f)) *
                                        rd(os.path.basename(scale)) / 1000.0, 3)
        except Exception:
            pass
    return out


class Bridge:
    def __init__(self, hw):
        self.hw = hw
        self.lock = threading.RLock()          # one register transaction at a time
        self.events = collections.deque(maxlen=20000)
        self.seq = 0
        self.regs = {}
        self.sensors = {}
        self.poll_hz = 0.0
        self.attack = {'running': False}
        self.keyq = collections.deque()
        self.keyq_cv = threading.Condition()
        self.ctrl = 0
        with self.lock:
            ident = hw.read(R['ID'])
            if ident != DESIGN_ID:
                sys.exit('Wrong design ID 0x%08X: is sac.bit loaded?' % ident)
            self.cfg = {k: hw.read(R[k]) for k in ('VERSION', 'UNLOCK_MS', 'LOCK_MS', 'TEMP_MS', 'CLK_HZ')}
            hw.write(R['CTRL'], 0x4)            # clear the hardware event FIFO
        self.cfg['design_id'] = '0x%08X' % ident
        self.cfg['max_fail'] = (self.cfg['VERSION'] >> 8) & 0xFF
        threading.Thread(target=self._poll, daemon=True).start()
        threading.Thread(target=self._keys, daemon=True).start()
        threading.Thread(target=self._sensors, daemon=True).start()

    # ---------------- register helpers ----------------
    def rd(self, name):
        with self.lock:
            return self.hw.read(R[name])

    def wr(self, name, val):
        with self.lock:
            self.hw.write(R[name], val)

    # ---------------- polling ----------------
    def _poll(self):
        n, t_rate = 0, time.time()
        while True:
            t = time.time()
            with self.lock:
                regs = {k: self.hw.read(R[k]) for k in POLL}
                waiting = regs['EVT_STAT'] & 0x7F
                new = []
                for _ in range(min(waiting, 64)):
                    ts = self.hw.read(R['EVT_TS'])
                    d = self.hw.read(R['EVT_DATA'])       # reading this pops the FIFO
                    new.append((ts, d))
            with self.keyq_cv:
                for ts, d in new:
                    self.seq += 1
                    self.events.append({'seq': self.seq, 't': ts, 'd': d})
                self.regs = regs
            n += 1
            if t - t_rate >= 1.0:
                self.poll_hz = round(n / (t - t_rate), 1)
                n, t_rate = 0, t
            time.sleep(max(0.0, 0.02 - (time.time() - t)))

    def _sensors(self):
        while True:
            self.sensors = die_sensors()
            time.sleep(1.0)

    # ---------------- key sequences ----------------
    def queue_keys(self, codes, gap_ms=60):
        with self.keyq_cv:
            for c in codes:
                self.keyq.append((int(c) & 0xF, gap_ms))
            self.keyq_cv.notify()

    def _keys(self):
        while True:
            with self.keyq_cv:
                while not self.keyq:
                    self.keyq_cv.wait()
                code, gap = self.keyq.popleft()
            self.wr('KEY', code)
            time.sleep(gap / 1000.0)

    # ---------------- attack lab: brute force against the hardware ----------------
    def run_attack(self, max_attempts):
        a = {'running': True, 'attempts': 0, 'tried': [], 'result': None,
             'start_ms': self.rd('UPTIME'), 'lock_ms': self.cfg['LOCK_MS'],
             'max_fail': self.cfg['max_fail']}
        self.attack = a
        while self.rd('STATUS') & 0xF not in (S_IDLE,):
            time.sleep(0.05)
            if not a['running']:
                return
        while a['running'] and a['attempts'] < max_attempts:
            code = '%04d' % random.randrange(10000)
            for ch in code:
                self.wr('KEY', int(ch))
                time.sleep(0.015)
            self.wr('KEY', KEY_HASH)
            time.sleep(0.03)
            st = self.rd('STATUS') & 0xF
            a['attempts'] += 1
            a['tried'].append(code)
            if st == S_GRANT:
                a['result'] = 'cracked'
                break
            if st == S_LOCKOUT:
                a['result'] = 'locked'
                a['locked_after'] = a['attempts']
                a['lock_at_ms'] = self.rd('UPTIME')
                break
            time.sleep(0.03)
        a['running'] = False
        if a['result'] is None:
            a['result'] = 'stopped'

    # ---------------- commands from the dashboard ----------------
    def command(self, c):
        cmd = c.get('cmd')
        if cmd == 'key':
            self.queue_keys([c['code']], 0)
        elif cmd == 'keys':
            self.queue_keys(c['codes'], int(c.get('gap_ms', 60)))
        elif cmd == 'tamper':
            self.ctrl = 1 if c.get('on') else 0
            self.wr('CTRL', self.ctrl)
        elif cmd == 'glitch':
            self.wr('GLITCH', max(1, min(1000, int(c['ms']))))
        elif cmd == 'reset':
            self.wr('CTRL', self.ctrl | 0x2)
        elif cmd == 'attack':
            if not self.attack.get('running'):
                threading.Thread(target=self.run_attack,
                                 args=(int(c.get('max', 30)),), daemon=True).start()
        elif cmd == 'attack_stop':
            self.attack['running'] = False
        elif cmd == 'scratch':
            self.wr('SCRATCH', int(c['value']))
        elif cmd == 'sim_input':
            self.hw.set_inputs(int(c['value']))
        else:
            return {'ok': False, 'error': 'unknown command %r' % cmd}
        return {'ok': True}

    def snapshot(self, since):
        with self.keyq_cv:
            regs = dict(self.regs)
            ev = [e for e in self.events if e['seq'] > since] if since >= 0 else list(self.events)[-500:]
        return {'ok': True, 'source': self.hw.source, 'name': self.hw.name, 'cfg': self.cfg,
                'regs': regs, 'events': ev[-2000:], 'seq': self.seq, 'attack': self.attack,
                'sensors': self.sensors, 'poll_hz': self.poll_hz, 'server_time': time.time()}


# =============================================================================
# HTTP server (CORS enabled so the dashboard can be opened as a local file)
# =============================================================================
def make_handler(bridge, dash_file):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def _send(self, code, body, ctype='application/json'):
            data = body if isinstance(body, bytes) else json.dumps(body).encode()
            self.send_response(code)
            self.send_header('Content-Type', ctype)
            self.send_header('Content-Length', str(len(data)))
            self.send_header('Access-Control-Allow-Origin', '*')
            self.send_header('Access-Control-Allow-Headers', 'Content-Type')
            self.send_header('Access-Control-Allow-Private-Network', 'true')
            self.send_header('Cache-Control', 'no-store')
            self.end_headers()
            self.wfile.write(data)

        def do_OPTIONS(self):
            self._send(204, b'', 'text/plain')

        def do_GET(self):
            u = urlparse(self.path)
            if u.path == '/api/state':
                since = int(parse_qs(u.query).get('since', ['-1'])[0])
                self._send(200, bridge.snapshot(since))
            elif u.path in ('/', '/index.html') and dash_file and os.path.exists(dash_file):
                self._send(200, open(dash_file, 'rb').read(), 'text/html; charset=utf-8')
            else:
                self._send(404, {'ok': False, 'error': 'not found'})

        def do_POST(self):
            if urlparse(self.path).path != '/api/cmd':
                return self._send(404, {'ok': False})
            n = int(self.headers.get('Content-Length', 0))
            try:
                c = json.loads(self.rfile.read(n) or b'{}')
                self._send(200, bridge.command(c))
            except Exception as e:                       # report, keep serving
                self._send(400, {'ok': False, 'error': str(e)})
    return Handler


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--bit', default=os.path.join(HERE, 'sac.bit'), help='bitstream (needs sac.hwh beside it)')
    ap.add_argument('--port', type=int, default=8765)
    ap.add_argument('--sim', action='store_true', help='use the RTL in Icarus instead of the FPGA')
    ap.add_argument('--root', default=os.path.dirname(HERE), help='project root (for --sim)')
    args = ap.parse_args()

    hw = SimBackend(args.root) if args.sim else PynqBackend(args.bit)
    bridge = Bridge(hw)
    dash = os.path.join(args.root, 'dashboard', 'index.html')
    if not os.path.exists(dash):
        dash = os.path.join(HERE, 'index.html')
    srv = ThreadingHTTPServer(('0.0.0.0', args.port), make_handler(bridge, dash))
    print('Smart access controller bridge')
    print('  hardware : %s' % hw.name)
    print('  design   : %s  unlock %d ms, lockout %d ms, temp code %d ms'
          % (bridge.cfg['design_id'], bridge.cfg['UNLOCK_MS'], bridge.cfg['LOCK_MS'], bridge.cfg['TEMP_MS']))
    print('  serving  : http://0.0.0.0:%d   (open dashboard/index.html on the PC)' % args.port)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        hw.close()


if __name__ == '__main__':
    main()
