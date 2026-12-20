`timescale 1ns/1ps
`default_nettype none

// The physical board, wired as in hardware/wiring.md (Phase 5 corrected).
//
// The 8284A is not modelled: CLK (8284A pin 8) and RESET (8284A pin 10)
// come from the testbench, and READY (8284A pin 5) is HIGH because
// RDY1 = +5V with AEN1_N = GND.
//
// Address map produced by this wiring:
//   RAM  UM6264   A19-A17 = 000  -> 00000h-1FFFFh (8 KB, mirrored)
//   ROM  AT28C64B A19-A17 = 111  -> E0000h-FFFFFh (8 KB, mirrored)
//   8255A I/O     A4-A2   = 000  -> ports 00h-03h (mirrored, A5-A15 not decoded)
module board_8088 #(
    parameter ROM_HEX = "rom.hex",
    parameter LCD_CHECK_TIMING = 0      // 1: enforce HD44780 timing (use with real-delay ROM images)
) (
    input  wire       CLK,          // 8284A pin 8  -> 8088 pin 19
    input  wire       RESET,        // 8284A pin 10 -> 8088 pin 21, 8255A pin 35

    inout  wire [7:0] PA,           // 8255A port A (LCD D0-D7)
    inout  wire [7:0] PB,           // 8255A port B (PB0 = LCD RS, PB2 = LCD E)
    inout  wire [7:0] PC            // 8255A port C (PC0-3 keypad rows, PC4-7 columns)
);
    // ---------------- 8088 (minimum mode) ----------------
    wire       READY = 1'b1;        // 8088 pin 22
    tri  [7:0] AD;                  // 8088 pins 16..9  (AD0..AD7)
    wire [7:0] A8_A15;              // 8088 pins 8..2 (A8..A14), 39 (A15)
    wire [3:0] A16_A19;             // 8088 pins 38, 37, 36, 35 (A16/S3 .. A19/S6)
    wire       ALE;                 // pin 25
    wire       DEN_N;               // pin 26
    wire       DT_R;                // pin 27
    wire       IO_M;                // pin 28 (IO/M_N: HIGH = I/O)
    wire       WR_N;                // pin 29
    wire       RD_N;                // pin 32
    wire       SSO;                 // pin 34, left open
    wire       INTA;                // pin 24, left open

    cpu_8088_system u_cpu (
        .CLK(CLK), .RESET(RESET), .READY(READY),
        .intr(1'b0),                // pin 18 INTR -> GND
        .nmi(1'b0),                 // pin 17 NMI  -> GND
        .AD(AD), .A8_A15(A8_A15), .A16_S3_A19_S6(A16_A19),
        .ALE(ALE), .DEN_N(DEN_N), .DT_R(DT_R),
        .RD_N(RD_N), .WR_N(WR_N), .IO_M(IO_M), .SSO(SSO),
        .inta(INTA)
    );

    // ---------------- Latch #1: A0-A7 ----------------
    wire [7:0] LA;                  // latched A0-A7 (Q0-Q7)
    ttl_74ls373 u_latch1 (
        .D(AD), .LE(ALE), .OE_N(1'b0), .Q(LA)
    );

    // ---------------- Latch #2: A16-A19 ----------------
    // D0 <- pin 38 (A16), D1 <- pin 37 (A17), D2 <- pin 36 (A18), D3 <- pin 35 (A19), D4-D7 = GND
    wire [7:0] LQ2;
    ttl_74ls373 u_latch2 (
        .D({4'b0000, A16_A19[3], A16_A19[2], A16_A19[1], A16_A19[0]}),
        .LE(ALE), .OE_N(1'b0), .Q(LQ2)
    );
    wire LA17 = LQ2[1];             // Q1, pin 5
    wire LA18 = LQ2[2];             // Q2, pin 6
    wire LA19 = LQ2[3];             // Q3, pin 9

    // ---------------- 74LS245 data transceiver ----------------
    // A side = 8088 AD0-AD7, B side = system data bus D0-D7.
    // DIR = DT/R_N (HIGH: CPU -> bus), OE_N = DEN_N.
    tri [7:0] D;
    ls245_timed u_245 (
        .A(AD), .B(D), .DIR(DT_R), .OE_N(DEN_N)
    );

    // ---------------- Decoder #1: memory ----------------
    wire [7:0] MEM_Y_N;
    ttl_74ls138 u_dec_mem (
        .A(LA17), .B(LA18), .C(LA19),
        .G1(1'b1), .G2A_N(IO_M), .G2B_N(1'b0),
        .Y_N(MEM_Y_N)
    );
    wire RAM_CS_N = MEM_Y_N[0];     // Y0_N, pin 15 -> RAM pin 20
    wire ROM_CE_N = MEM_Y_N[7];     // Y7_N, pin 7  -> ROM pin 20

    // ---------------- Decoder #2: I/O ----------------
    wire [7:0] IO_Y_N;
    ttl_74ls138 u_dec_io (
        .A(LA[2]), .B(LA[3]), .C(LA[4]),
        .G1(IO_M), .G2A_N(1'b0), .G2B_N(1'b0),
        .Y_N(IO_Y_N)
    );
    wire PPI_CS_N = IO_Y_N[0];      // Y0_N, pin 15 -> 8255A pin 6

    // ---------------- Memory ----------------
    // A0-A7 from latch #1, A8-A12 straight from 8088 pins 8, 7, 6, 5, 4.
    wire [12:0] MA = {A8_A15[4:0], LA};

    sram_6264 u_ram (
        .A(MA), .D(D),
        .CE1_N(RAM_CS_N), .CE2(1'b1),
        .OE_N(RD_N), .WE_N(WR_N)
    );

    eeprom_28c64 #(.HEX_FILE(ROM_HEX)) u_rom (
        .A(MA), .D(D),
        .CE_N(ROM_CE_N), .OE_N(RD_N),
        .WE_N(1'b1)                 // pin 27 -> +5V
    );

    // ---------------- 8255A ----------------
    ppi_8255 u_ppi (
        .D(D), .RD_N(RD_N), .WR_N(WR_N), .CS_N(PPI_CS_N),
        .A0(LA[0]), .A1(LA[1]), .RESET(RESET),
        .PA(PA), .PB(PB), .PC(PC)
    );

    // ---------------- LCD 16x2 (HD44780) ----------------
    // D0-D7 <- PA0-PA7, RS <- PB0, E <- PB2 (10k pull-down to GND), RW -> GND.
    pulldown (PB[2]);
    lcd_hd44780 #(.CHECK_TIMING(LCD_CHECK_TIMING)) u_lcd (
        .RS(PB[0]), .E(PB[2]), .D(PA)
    );

    // ---------------- 4x4 keypad ----------------
    // Rows <- PC0-PC3 (through Schottky diodes), columns -> PC4-PC7 with 10k pull-ups.
    pullup (PC[4]);
    pullup (PC[5]);
    pullup (PC[6]);
    pullup (PC[7]);
    keypad_4x4 u_keypad (
        .ROW(PC[3:0]), .COL(PC[7:4])
    );
endmodule

`default_nettype wire
