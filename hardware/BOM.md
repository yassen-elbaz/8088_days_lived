# Parts list

Reference designators match `rtl/breadboard/breadboard_8088.v` and `hardware/netlist.md`.

## Chips

| Ref | Qty | Part | Notes |
|---|---|---|---|
| U1 | 1 | 8284A clock generator | |
| U2 | 1 | 8088 CPU | 5 MHz part (8088 or 8088-2) |
| U3, U4 | 2 | 74LS373 octal latch | |
| U5 | 1 | 74LS245 octal transceiver | |
| U6, U7 | 2 | 74LS138 3-to-8 decoder | |
| U8 | 1 | UM6264 8K x 8 SRAM | any 6264, 150 ns or faster |
| U9 | 1 | AT28C64B 8K x 8 EEPROM | -15 (150 ns) or faster |
| U10 | 1 | **82C55A** PPI (CMOS, no "-5"), recommended; 8255A-5 as a fallback | not a plain 8255A: its write pulse minimum is too long for a 5 MHz 8088. The 82C55A's 120 ns read delay leaves 73 ns to spare with no wait states; a 200 ns part (8255A-5, 82C55A-5) is 7 ns short in the absolute worst case (Phase 12) |

## Other parts

| Ref | Qty | Part | Notes |
|---|---|---|---|
| Y1 | 1 | 15 MHz crystal, fundamental mode, HC-49 | 8284A pins 16, 17 |
| — | 2 | 22 pF ceramic capacitor | optional, crystal legs to GND |
| R1 | 1 | 10 kΩ | RES_N pull-up |
| C1 | 1 | 10 µF electrolytic | reset, + leg on RES_N |
| SW1 | 1 | push button | reset |
| LCD1 | 1 | 16x2 character LCD, HD44780 | 5 V version |
| — | 1 | 10 kΩ trimmer potentiometer | LCD contrast (VO, pin 3) |
| R2 | 1 | 220 Ω | LCD backlight |
| R3 | 1 | 10 kΩ | LCD E pull-down |
| KP1 | 1 | 4x4 membrane keypad | 8-pin connector |
| DR1–DR4 | 4 | Schottky diode: BAT85, BAT43, 1N5817 or 1N5819 | keypad rows; cathode (band) to the 8255A. Not 1 kΩ resistors (two keys in one column cancel out) and not 1N4148 (worst-case LOW 0.85 V, above the 8255's 0.8 V limit): see Phase 12 |
| R4–R7 | 4 | 10 kΩ | keypad column pull-ups |
| — | 11 | 100 nF ceramic capacitor | one per IC (U1–U10) and one at the LCD |
| — | 1 | 100 µF electrolytic | across the 5 V input |
| — | 1 | power switch | in series with +5 V |
| — | 1 | regulated 5 V supply, 1 A recommended (500 mA minimum) | |
| — | 1 | LED + 1 kΩ resistor | bring-up only, on PA0 (8255A pin 4) |

## Sockets (recommended)

| Qty | Size | For |
|---|---|---|
| 2 | 40-pin | 8088, 8255A |
| 2 | 28-pin | RAM, EEPROM (a ZIF socket for the EEPROM makes re-burning easier) |
| 3 | 20-pin | 74LS373 x2, 74LS245 |
| 1 | 18-pin | 8284A |
| 2 | 16-pin | 74LS138 x2 |
