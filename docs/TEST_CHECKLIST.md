# Test checklist: board buttons and dashboard

Run these after Part C of [RUN_ON_PYNQ.md](RUN_ON_PYNQ.md), with the bridge running and the dashboard badge
green (**LIVE FPGA**). The whole list takes about 15 minutes. Each test says what to do and what you should
see **on the board** and **on the dashboard**. Tick it off if both match.

## Before you start

- Both switches **down** (SW0 = admin key, SW1 = lid). LD4 breathes white: the door is locked and ready.
- Demo timings: door open **5 s**, lockout **15 s** after **3** wrong codes, temporary code lives **60 s**.
- Default admin code **1234**. No user codes exist after a reset.
- To start over at any point: hold **BTN0 for 3 s**, or click **Soft reset core** in the Attack lab.
  This clears all users and puts the admin code back to 1234.

**Typing on the board:** press **BTN1** n times to dial digit n (LD0-LD3 show it in binary, LD0 = 1),
then press **BTN2** to enter it. For 0, just press BTN2. **BTN3** = `#` (submit), **BTN0** = `*` (clear).
So `2 5 8 0 #` is: BTN1 x2, BTN2, BTN1 x5, BTN2, BTN1 x8, BTN2, BTN2, BTN3.

**Typing on the dashboard:** click the keypad, or use the PC keyboard: digits, `*`, `#` or Enter,
`a` = ADMIN, `d` = EXIT.

LED colours you will see:

| LED | Colour | Meaning |
|---|---|---|
| LD4 | breathing white | locked, waiting |
| LD4 | blinking magenta / solid magenta | admin login / admin mode |
| LD4 | green | door open |
| LD4 | red blink (fast, 1 s) | wrong code |
| LD4 | slow red blink | locked out |
| LD4 + LD5 | red/blue strobe | tamper alarm |
| LD5 | red, orange, yellow, green | 1, 2, 3, 4 digits typed |
| LD5 | cyan | a temporary code is active |
| LD5 | dim white / green / yellow / blue | admin: pick a command / adding a user / temp code / new admin code |

---

## 1. The link works in both directions

**1a. Board to dashboard.**
- Do: press BTN1 three times.
- Board: LD0 and LD1 light (binary 3).
- Dashboard: the same LEDs light on the board picture, BTN1 lights up there as you press it,
  "pressed on the board" counts up, the event log shows three `BOARD` rows and the logic analyzer shows
  three pulses on BTN1.
- Then press BTN0 to clear the dial.

**1b. Dashboard to board.**
- Do: click `1` and `2` on the dashboard keypad.
- Board: LD5 turns red, then orange (1 digit, then 2 digits).
- Dashboard: two of the four dots fill, the log shows `PC` rows, "pressed on the dashboard" counts up.
- Then click `*`: LD5 goes off on the board.

**1c. Click the board picture.** Click BTN1 on the picture twice: the real LD1 lights (binary 2).
Click BTN0 on the picture to clear.

## 2. Programmable credentials: add a user from the board

- Do: flip **SW0 up**, type `1 2 3 4 #`.
- Board: LD4 blinks magenta while you type, then turns solid magenta. LD5 is dim white.
- Dashboard: the door card says **ADMIN MODE**; the FSM diagram steps IDLE, ADMIN_AUTH, CHECK, ADMIN.
- Do: dial `1` (BTN1 once), press BTN3. This picks "add user 1".
- Board: LD5 turns green.
- Do: type `2 5 8 0 #`.
- Dashboard: slot 1 in **Security status** fills in. The FSM goes ADMIN, PROG, ADMIN.
- Do: flip **SW0 down** to leave admin mode. LD4 breathes white again.

## 3. Unlock with the new code

**3a. From the board.** Type `2 5 8 0 #`.
- Board: LD5 goes red, orange, yellow, green as you type. Then LD4 is green for 5 s and LD0-LD3 sweep.
- Dashboard: the door swings open, **ACCESS GRANTED, Welcome, User 1**, the countdown ring runs 5 s.

**3b. From the dashboard.** Click `2 5 8 0 #`. The real LD4 turns green.

**3c. Half on each (good for the evaluators).** Type `2 5` on the board, then click `8 0 #` on the
dashboard. The door opens: both inputs go into the same code buffer inside the FPGA.

## 4. Lockout after repeated failures

- Do: type a wrong code, for example `1 1 1 1 #`, three times. (Pressing BTN3 on its own also counts as a
  wrong attempt.)
- Board: after each try LD4 blinks red for 1 s and LD0-LD3 show the fail count (1 LED, then 2).
  After the third, LD4 blinks red slowly and LD0-LD3 count down 15 s (4 LEDs, going out one by one).
- Dashboard: the failed-attempts gauge fills to 3 of 3, the door card says **LOCKED OUT**, the ring counts
  down 15 s.
- Do: while locked out, type the correct code `2 5 8 0 #`. Nothing happens: the keypad is disabled.
- After 15 s the board goes back to breathing white.

## 5. Brute-force attack from the PC

- Do: Attack lab, click **Launch attack**.
- Dashboard: random codes appear under the button; after 3 tries it reports that the hardware locked out
  and how long a full brute force would take.
- Board: LD4 blinks red and the countdown bar runs, exactly as in test 4.

## 6. Temporary access code

- Do: Admin console, action **Temporary code (random, from PRBS)**, click **Run on the FPGA**.
- Board: LD4 magenta; the 4-digit code plays on LD0-LD3 in binary, one digit per second, twice
  (LD5 flashes white on the first digit). Then admin mode ends.
- Dashboard: the code appears under **Temporary code** with a 60 s bar while the admin is logged in.
  Write it down.
- Board: afterwards LD5 stays cyan (a temporary code is active).
- Do: within 60 s, type the code on the board + BTN3. The door opens: **Welcome, temporary code**.
- Do: type the same code again. **Denied**: it works only once. LD5 cyan goes off.

(You can also set your own temp code: action **Temporary code (typed)**, new code e.g. `4444`.)

## 7. Delete a user

- Do: Admin console, action **Delete user 1**, click **Run on the FPGA**.
- Dashboard: slot 1 empties.
- Do: type `2 5 8 0 #` on the board. **Denied** (red blink).

## 8. Tamper detection

**8a. Physical lid switch.**
- Do: flip **SW1 up**.
- Board: LD4 and LD5 strobe red/blue, LD0-LD3 run a chaser pattern.
- Dashboard: **TAMPER ALARM**, siren sound, tamper pill red, FSM in TAMPER.
- Do: try a user code. It is refused: in TAMPER only the admin code is accepted.
- Do: flip **SW1 down**. The alarm stays on (it is latched).
- Do: type `1 2 3 4 #` on the board. The alarm clears and you are in admin mode (LD4 magenta).
  Press **BTN0** to leave admin mode.

**8b. Glitch filter (from the PC).**
- Do: Attack lab, set the pulse width to **3 ms**, click **Inject pulse**.
- Result: "rejected", no alarm. The filter needs 8 ms in a row.
- Do: set **15 ms**, click **Inject pulse**. The alarm latches on the board and the dashboard.
- Clear it with `1 2 3 4 #` (board or dashboard), then BTN0 to leave admin mode.

**8c. Lid from the PC.** Click **Open lid (PC)**. Same alarm as SW1. Click it again to close the lid, then
clear with the admin code.

## 9. Silent duress code

- Do: on the board press **BTN0, BTN0, BTN3** (`* * #`), with nothing pressed in between.
- Board: looks like an ordinary wrong code (red blink).
- Dashboard: a red **SILENT DURESS ALARM** banner with the FPGA time, the duress pill turns red.
  Click **Acknowledge** to hide the banner.
- Do: log in as admin on the board (SW0 up, `1 2 3 4 #`).
- Board: LD5 flashes white for 1.5 s to warn the admin; the dashboard log says the alarm was acknowledged.
- Flip SW0 down.

## 10. Reset

- Do: hold **BTN0 for 3 s**.
- Dashboard: **RESET, BTN0 is held** while you hold it. When you let go, every user slot is empty and the
  admin code is 1234 again.

## 11. Proof it is the real FPGA

- **Hardware proof** card: design ID `0x5AC20261` read from the FPGA, uptime counting in ms, Zynq die
  temperature, raw registers changing as you press buttons.
- Click **Export VCD for GTKWave** and open the file in GTKWave: the button presses and state changes from
  these tests, timestamped by the FPGA.

---

## If something does not match

| What you see | Likely cause |
|---|---|
| A board press does not show on the dashboard | Badge not green: click Connect, check the bridge window is still running. |
| A dashboard key does nothing on the board | The board is in LOCKOUT (keys are ignored) or a key was pressed on the board at the same instant. |
| `2 5 8 0 #` is denied right after test 2 | The last digit needs BTN2 before BTN3, or the code was typed while SW0 was still up (admin mode). |
| Temp code denied | More than 60 s passed, or it was already used once. |
| Duress banner did not appear | Another key was pressed between `* * #`. |
