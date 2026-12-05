# Smart Access Controller on the PYNQ-Z2

EC234AI Analysis and Design of Digital Circuits (RVCE) project-based learning.

A keypad door controller in Verilog with programmable credentials, lockout after repeated failures,
single-use temporary codes (typed or PRBS-generated), tamper detection and a silent duress code.
It runs on the **PYNQ-Z2** (Zynq XC7Z020) using only the board's buttons, switches and LEDs, and a
**live PC dashboard** watches and drives the FPGA over Ethernet.

**How to run it on the board: [docs/RUN_ON_PYNQ.md](docs/RUN_ON_PYNQ.md)** · **How to test it: [docs/TEST_CHECKLIST.md](docs/TEST_CHECKLIST.md)**

Quick version, all from Command Prompt in `C:\sac` (board booted from the PYNQ SD card, Ethernet cable to the PC,
PC set to 192.168.2.1):
```
vivado\build_overlay.bat      & rem Vivado in batch mode -> board\sac.bit + board\sac.hwh
deploy_to_board.bat           & rem copies them to the board, opens the dashboard, starts the bridge
```

![Dashboard](docs/dashboard_rtl_sim.png)
*(screenshot taken against the RTL simulation; on the board the badge reads LIVE FPGA)*

## Architecture

```
 PC (browser)                  PYNQ-Z2 board
 dashboard/index.html  <---->  ARM cores: Linux + board/sac_server.py   (HTTP/JSON, port 8765)
   keypad, board twin,           |  AXI4-Lite (GP0), base 0x43C0_0000
   FSM, logic analyzer,          v
   attack lab                  FPGA fabric: rtl/sac_overlay_top.v
                                 register map, hardware event logger (64-entry FIFO with
                                 FPGA millisecond timestamps), key injection, glitch generator
                               rtl/sac_board_core.v
                                 btn_conditioner (sync + debounce) -> button_keypad
                                 smart_access_controller (FSM core) -> status_display -> rgb_pwm
                                 BTN0-3, SW0-1, LD0-3, LD4/LD5 RGB
```

## Board controls

| Part | Role |
|---|---|
| BTN1 / BTN2 | dial a digit 0-9 (shown in binary on LD0-LD3) / enter it |
| BTN3 / BTN0 | `#` enter / `*` clear. `* * #` = duress. Hold BTN0 3 s = reset |
| SW0 | admin key (up = login, down = exit) |
| SW1 | enclosure lid (up = tamper) |
| LD4 | door status colour |
| LD5 | digits typed, admin command, temp code alive |

Admin menu (after admin login, command digit + `#`): `1-4` add user 1-4, `5-8` delete user 1-4,
`9` temporary code (`#` alone = random), `0` change admin code. Default admin code `1234`.
Demo timings: unlock 5 s, lockout 15 s after 3 failures, temp code 60 s.

## Folders

| Folder | Contents |
|---|---|
| `rtl/` | Verilog. The original keypad design plus the board files (`sac_board_core`, `sac_pynq_top`, `sac_overlay_top`, `button_keypad`, `btn_conditioner`, `status_display`, `rgb_pwm`, `pulse_stretch`) |
| `tb/` | 12 self-checking testbenches; `sh run_all.sh` runs them in Icarus Verilog |
| `constraints/` | PYNQ-Z2 pin files for the two builds |
| `vivado/` | `build_standalone.tcl` (no processor) and `build_overlay.tcl` (block design for the dashboard), each with a `.bat` that runs Vivado in batch mode from Command Prompt |
| `board/` | `sac_server.py` + `run_server.sh`, copied to the board with `sac.bit` and `sac.hwh` |
| `dashboard/` | the PC dashboard (one HTML file, no install) |
| `sim_bridge/` | runs the RTL in Icarus behind the same server for development (`sac_server.py --sim`) |
| `docs/` | run guide, original keypad design notes |
| `deploy_to_board.bat` | copies the bridge and bitstream to the board over SSH, opens the dashboard and starts the bridge |

## Verification

- All 12 testbenches pass in Icarus Verilog 12: the original 11 (including the 39-check system test)
  and `tb_sac_overlay` (56 checks: board buttons, PC keys over AXI, admin menu, lockout, temp code,
  glitch filter, duress, event logger, resets).
- Both tops synthesize with Yosys `synth_xilinx`.
- The dashboard was tested in Chrome against the RTL running in simulation.
- Not yet verified: the Vivado build scripts and the run on the physical board.

## Changes to the original keypad files

`smart_access_controller.v` gained a `tick` clock enable for its timers and extra status outputs;
`tamper_detect.v` a `ce` input; `code_buffer.v` a `count_o` output. Existing testbenches tie the new
inputs to 1, so all original results are unchanged.
