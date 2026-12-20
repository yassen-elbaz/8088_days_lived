# Full pin-by-pin wiring (corrected, Phase 5)

This is the board wiring that the simulation models and that the real board was built from.

## Phase 5 corrections (2026-12-11)

Every pin table was checked against the standard datasheet pinouts of the
8088, 8284A, 74LS373, 74LS245, 74LS138, UM6264, AT28C64B, 8255A and HD44780.

| # | Where | Original | Corrected | Why |
|---|---|---|---|---|
| 1 | 8088 pins 35–39 | 35 = A15, 36 = A16, 37 = A17, 38 = A18, 39 = A19 | 35 = A19/S6, 36 = A18/S5, 37 = A17/S4, 38 = A16/S3, 39 = A15 | Intel 8088 datasheet pinout |
| 2 | Latch #2 D0–D3 | from 8088 pins 36, 37, 38, 39 | from 8088 pins **38, 37, 36, 35** | Follows from #1. With the old wiring the decoder used A15–A17, so ROM and RAM would not be at the addresses in the map below |
| 3 | 8088 pin 39 (A15) | "Latch #2 pin 8" (via the A19 row) | Leave open | A15 is not decoded |
| 4 | 8255A part | any 8255A | **82C55A** (recommended) or 8255A-5 (check the marking) | At 5 MHz the 8088 WR̅ pulse is about 340 ns (2×200 − 60). The plain NMOS 8255A needs ≥ 400 ns; the 8255A-5 needs 300 ns and CMOS 82C55A parts less. Reads (Phase 12): the 82C55A's 120 ns read delay leaves 73 ns to spare; a 200 ns part (8255A-5, 82C55A-5) is 7 ns short in the absolute worst case |
| 5 | Keypad rows | rows straight to PC0–PC3 | a **Schottky diode** (BAT85, BAT43, 1N5817 or 1N5819; cathode to the 8255A) in each row line | Two keys pressed in one column would short a HIGH row output to a LOW one. Phase 12: 1 kΩ resistors make such keys cancel out, and a 1N4148's worst-case LOW (0.85 V) is above the 8255's 0.8 V limit; a Schottky gives ≤ 0.5 V |
| 6 | LCD E (PB2) | no pull | 10 kΩ from PB2 (8255A pin 20) to GND (recommended) | Found in Phase 7: after reset the 8255A ports are inputs until the program writes 88h, so E would float |

Everything else matched the datasheets: 8284A, 8088 pins 1–34 and 40,
both 74LS373s, the 74LS245, both 74LS138s, UM6264, AT28C64B, 8255A pins,
LCD and keypad.

Your pasted notes are correct, with two small changes:

-   *No extra gates are needed.* The 74LS138 enable pins take IO/M, and
    RD and WR go straight to the chips.
-   *Only A17, A18 and A19 are used by the decoder.* A16 is latched but
    unused.

Pin numbers below are from standard datasheets, but check each against
your own chip's datasheet before soldering. "Pin 1 = notch end,
counter-clockwise" applies to all DIPs.

## Signal names and the address map

  Memory   Chip              Address range
  -------- ----------------- --------------------------------------
  RAM      UM6264 (8 KB)     00000h-01FFFh, repeated up to 1FFFFh
  ROM      AT28C64B (8 KB)   FE000h-FFFFFh, repeated from E0000h

  I/O                              Address
  -------------------------------- -----------------------
  8255A Port A / B / C / Control   00h / 01h / 02h / 03h

The repeats happen because we don't decode every address bit. That is
fine for this project, and it means the reset address FFFF0h lands
inside the ROM.

## 1. Power, bypass and reset button

-   +5V and GND go to every chip. See the pin tables for each chip's Vcc
    and GND pins.
-   Put one 100 nF capacitor across Vcc and GND, as close as possible to
    each IC.
-   Put the 100 µF capacitor across the board's power input.
-   The *switch* goes in series with the +5V supply.
-   *Reset button:* 10 kΩ from +5V to the 8284A RES̅ pin, 10 µF from RES̅
    to GND (+ leg on RES̅), and the push button across the 10 µF
    capacitor (RES̅ to GND).

## 2. 8284A clock generator (18-pin)

  Pin   Name    Connect to
  ----- ------- -----------------------------------------
  1     CSYNC   GND
  2     PCLK    Leave open
  3     AEN1̅    GND
  4     RDY1    +5V
  5     READY   8088 pin 22
  6     RDY2    +5V
  7     AEN2̅    +5V
  8     CLK     8088 pin 19
  9     GND     GND
  10    RESET   8088 pin 21 *and* 8255A pin 35
  11    RES̅     Reset RC network and button (section 1)
  12    OSC     Leave open
  13    F/C̅     GND (use the crystal)
  14    EFI     GND
  15    ASYNC̅   GND
  16    X2      Crystal, other end
  17    X1      Crystal, one end
  18    Vcc     +5V

The *15 MHz crystal* goes between pins 16 and 17. Two 22 pF capacitors
from each crystal leg to GND are optional, and it usually works without
them. The output is 15 MHz ÷ 3 = 5 MHz.

## 3. 8088 CPU (40-pin, minimum mode)

  Pin    Name      Connect to
  ------ --------- ------------------------------------------
  1      GND       GND
  2      A14       Leave open (not needed with 8 KB chips)
  3      A13       Leave open
  4      A12       ROM pin 2, RAM pin 2
  5      A11       ROM pin 23, RAM pin 23
  6      A10       ROM pin 21, RAM pin 21
  7      A9        ROM pin 24, RAM pin 24
  8      A8        ROM pin 25, RAM pin 25
  9-16   AD7-AD0   See the data/address wiring in section 4
  17     NMI       GND
  18     INTR      GND
  19     CLK       8284A pin 8
  20     GND       GND
  21     RESET     8284A pin 10
  22     READY     8284A pin 5
  23     TEST̅      GND
  24     INTA̅      Leave open
  25     ALE       Pin 11 of *both* 74LS373s
  26     DEN̅       74LS245 pin 19
  27     DT/R̅      74LS245 pin 1
  28     IO/M̅      74LS138 #1 pin 4 *and* 74LS138 #2 pin 6
  29     WR̅        RAM pin 27, 8255A pin 36
  30     HLDA      Leave open
  31     HOLD      GND
  32     RD̅        ROM pin 22, RAM pin 22, 8255A pin 5
  33     MN/MX̅     *+5V* (minimum mode)
  34     SS0̅       Leave open
  35     A19/S6    Latch #2 pin 8 (D3)
  36     A18/S5    Latch #2 pin 7 (D2)
  37     A17/S4    Latch #2 pin 4 (D1)
  38     A16/S3    Latch #2 pin 3 (D0)
  39     A15       Leave open
  40     Vcc       +5V

## 4. The two 74LS373 latches and the 74LS245

*74LS373 pins:* 1 = OE̅, 2/5/6/9/12/15/16/19 = Q0-Q7, 3/4/7/8/13/14/17/18
= D0-D7, 10 = GND, 11 = LE, 20 = Vcc.

*Latch #1 (low address A0-A7)*

  -----------------------------------------------------------------------
  373 pin                             Connect to
  ----------------------------------- -----------------------------------
  1 (OE̅)                              GND

  11 (LE)                             8088 ALE (pin 25)

  D0-D7 (pins 3, 4, 7, 8, 13, 14, 17, 8088 AD0-AD7 (pins 16, 15, 14, 13,
  18)                                 12, 11, 10, 9)

  Q0-Q7 (pins 2, 5, 6, 9, 12, 15, 16, Address lines A0-A7 (see below)
  19)                                 
  -----------------------------------------------------------------------

The latched A0-A7 go to: - ROM and RAM pins 10, 9, 8, 7, 6, 5, 4, 3 (A0
to A7) - 8255A A0 (pin 9) from Q0, and A1 (pin 8) from Q1 - 74LS138 #2
select inputs: Q2 to pin 1 (A), Q3 to pin 2 (B), Q4 to pin 3 (C)

*Latch #2 (high address A16-A19)*

  -----------------------------------------------------------------------
  373 pin                             Connect to
  ----------------------------------- -----------------------------------
  1 (OE̅)                              GND

  11 (LE)                             8088 ALE (pin 25)

  D0, D1, D2, D3 (pins 3, 4, 7, 8)    8088 A16, A17, A18, A19 (pins 38,
                                      37, 36, 35)

  D4-D7 (pins 13, 14, 17, 18)         GND

  Q1 (pin 5) = A17                    74LS138 #1 pin 1 (A)

  Q2 (pin 6) = A18                    74LS138 #1 pin 2 (B)

  Q3 (pin 9) = A19                    74LS138 #1 pin 3 (C)

  Q0 (pin 2), Q4-Q7                   Leave open
  -----------------------------------------------------------------------

*74LS245 data transceiver* (pins: 1 = DIR, 2-9 = A1-A8, 10 = GND, 11-18
= B8-B1, 19 = OE̅, 20 = Vcc)

  245 pin              Connect to
  -------------------- ---------------------------------------------------
  1 DIR                8088 DT/R̅ (pin 27)
  19 OE̅                8088 DEN̅ (pin 26)
  A1-A8 (pins 2-9)     8088 AD0-AD7 (pins 16, 15, 14, 13, 12, 11, 10, 9)
  B1-B8 (pins 18-11)   System data bus D0-D7

The *system data bus D0-D7* goes to ROM, RAM and 8255A data pins.

## 5. Address decoders (74LS138, pins: 1 = A, 2 = B, 3 = C, 4 = G2A̅, 5 = G2B̅, 6 = G1, 7 = Y7̅, 8 = GND, 9-15 = Y6̅...Y0̅, 16 = Vcc)

*Decoder #1 (memory)*

  Pin                   Connect to
  --------------------- -------------------------
  1 (A), 2 (B), 3 (C)   Latch #2: A17, A18, A19
  4 (G2A̅)               8088 IO/M̅ (pin 28)
  5 (G2B̅)               GND
  6 (G1)                +5V
  15 (Y0̅)               *RAM pin 20* (CS1̅)
  7 (Y7̅)                *ROM pin 20* (CE̅)
  8 / 16                GND / +5V

*Decoder #2 (I/O)*

  Pin                   Connect to
  --------------------- ----------------------
  1 (A), 2 (B), 3 (C)   Latch #1: A2, A3, A4
  4 (G2A̅), 5 (G2B̅)      GND
  6 (G1)                8088 IO/M̅ (pin 28)
  15 (Y0̅)               *8255A pin 6* (CS̅)
  8 / 16                GND / +5V

## 6. Memory chips (both are 28-pin)

  Pin     UM6264 RAM           AT28C64B ROM
  ------- -------------------- -------------------------
  1       Leave open           Leave open (RDY/BUSY)
  2       A12                  A12
  3-10    A7...A0              A7...A0
  11-13   D0-D2                D0-D2 (I/O0-2)
  14      GND                  GND
  15-19   D3-D7                D3-D7
  20      CS1̅ from 138 #1 Y0̅   CE̅ from 138 #1 Y7̅
  21      A10                  A10
  22      OE̅ to 8088 RD̅        OE̅ to 8088 RD̅
  23      A11                  A11
  24      A9                   A9
  25      A8                   A8
  26      CS2 to *+5V*         Leave open
  27      WE̅ to 8088 WR̅        WE̅ to *+5V* (read-only)
  28      Vcc                  Vcc

Address pins: A0-A7 come from latch #1, and A8-A12 come directly from
8088 pins 8, 7, 6, 5, 4.

## 7. 8255A (40-pin)

Use a CMOS 82C55A (recommended) or an 8255A-5. A plain 8255A needs a
longer write pulse than the 8088 gives at 5 MHz (see Phase 5 correction #4),
and the 82C55A's faster read leaves more margin with no wait states (Phase 12).

  Pin     Name      Connect to
  ------- --------- ----------------------------------------------
  1-4     PA3-PA0   LCD D3, D2, D1, D0 (LCD pins 10, 9, 8, 7)
  5       RD̅        8088 RD̅
  6       CS̅        138 #2 Y0̅
  7       GND       GND
  8       A1        Latch #1 Q1
  9       A0        Latch #1 Q0
  10-13   PC7-PC4   Keypad columns (with pull-ups)
  14-17   PC0-PC3   Keypad rows
  18      PB0       LCD RS (LCD pin 4)
  19      PB1       Leave open
  20      PB2       LCD E (LCD pin 6)
  21-25   PB3-PB7   Leave open
  26      Vcc       +5V
  27-34   D7-D0     System data bus D7-D0
  35      RESET     8284A RESET (pin 10)
  36      WR̅        8088 WR̅
  37-40   PA7-PA4   LCD D7, D6, D5, D4 (LCD pins 14, 13, 12, 11)

Port B can only be all inputs or all outputs in mode 0. That is why the
keypad uses Port C, which can be split into a low half (outputs) and a
high half (inputs).

## 8. LCD 16×2 (HD44780)

  LCD pin   Connect to
  --------- ------------------------------------------------
  1 VSS     GND
  2 VDD     +5V
  3 VO      Trimmer middle leg (other legs to +5V and GND)
  4 RS      8255A PB0 (pin 18)
  5 RW      *GND* (we only write and use delays)
  6 E       8255A PB2 (pin 20), plus 10 kΩ to GND (keeps E LOW after reset)
  7-14      D0-D7 from PA0-PA7, as in the 8255A table
  15 A      +5V through a 220 Ω resistor
  16 K      GND

## 9. Keypad 4×4

-   The keypad has 8 wires. *Use a multimeter in continuity mode and
    press keys* to find which 4 are rows and which 4 are columns. Pin
    order varies between makers.
-   *Rows* go to PC0-PC3 (8255A pins 14-17) through a *Schottky diode*
    in each row line (BAT85, BAT43, 1N5817 or 1N5819; cathode toward the
    8255A), so two keys held in one column can't short a HIGH row output
    to a LOW one, and a pressed key reads a solid LOW (about 0.5 V at
    most). Not 1 kΩ resistors or 1N4148s: see Phase 12.
-   *Columns* go to PC4-PC7 (pins 13-10), and each column also gets a
    *10 kΩ pull-up to +5V*.
-   *Scanning:* the program drives one row low and reads the columns. A
    column reading low means the key at that row/column is pressed.

## 10. What your program must set up first

  -----------------------------------------------------------------------
  Item                                Value
  ----------------------------------- -----------------------------------
  8255A control word                  *88h* written to port *03h* (Port A
                                      and B outputs, PC low outputs, PC
                                      high inputs)

  LCD setup commands                  38h (8-bit, 2 lines), 0Ch (display
                                      on), 01h (clear), 06h (entry mode)

  ROM at reset                        A JMP to your start code at offset
                                      1FF0h of the ROM, which is address
                                      FFFF0h
  -----------------------------------------------------------------------

## 11. Build and test order

1.  Solder the sockets and power rails, and add the 100 nF capacitors.
    *Check +5V and GND with a multimeter before inserting any chip.*
2.  Insert only the 8284A and the crystal. Check for 5 MHz on pin 8 with
    a scope or frequency meter, and that RESET (pin 10) goes high then
    low after reset.
3.  Add the 8088, latches, 245, 138 #1 and the ROM. Burn a tiny test
    program, such as a loop that does nothing. Watch ALE (pin 25)
    toggling to confirm the CPU is fetching.
4.  Add the RAM, then test writing and reading back a value.
5.  Add 138 #2, the 8255A and the LCD. Test a "Hello" message first.
6.  Add the keypad last.
