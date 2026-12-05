# Running the smart access controller on the PYNQ-Z2

There are two ways to run the design. **Part B** is an optional quick check that needs only the board and a
USB cable. **Part C** is the full demo with the PC dashboard and can be done straight after Part A, entirely
from Command Prompt.

| | Part B: standalone | Part C: dashboard |
|---|---|---|
| Bitstream | `build/sac_standalone.bit` | `board/sac.bit` + `board/sac.hwh` |
| Needs | board, micro-USB cable | board, micro-USB cable, PYNQ microSD card, Ethernet cable |
| Boot jumper JP1 | JTAG | SD |
| Programmed by | Vivado Hardware Manager | Python on the board (`sac_server.py`) |

## Part A: get the code (Windows)

1. Install [Git for Windows](https://git-scm.com/download/win) if you do not have it.
2. Open **Command Prompt** and clone into a short path (Vivado fails on long paths and paths with spaces or OneDrive):
   ```
   cd C:\
   git clone https://github.com/vij-ship-it/smart-access-controller-pynq.git sac
   ```
   The project is now in `C:\sac`. (Or use GitHub's **Code → Download ZIP** and unzip it to `C:\sac`.)
3. Vivado 2026.1 must have **Zynq-7000** device support installed (the xc7z020 is in the free edition).

## Part B: standalone test (no Linux, about 15 minutes)

**B1. Build the bitstream.**
Start Vivado 2026.1. At the bottom of the start page, open the **Tcl Console** and type:
```
cd C:/sac/vivado
source build_standalone.tcl
```
Wait for `DONE: C:/sac/build/sac_standalone.bit` (5 to 10 minutes). Use forward slashes in the path.

> If Vivado stops with an error saying a program was blocked, Windows Smart App Control is blocking
> Vivado's tools (it blocked `xvlog` on this PC before). Build on a college lab PC instead.

**B2. Set up the board.**
- Set the boot jumper **JP1 to JTAG**.
- Set the power jumper to **USB**.
- Connect the micro-USB cable to the **PROG/UART** port and turn the power switch on.

**B3. Program the FPGA.**
In Vivado: **Flow Navigator → Open Hardware Manager → Open Target → Auto Connect**, then
**Program Device**, choose `C:/sac/build/sac_standalone.bit`, click **Program**.

**B4. Try it on the board.** Start with both switches down. LD4 breathes white (armed).

How to type a digit: press **BTN1** that many times (LD0-LD3 show the digit in binary), then press **BTN2**.
For 0, just press BTN2. **BTN3** is `#` (enter), **BTN0** is `*` (clear).

1. **Admin login:** flip **SW0 up** (LD4 blinks magenta), type `1 2 3 4`, press BTN3. LD4 turns solid magenta.
2. **Add user 1:** type the command digit `1`, press BTN3 (LD5 turns green), type `2 5 8 0`, press BTN3.
3. **Exit admin:** flip **SW0 down**.
4. **Unlock:** type `2 5 8 0`, press BTN3. LD4 is green for 5 s and LD0-LD3 sweep.
5. **Lockout:** enter a wrong code three times. LD4 blinks red and LD0-LD3 count down 15 s.
6. **Tamper:** flip **SW1 up**. LD4/LD5 strobe red and blue and LD0-LD3 chase. Flip SW1 down, then type
   the admin code `1 2 3 4` + BTN3 to clear it (you are now in admin mode: flip SW0 up and down to exit).
7. **Duress:** press BTN0, BTN0, BTN3 (`* * #`). It looks like an ordinary deny. Log in as admin and
   LD5 flashes white to warn that a duress code was used.
8. **Reset:** hold BTN0 for 3 seconds.

## Part C: the PC dashboard (all from Command Prompt)

Everything here runs from **Command Prompt**; the Vivado window never opens. Vivado still builds the
bitstream, but in batch mode. On this PC Vivado is installed at
`D:\Program_Files\AMDDesignTools\2026.1\Vivado`.

**C1. Build the dashboard bitstream** (10 to 15 minutes):
```
cd /d C:\sac
vivado\build_overlay.bat
```
The script finds Vivado, runs it in batch mode and ends with `BUILD OK: board\sac.bit and board\sac.hwh`.
The full log is saved in `C:\sac\vivado\build_overlay.log`. If you prefer to type the Vivado command yourself:
```
cd /d C:\sac\vivado
D:\Program_Files\AMDDesignTools\2026.1\Vivado\bin\vivado.bat -mode batch -nojournal -log build_overlay.log -source build_overlay.tcl
```
Check the two output files exist:
```
dir C:\sac\board\sac.bit C:\sac\board\sac.hwh
```

> If the build stops because a program was blocked, Windows Smart App Control is blocking Vivado's tools
> (it blocked `xvlog` on this PC before). Build on a college lab PC instead and copy `board\sac.bit` and
> `board\sac.hwh` back.

**C2. Prepare the SD card** (skip if your card already boots PYNQ).
Download the PYNQ-Z2 image from [pynq.io/boards](https://www.pynq.io/boards.html), write it to a microSD card
(8 GB or more) with [balenaEtcher](https://etcher.balena.io/), and insert the card into the board.

**C3. Boot the board.**
- Set **JP1 to SD**.
- Connect an **Ethernet cable** from the board straight to your PC.
- Power on and wait about a minute. When Linux has booted, LD0-LD3 flash.

**C4. Give your PC an address on the board's network.** Open Command Prompt **as Administrator**
(Start, type `cmd`, right-click, Run as administrator):
```
netsh interface show interface
netsh interface ipv4 set address name="Ethernet" static 192.168.2.1 255.255.255.0
ping 192.168.2.99
```
Use the name the first command shows for your wired adapter if it is not `Ethernet`. You should get replies
from 192.168.2.99. (To undo this later: `netsh interface ipv4 set address name="Ethernet" dhcp`.)

The remaining steps work in a normal Command Prompt.

**C5 + C6 + C7 in one go (recommended):**
```
cd /d C:\sac
deploy_to_board.bat
```
It copies the five files to `/home/xilinx/sac` on the board, opens the dashboard in your browser and starts
the bridge. Answer `yes` the first time SSH asks about the board's key, and type the password `xilinx`
each time it is asked (two or three times). Then go to C7 and click Connect.

Or do the same steps by hand:

**C5. Copy the files to the board** (password `xilinx`):
```
ssh xilinx@192.168.2.99 "mkdir -p /home/xilinx/sac"
scp C:\sac\board\sac_server.py C:\sac\board\run_server.sh C:\sac\board\index.html C:\sac\board\sac.bit C:\sac\board\sac.hwh xilinx@192.168.2.99:/home/xilinx/sac/
```

**C6. Start the bridge on the board** (password `xilinx` for SSH, then again for sudo):
```
ssh -t xilinx@192.168.2.99 "cd /home/xilinx/sac && sudo bash run_server.sh"
```
After a few seconds you should see:
```
Smart access controller bridge
  hardware : PYNQ-Z2 xc7z020, AXI @ 0x43C00000, bitstream sac.bit
  design   : 0x5AC20261  unlock 5000 ms, lockout 15000 ms, temp code 60000 ms
  serving  : http://0.0.0.0:8765
```
Leave this window open: the FPGA is now programmed and LD4 breathes white. Ctrl+C stops it.

**C7. Open the dashboard** from a second Command Prompt window:
```
start "" C:\sac\dashboard\index.html
```
Check the address box says `192.168.2.99:8765` and click **Connect**. The badge at the top turns green:
**LIVE FPGA · PYNQ-Z2**. If the browser cannot connect from the local file, run
`start http://192.168.2.99:8765` instead: the board serves the same page.

**C8. Check that the board and the dashboard are linked.**
- Press BTN1 on the board: the button lights up on the dashboard's board picture, the event log shows `BOARD`, and a pulse appears in the logic analyzer.
- Click keys on the dashboard keypad: the real LEDs react and the log shows `PC`.
- Flip SW1: the dashboard shows the tamper alarm and plays a siren.

For a full test of every feature, with the expected result on the board and on the dashboard for each
step, use [TEST_CHECKLIST.md](TEST_CHECKLIST.md).

## Part D: demo for the evaluators (about 5 minutes)

1. Show the green **LIVE FPGA** badge and the **Hardware proof** card: design ID read from the FPGA, FPGA uptime, Zynq die temperature, raw registers changing.
2. **Programmable credentials:** Admin console → Add user 1, code 2580 → Run on the FPGA. Watch the FSM diagram go ADMIN_AUTH → CHECK → ADMIN → PROG.
3. **Physical unlock:** let an evaluator type 2580 on the board buttons. The dashboard door opens and the countdown ring runs.
4. **Lockout:** Attack lab → Launch attack. The hardware locks out after 3 tries; the card shows how long a full brute force would take.
5. **Temporary code:** Admin console → Temporary code (random). The board plays the code on LD0-LD3 and the dashboard shows it. Use it once (green), then again (denied).
6. **Tamper:** glitch injector at 3 ms (rejected by the filter), then 15 ms (alarm latched). Or flip SW1 on the board.
7. **Duress:** Send `* * #`. The board shows a normal deny; only the dashboard raises the silent alarm.
8. Click **Export VCD for GTKWave** and open the file in GTKWave to show the real hardware events as waveforms.

## Stopping

Press Ctrl+C in the window running the bridge. Before switching the board off, run
`ssh -t xilinx@192.168.2.99 "sudo shutdown -h now"` and wait for the LEDs to stop.

## Troubleshooting

| Problem | Fix |
|---|---|
| `ping 192.168.2.99` fails | Check the cable and the static IP from C4. Wait a full minute after power-on. |
| `ssh` or `scp` is not recognized | Settings > System > Optional features > add **OpenSSH Client**. |
| SSH says the host key changed (new SD image) | Run `ssh-keygen -R 192.168.2.99` and try again. |
| `build_overlay.bat` cannot find Vivado | Run it as `set VIVADO_BAT=<path to vivado.bat>` then `vivado\build_overlay.bat`. |
| `Wrong design ID` | `sac.bit` and `sac.hwh` are missing, old, or from the standalone build. Re-copy them from `C:\sac\board`. |
| `Overlay() failed ... loading the bitstream directly` | The PYNQ image is older than Vivado 2026.1. The script falls back on its own; carry on. |
| `run_server.sh: $'\r': command not found` | The file got Windows line endings. On the board run `sed -i 's/\r$//' run_server.sh`. |
| Dashboard says NO LINK | Is the bridge window still running? Try `start http://192.168.2.99:8765/api/state`. |
| `BUILD FAILED` | Look for the first `ERROR:` line in `C:\sac\vivado\build_overlay.log` and send it over. |
| Vivado: program blocked | Smart App Control. Build on another PC. |
| Vivado: path too long | Clone to `C:\sac` as in Part A. |

## Practising without the board

In WSL (Ubuntu) with Icarus Verilog installed (`sudo apt install iverilog`):
```
cd /mnt/c/sac
python3 board/sac_server.py --sim
```
Then open `http://localhost:8765`. The dashboard runs against the real RTL in simulation and shows an orange
**RTL SIMULATION** badge so it is never confused with the hardware.
