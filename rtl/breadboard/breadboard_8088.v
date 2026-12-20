`timescale 1ns/1ps
`default_nettype none

// =====================================================================
// The 8088 breadboard, pin by pin, as in hardware/wiring.md.
//
// Every chip is instantiated with its real DIP pin numbers. Each
// .pinN(net) line is one wire on the breadboard. Unconnected pins are
// written as .pinN() and marked "open".
//
// Parts:
//   U1  8284A clock generator      Y1  15 MHz crystal
//   U2  8088 CPU (minimum mode)    R1  10k  RES_N pull-up   C1 10 uF reset   SW1 reset button
//   U3  74LS373 latch #1 (A0-A7)   U4  74LS373 latch #2 (A16-A19)
//   U5  74LS245 data transceiver
//   U6  74LS138 decoder #1 (memory) U7 74LS138 decoder #2 (I/O)
//   U8  UM6264 RAM                 U9  AT28C64B ROM
//   U10 8255A PPI                  LCD1 16x2 HD44780       R2 220R backlight  R3 10k E pull-down
//   KP1 4x4 keypad                 DR1-DR4 Schottky row diodes R4-R7 10k column pull-ups
// =====================================================================
module breadboard_8088 #(
    parameter ROM_HEX          = "rom.hex",
    parameter LCD_CHECK_TIMING = 1
);
    supply1 VCC;
    supply0 GND;

    // ---------------- nets ----------------
    wire X1, X2;                     // crystal
    wire RES_N;                      // reset RC + button
    wire CLK, RESET, READY;          // from 8284A

    tri  AD0, AD1, AD2, AD3, AD4, AD5, AD6, AD7;     // 8088 multiplexed bus
    wire A8, A9, A10, A11, A12;                     // 8088 direct address pins used
    wire A16_S3, A17_S4, A18_S5, A19_S6;            // 8088 pins 38, 37, 36, 35
    wire ALE, DEN_N, DT_R, IO_M, WR_N, RD_N;

    wire LA0, LA1, LA2, LA3, LA4, LA5, LA6, LA7;    // latch #1 outputs
    wire LA17, LA18, LA19;                          // latch #2 outputs used

    tri  D0, D1, D2, D3, D4, D5, D6, D7;            // system data bus

    wire RAM_CS_N, ROM_CE_N, PPI_CS_N;              // decoder outputs

    tri  PA0, PA1, PA2, PA3, PA4, PA5, PA6, PA7;    // 8255A port A -> LCD D0-D7
    tri  LCD_RS, LCD_E;                             // 8255A PB0, PB2
    tri  PC0, PC1, PC2, PC3;                        // 8255A PC0-PC3 -> diodes (cathodes)
    tri  KROW0, KROW1, KROW2, KROW3;                // keypad rows (diode anodes)
    tri  KCOL0, KCOL1, KCOL2, KCOL3;                // keypad columns -> PC4-PC7
    tri  LCD_A;                                     // backlight anode

    // ================= 1. Power, reset button =================
    resistor        R1  (.pin1(VCC), .pin2(RES_N));            // 10k RES_N pull-up
    reset_capacitor C1  (.pin_plus(RES_N), .pin_minus(GND));   // 10 uF, + on RES_N
    push_button     SW1 (.pin1(RES_N), .pin2(GND));            // reset button

    // ================= 2. 8284A clock generator =================
    crystal_15mhz Y1 (.pin1(X1), .pin2(X2));

    chip_8284a U1 (
        .pin1 (GND),      // CSYNC
        .pin2 (),         // PCLK      open
        .pin3 (GND),      // AEN1_N
        .pin4 (VCC),      // RDY1
        .pin5 (READY),    // READY     -> 8088 pin 22
        .pin6 (VCC),      // RDY2
        .pin7 (VCC),      // AEN2_N
        .pin8 (CLK),      // CLK       -> 8088 pin 19
        .pin9 (GND),      // GND
        .pin10(RESET),    // RESET     -> 8088 pin 21, 8255A pin 35
        .pin11(RES_N),    // RES_N     <- reset RC and button
        .pin12(),         // OSC       open
        .pin13(GND),      // F/C_N     crystal
        .pin14(GND),      // EFI
        .pin15(GND),      // ASYNC_N
        .pin16(X2),       // X2        crystal
        .pin17(X1),       // X1        crystal
        .pin18(VCC)       // VCC
    );

    // ================= 3. 8088 CPU =================
    chip_8088 U2 (
        .pin1 (GND),
        .pin2 (),         // A14       open
        .pin3 (),         // A13       open
        .pin4 (A12),      // A12       -> ROM 2, RAM 2
        .pin5 (A11),      // A11       -> ROM 23, RAM 23
        .pin6 (A10),      // A10       -> ROM 21, RAM 21
        .pin7 (A9),       // A9        -> ROM 24, RAM 24
        .pin8 (A8),       // A8        -> ROM 25, RAM 25
        .pin9 (AD7), .pin10(AD6), .pin11(AD5), .pin12(AD4),
        .pin13(AD3), .pin14(AD2), .pin15(AD1), .pin16(AD0),
        .pin17(GND),      // NMI
        .pin18(GND),      // INTR
        .pin19(CLK),      // CLK       <- 8284A pin 8
        .pin20(GND),
        .pin21(RESET),    // RESET     <- 8284A pin 10
        .pin22(READY),    // READY     <- 8284A pin 5
        .pin23(GND),      // TEST_N
        .pin24(),         // INTA_N    open
        .pin25(ALE),      // ALE       -> both 74LS373 pin 11
        .pin26(DEN_N),    // DEN_N     -> 74LS245 pin 19
        .pin27(DT_R),     // DT/R_N    -> 74LS245 pin 1
        .pin28(IO_M),     // IO/M_N    -> 74LS138 #1 pin 4, #2 pin 6
        .pin29(WR_N),     // WR_N      -> RAM 27, 8255A 36
        .pin30(),         // HLDA      open
        .pin31(GND),      // HOLD
        .pin32(RD_N),     // RD_N      -> ROM 22, RAM 22, 8255A 5
        .pin33(VCC),      // MN/MX_N   minimum mode
        .pin34(),         // SS0_N     open
        .pin35(A19_S6),   // A19/S6    -> latch #2 pin 8 (D3)
        .pin36(A18_S5),   // A18/S5    -> latch #2 pin 7 (D2)
        .pin37(A17_S4),   // A17/S4    -> latch #2 pin 4 (D1)
        .pin38(A16_S3),   // A16/S3    -> latch #2 pin 3 (D0)
        .pin39(),         // A15       open
        .pin40(VCC)
    );

    // ================= 4. Latches and transceiver =================
    chip_74ls373 U3 (                    // latch #1: A0-A7
        .pin1 (GND),      // OE_N
        .pin11(ALE),      // LE
        .pin3 (AD0), .pin4 (AD1), .pin7 (AD2), .pin8 (AD3),
        .pin13(AD4), .pin14(AD5), .pin17(AD6), .pin18(AD7),
        .pin2 (LA0), .pin5 (LA1), .pin6 (LA2), .pin9 (LA3),
        .pin12(LA4), .pin15(LA5), .pin16(LA6), .pin19(LA7),
        .pin10(GND), .pin20(VCC)
    );

    chip_74ls373 U4 (                    // latch #2: A16-A19
        .pin1 (GND),      // OE_N
        .pin11(ALE),      // LE
        .pin3 (A16_S3),   // D0 <- 8088 pin 38
        .pin4 (A17_S4),   // D1 <- 8088 pin 37
        .pin7 (A18_S5),   // D2 <- 8088 pin 36
        .pin8 (A19_S6),   // D3 <- 8088 pin 35
        .pin13(GND), .pin14(GND), .pin17(GND), .pin18(GND),   // D4-D7
        .pin2 (),         // Q0 = A16  open
        .pin5 (LA17),     // Q1 = A17  -> 138 #1 pin 1
        .pin6 (LA18),     // Q2 = A18  -> 138 #1 pin 2
        .pin9 (LA19),     // Q3 = A19  -> 138 #1 pin 3
        .pin12(), .pin15(), .pin16(), .pin19(),               // Q4-Q7 open
        .pin10(GND), .pin20(VCC)
    );

    chip_74ls245 U5 (
        .pin1 (DT_R),     // DIR
        .pin19(DEN_N),    // OE_N
        .pin2 (AD0), .pin3 (AD1), .pin4 (AD2), .pin5 (AD3),   // A1-A4
        .pin6 (AD4), .pin7 (AD5), .pin8 (AD6), .pin9 (AD7),   // A5-A8
        .pin18(D0), .pin17(D1), .pin16(D2), .pin15(D3),       // B1-B4
        .pin14(D4), .pin13(D5), .pin12(D6), .pin11(D7),       // B5-B8
        .pin10(GND), .pin20(VCC)
    );

    // ================= 5. Address decoders =================
    chip_74ls138 U6 (                    // decoder #1: memory
        .pin1 (LA17), .pin2 (LA18), .pin3 (LA19),
        .pin4 (IO_M),     // G2A_N: memory cycles only
        .pin5 (GND),      // G2B_N
        .pin6 (VCC),      // G1
        .pin15(RAM_CS_N), // Y0_N -> RAM pin 20
        .pin7 (ROM_CE_N), // Y7_N -> ROM pin 20
        .pin14(), .pin13(), .pin12(), .pin11(), .pin10(), .pin9(),   // Y1-Y6 open
        .pin8 (GND), .pin16(VCC)
    );

    chip_74ls138 U7 (                    // decoder #2: I/O
        .pin1 (LA2), .pin2 (LA3), .pin3 (LA4),
        .pin4 (GND), .pin5 (GND),
        .pin6 (IO_M),     // G1: I/O cycles only
        .pin15(PPI_CS_N), // Y0_N -> 8255A pin 6
        .pin14(), .pin13(), .pin12(), .pin11(), .pin10(), .pin9(), .pin7(),
        .pin8 (GND), .pin16(VCC)
    );

    // ================= 6. Memory =================
    chip_um6264 U8 (
        .pin1 (),         // NC
        .pin2 (A12),
        .pin3 (LA7), .pin4 (LA6), .pin5 (LA5), .pin6 (LA4),
        .pin7 (LA3), .pin8 (LA2), .pin9 (LA1), .pin10(LA0),
        .pin11(D0), .pin12(D1), .pin13(D2),
        .pin14(GND),
        .pin15(D3), .pin16(D4), .pin17(D5), .pin18(D6), .pin19(D7),
        .pin20(RAM_CS_N), // CE1_N
        .pin21(A10),
        .pin22(RD_N),     // OE_N
        .pin23(A11), .pin24(A9), .pin25(A8),
        .pin26(VCC),      // CE2
        .pin27(WR_N),     // WE_N
        .pin28(VCC)
    );

    chip_at28c64b #(.HEX_FILE(ROM_HEX)) U9 (
        .pin1 (),         // RDY/BUSY  open
        .pin2 (A12),
        .pin3 (LA7), .pin4 (LA6), .pin5 (LA5), .pin6 (LA4),
        .pin7 (LA3), .pin8 (LA2), .pin9 (LA1), .pin10(LA0),
        .pin11(D0), .pin12(D1), .pin13(D2),
        .pin14(GND),
        .pin15(D3), .pin16(D4), .pin17(D5), .pin18(D6), .pin19(D7),
        .pin20(ROM_CE_N), // CE_N
        .pin21(A10),
        .pin22(RD_N),     // OE_N
        .pin23(A11), .pin24(A9), .pin25(A8),
        .pin26(),         // NC
        .pin27(VCC),      // WE_N tied HIGH: read-only
        .pin28(VCC)
    );

    // ================= 7. 8255A =================
    chip_8255a U10 (
        .pin1 (PA3), .pin2 (PA2), .pin3 (PA1), .pin4 (PA0),
        .pin5 (RD_N),
        .pin6 (PPI_CS_N),
        .pin7 (GND),
        .pin8 (LA1),      // A1
        .pin9 (LA0),      // A0
        .pin10(KCOL3), .pin11(KCOL2), .pin12(KCOL1), .pin13(KCOL0),   // PC7-PC4 <- columns
        .pin14(PC0), .pin15(PC1), .pin16(PC2), .pin17(PC3),           // PC0-PC3 -> rows via diodes
        .pin18(LCD_RS),   // PB0
        .pin19(),         // PB1 open
        .pin20(LCD_E),    // PB2
        .pin21(), .pin22(), .pin23(), .pin24(), .pin25(),             // PB3-PB7 open
        .pin26(VCC),
        .pin27(D7), .pin28(D6), .pin29(D5), .pin30(D4),
        .pin31(D3), .pin32(D2), .pin33(D1), .pin34(D0),
        .pin35(RESET),
        .pin36(WR_N),
        .pin37(PA7), .pin38(PA6), .pin39(PA5), .pin40(PA4)
    );

    // ================= 8. LCD =================
    lcd_1602 #(.CHECK_TIMING(LCD_CHECK_TIMING)) LCD1 (
        .pin1 (GND),      // VSS
        .pin2 (VCC),      // VDD
        .pin3 (),         // VO   contrast trimmer wiper (analog, not modelled)
        .pin4 (LCD_RS),   // RS   <- PB0
        .pin5 (GND),      // RW   write-only
        .pin6 (LCD_E),    // E    <- PB2
        .pin7 (PA0), .pin8 (PA1), .pin9 (PA2), .pin10(PA3),
        .pin11(PA4), .pin12(PA5), .pin13(PA6), .pin14(PA7),
        .pin15(LCD_A),    // backlight + via 220R
        .pin16(GND)       // backlight -
    );
    resistor R2 (.pin1(VCC), .pin2(LCD_A));     // 220R backlight
    resistor R3 (.pin1(GND), .pin2(LCD_E));     // 10k E pull-down

    // ================= 9. Keypad =================
    keypad_4x4_pins KP1 (
        .pin1(KROW0), .pin2(KROW1), .pin3(KROW2), .pin4(KROW3),
        .pin5(KCOL0), .pin6(KCOL1), .pin7(KCOL2), .pin8(KCOL3)
    );
    diode_schottky DR1 (.anode(KROW0), .cathode(PC0));
    diode_schottky DR2 (.anode(KROW1), .cathode(PC1));
    diode_schottky DR3 (.anode(KROW2), .cathode(PC2));
    diode_schottky DR4 (.anode(KROW3), .cathode(PC3));
    resistor R4 (.pin1(VCC), .pin2(KCOL0));     // 10k column pull-ups
    resistor R5 (.pin1(VCC), .pin2(KCOL1));
    resistor R6 (.pin1(VCC), .pin2(KCOL2));
    resistor R7 (.pin1(VCC), .pin2(KCOL3));
endmodule

`default_nettype wire
