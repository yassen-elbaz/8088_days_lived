# Bring-up guide

Build and test the breadboard in stages. Each stage adds a few chips and has
one ROM image that shows whether that stage works, so a fault shows up at the
step that caused it. All the ROM images have been run on the simulated
breadboard (`rtl/breadboard/`) first.

Wire everything as `hardware/wiring.md`. `hardware/netlist.md` lists every
net with every pin on it: use it as the checklist when you check your wiring.

Always switch the power off before inserting or removing a chip.

## Burning a ROM image

1. Build it: `tools/build_rom.sh programs/<name>.S` writes `build/<name>.bin` (8192 bytes).
2. In your EEPROM programmer software (for example XGpro for a TL866/T48), choose
   **AT28C64B**, load the `.bin` as a binary file at address 0, program, then verify.
3. Check the buffer view: bytes 1FF0h–1FF4h must read `EA 00 00 00 FE`
   (the reset jump). The ROM's offset 0 is address FE000h on the board.
4. Never burn a `*_sim.bin` file: its delays are too short for real hardware.

## Stage 0: power only (no chips)

With no chips in the sockets, switch on and measure with a multimeter:

| Measure | Expect |
|---|---|
| Each chip's Vcc pin to GND: U1-18, U2-40, U3-20, U4-20, U5-20, U6-16, U7-16, U8-28, U9-28, U10-26, LCD-2 | 4.75–5.25 V |
| Each chip's GND pin: U1-9, U2-1, U2-20, U3-10, U4-10, U5-10, U6-8, U7-8, U8-14, U9-14, U10-7, LCD-1 | 0 V |
| 8088 socket pin 33 (MN/MX) | 5 V |
| RES_N (8284A socket pin 11) | 5 V, drops to 0 V while the button is held |

## Stage 1: clock (U1 8284A, Y1 crystal)

| Measure | Expect |
|---|---|
| U1 pin 12 (OSC) | 15 MHz |
| U1 pin 8 (CLK) | 5 MHz, HIGH about 1/3 of the time |
| U1 pin 10 (RESET) | HIGH while the button is held, LOW after release |
| U1 pin 5 (READY) | HIGH |

Without a scope or frequency meter, a multimeter on CLK reads about 1.7 V DC
(33% of 5 V).

## Stage 2: CPU, ROM and I/O, no RAM yet

Add U2 (8088), U3 and U4 (74LS373), U5 (74LS245), U6 and U7 (74LS138),
U9 (EEPROM) and U10 (8255A). Put an LED with a 1 kΩ resistor from PA0
(U10 pin 4) to GND.

Burn **`bringup_blink.bin`**. It uses no RAM and no stack.

**Expect:** the LED blinks about once a second.

If it doesn't:
- U2 pin 25 (ALE) must be pulsing; if not, check CLK, RESET (LOW), READY (HIGH) and MN/MX (HIGH).
- U9 pin 20 (ROM CE) must be pulsing LOW; if not, check latch #2 inputs on 8088 pins 38, 37, 36, 35 and decoder #1.
- U10 pin 6 (8255A CS) must pulse LOW; if not, check decoder #2 and IO/M (8088 pin 28).
- In the simulation, this ROM makes zero RAM accesses, so the RAM is not involved.

## Stage 3: RAM

Add U8 (UM6264). Burn **`bringup_ramtest.bin`**.

| LED | Meaning |
|---|---|
| Blinks fast (about 4 per second) | All 8 KB pass both patterns and the A13 mirror check |
| Stays ON | RAM failed |

On a failure, check every U8 pin against the U8 table in `hardware/netlist.md`:
A0–A7 from latch #1, A8–A12 from the 8088, D0–D7 on the system data bus,
CE1 (pin 20) from decoder #1 Y0, CE2 (pin 26) to +5 V, OE (22) to RD, WE (27) to WR.
In the simulation, the test was also run with RAM address pin A5 stuck LOW,
and it reported the fault (LED solid on).

## Stage 4: LCD

Add the LCD with the 10 kΩ contrast trimmer on pin 3, the 220 Ω backlight
resistor and the 10 kΩ pull-down on E (8255A pin 20). Burn **`calculator.bin`**.

**Expect** after about half a second:

```
DAYS LIVED
ENTER DOB:
```

If the screen shows a row of black boxes or nothing, turn the contrast
trimmer first. Black boxes on line 1 only means the LCD powered up but was
never initialised: check RS (PB0, 8255A pin 18), E (PB2, pin 20) and D0–D7
(port A).

## Stage 5: keypad and the application

Add the keypad, a Schottky diode (BAT85, BAT43, 1N5817 or 1N5819) in each of
the four row lines, band toward the 8255A, and the four 10 kΩ column pull-ups.
A pressed key then reads at most about 0.5 V at the 8255A (LOW limit 0.8 V).
Do not use 1 kΩ resistors (two keys held in one column cancel out, and rolling
from one to the other types the first key twice) or 1N4148s (up to 0.85 V in
the worst case, above the LOW limit) (checked by `tools/verify_realspeed.py`). Burn **`days_lived.bin`**.

**Expect** `DATE OF BIRTH:` and `__/__/____`.

1. Press every key once and watch the field. Digits must appear as pressed.
   If the wrong characters appear, your keypad's rows and columns are in a
   different order: either swap the wires, or change the `key_table` at the
   end of `programs/days_lived.S` (rows top to bottom, columns left to right).
2. Use: type the date of birth as DDMMYYYY, press `#`; type today's date,
   press `#`. `*` deletes a digit, `D` clears. Any key after the result starts again.
3. Example to check: 15071998, then 11122026, should show `10376`.
