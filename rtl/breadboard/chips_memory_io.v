`timescale 1ns/1ps
`default_nettype none

// Memory, 8255A, LCD and keypad: pin-numbered wrappers around the functional
// models in rtl/board.

// ---------------------------------------------------------------------------
// UM6264 8K x 8 SRAM, 28-pin DIP
//  1 NC   2 A12  3 A7  4 A6  5 A5  6 A4  7 A3  8 A2  9 A1 10 A0 11 D0 12 D1 13 D2 14 GND
// 15 D3  16 D4  17 D5 18 D6 19 D7 20 CE1_N 21 A10 22 OE_N 23 A11 24 A9 25 A8 26 CE2 27 WE_N 28 VCC
module chip_um6264 (
    input  wire pin1,
    input  wire pin2, pin3, pin4, pin5, pin6, pin7, pin8, pin9, pin10,  // A12, A7..A0
    inout  wire pin11, pin12, pin13,                                    // D0..D2
    input  wire pin14,                                                  // GND
    inout  wire pin15, pin16, pin17, pin18, pin19,                      // D3..D7
    input  wire pin20,                                                  // CE1_N
    input  wire pin21,                                                  // A10
    input  wire pin22,                                                  // OE_N
    input  wire pin23, pin24, pin25,                                    // A11, A9, A8
    input  wire pin26,                                                  // CE2
    input  wire pin27,                                                  // WE_N
    input  wire pin28                                                   // VCC
);
    tri [7:0] d;
    tran (pin11, d[0]); tran (pin12, d[1]); tran (pin13, d[2]); tran (pin15, d[3]);
    tran (pin16, d[4]); tran (pin17, d[5]); tran (pin18, d[6]); tran (pin19, d[7]);

    sram_6264 u (
        .A({pin2, pin23, pin21, pin24, pin25, pin3, pin4, pin5, pin6, pin7, pin8, pin9, pin10}),
        .D(d), .CE1_N(pin20), .CE2(pin26), .OE_N(pin22), .WE_N(pin27)
    );

    initial #1 if (pin28 !== 1'b1 || pin14 !== 1'b0)
        $display("POWER ERROR: %m Vcc(28)=%b GND(14)=%b", pin28, pin14);
endmodule

// ---------------------------------------------------------------------------
// AT28C64B 8K x 8 EEPROM, 28-pin DIP (same address/data pins as the 6264)
//  1 NC  20 CE_N  22 OE_N  26 NC  27 WE_N  28 VCC  14 GND
module chip_at28c64b #(
    parameter HEX_FILE = "rom.hex"
) (
    input  wire pin1,
    input  wire pin2, pin3, pin4, pin5, pin6, pin7, pin8, pin9, pin10,
    inout  wire pin11, pin12, pin13,
    input  wire pin14,
    inout  wire pin15, pin16, pin17, pin18, pin19,
    input  wire pin20,                                                  // CE_N
    input  wire pin21,
    input  wire pin22,                                                  // OE_N
    input  wire pin23, pin24, pin25,
    input  wire pin26,
    input  wire pin27,                                                  // WE_N
    input  wire pin28
);
    tri [7:0] d;
    tran (pin11, d[0]); tran (pin12, d[1]); tran (pin13, d[2]); tran (pin15, d[3]);
    tran (pin16, d[4]); tran (pin17, d[5]); tran (pin18, d[6]); tran (pin19, d[7]);

    eeprom_28c64 #(.HEX_FILE(HEX_FILE)) u (
        .A({pin2, pin23, pin21, pin24, pin25, pin3, pin4, pin5, pin6, pin7, pin8, pin9, pin10}),
        .D(d), .CE_N(pin20), .OE_N(pin22), .WE_N(pin27)
    );

    initial #1 begin
        if (pin28 !== 1'b1 || pin14 !== 1'b0)
            $display("POWER ERROR: %m Vcc(28)=%b GND(14)=%b", pin28, pin14);
        if (pin27 !== 1'b1)
            $display("STRAP ERROR: %m WE_N (pin 27) = %b, must be tied HIGH or the ROM can be overwritten", pin27);
    end
endmodule

// ---------------------------------------------------------------------------
// 8255A PPI, 40-pin DIP
//  1 PA3  2 PA2  3 PA1  4 PA0  5 RD_N  6 CS_N  7 GND  8 A1  9 A0
// 10 PC7 11 PC6 12 PC5 13 PC4 14 PC0 15 PC1 16 PC2 17 PC3
// 18 PB0 19 PB1 20 PB2 21 PB3 22 PB4 23 PB5 24 PB6 25 PB7 26 VCC
// 27 D7 28 D6 29 D5 30 D4 31 D3 32 D2 33 D1 34 D0 35 RESET 36 WR_N
// 37 PA7 38 PA6 39 PA5 40 PA4
module chip_8255a (
    inout  wire pin1, pin2, pin3, pin4,                                // PA3..PA0
    input  wire pin5,                                                  // RD_N
    input  wire pin6,                                                  // CS_N
    input  wire pin7,                                                  // GND
    input  wire pin8, pin9,                                            // A1, A0
    inout  wire pin10, pin11, pin12, pin13,                            // PC7..PC4
    inout  wire pin14, pin15, pin16, pin17,                            // PC0..PC3
    inout  wire pin18, pin19, pin20, pin21, pin22, pin23, pin24, pin25, // PB0..PB7
    input  wire pin26,                                                 // VCC
    inout  wire pin27, pin28, pin29, pin30, pin31, pin32, pin33, pin34, // D7..D0
    input  wire pin35,                                                 // RESET
    input  wire pin36,                                                 // WR_N
    inout  wire pin37, pin38, pin39, pin40                             // PA7..PA4
);
    tri [7:0] d, pa, pb, pc;
    tran (pin34, d[0]); tran (pin33, d[1]); tran (pin32, d[2]); tran (pin31, d[3]);
    tran (pin30, d[4]); tran (pin29, d[5]); tran (pin28, d[6]); tran (pin27, d[7]);
    tran (pin4, pa[0]); tran (pin3, pa[1]); tran (pin2, pa[2]); tran (pin1, pa[3]);
    tran (pin40, pa[4]); tran (pin39, pa[5]); tran (pin38, pa[6]); tran (pin37, pa[7]);
    tran (pin18, pb[0]); tran (pin19, pb[1]); tran (pin20, pb[2]); tran (pin21, pb[3]);
    tran (pin22, pb[4]); tran (pin23, pb[5]); tran (pin24, pb[6]); tran (pin25, pb[7]);
    tran (pin14, pc[0]); tran (pin15, pc[1]); tran (pin16, pc[2]); tran (pin17, pc[3]);
    tran (pin13, pc[4]); tran (pin12, pc[5]); tran (pin11, pc[6]); tran (pin10, pc[7]);

    ppi_8255 u (
        .D(d), .RD_N(pin5), .WR_N(pin36), .CS_N(pin6), .A0(pin9), .A1(pin8),
        .RESET(pin35), .PA(pa), .PB(pb), .PC(pc)
    );

    initial #1 if (pin26 !== 1'b1 || pin7 !== 1'b0)
        $display("POWER ERROR: %m Vcc(26)=%b GND(7)=%b", pin26, pin7);
endmodule

// ---------------------------------------------------------------------------
// 16x2 LCD module (HD44780), 16-pin header
//  1 VSS  2 VDD  3 VO  4 RS  5 RW  6 E  7..14 D0..D7  15 A (backlight +)  16 K (backlight -)
module lcd_1602 #(
    parameter CHECK_TIMING = 1
) (
    input wire pin1, pin2, pin3, pin4, pin5, pin6,
    input wire pin7, pin8, pin9, pin10, pin11, pin12, pin13, pin14,
    input wire pin15, pin16
);
    lcd_hd44780 #(.CHECK_TIMING(CHECK_TIMING)) u (
        .RS(pin4), .E(pin6),
        .D({pin14, pin13, pin12, pin11, pin10, pin9, pin8, pin7})
    );

    initial #1 begin
        if (pin2 !== 1'b1 || pin1 !== 1'b0)
            $display("POWER ERROR: %m VDD(2)=%b VSS(1)=%b", pin2, pin1);
        if (pin5 !== 1'b0)
            $display("STRAP ERROR: %m RW (pin 5) = %b, must be tied to GND (write-only)", pin5);
    end
endmodule

// ---------------------------------------------------------------------------
// 4x4 membrane keypad, 8-pin connector. Pin order differs between makers;
// here pins 1-4 are rows R0-R3 and pins 5-8 are columns C0-C3.
// Layout: R0 = 1 2 3 A, R1 = 4 5 6 B, R2 = 7 8 9 C, R3 = * 0 # D (C0..C3 left to right).
// Each key is a switch between its row and column (bidirectional).
module keypad_4x4_pins (
    inout wire pin1, pin2, pin3, pin4,    // R0..R3
    inout wire pin5, pin6, pin7, pin8     // C0..C3
);
    reg [15:0] pressed = 16'h0000;        // bit row*4 + col, set by the testbench

    tranif1 (pin1, pin5, pressed[0]);  tranif1 (pin1, pin6, pressed[1]);
    tranif1 (pin1, pin7, pressed[2]);  tranif1 (pin1, pin8, pressed[3]);
    tranif1 (pin2, pin5, pressed[4]);  tranif1 (pin2, pin6, pressed[5]);
    tranif1 (pin2, pin7, pressed[6]);  tranif1 (pin2, pin8, pressed[7]);
    tranif1 (pin3, pin5, pressed[8]);  tranif1 (pin3, pin6, pressed[9]);
    tranif1 (pin3, pin7, pressed[10]); tranif1 (pin3, pin8, pressed[11]);
    tranif1 (pin4, pin5, pressed[12]); tranif1 (pin4, pin6, pressed[13]);
    tranif1 (pin4, pin7, pressed[14]); tranif1 (pin4, pin8, pressed[15]);

    function integer key_index(input [7:0] k);
        case (k)
            "1": key_index = 0;  "2": key_index = 1;  "3": key_index = 2;  "A": key_index = 3;
            "4": key_index = 4;  "5": key_index = 5;  "6": key_index = 6;  "B": key_index = 7;
            "7": key_index = 8;  "8": key_index = 9;  "9": key_index = 10; "C": key_index = 11;
            "*": key_index = 12; "0": key_index = 13; "#": key_index = 14; "D": key_index = 15;
            default: key_index = -1;
        endcase
    endfunction
endmodule

`default_nettype wire
