`timescale 1ns/1ps
`default_nettype none

// 74LS-series logic, pin-numbered wrappers around the functional models in rtl/board
// and rtl/models.

// ---------------------------------------------------------------------------
// 74LS373 octal transparent latch, 20-pin DIP
//  1 OE_N  2 Q0  3 D0  4 D1  5 Q1  6 Q2  7 D2  8 D3  9 Q3 10 GND
// 11 LE   12 Q4 13 D4 14 D5 15 Q5 16 Q6 17 D6 18 D7 19 Q7 20 VCC
module chip_74ls373 (
    input  wire pin1,                 // OE_N
    output wire pin2,  pin5,  pin6,  pin9,  pin12, pin15, pin16, pin19,   // Q0..Q7
    input  wire pin3,  pin4,  pin7,  pin8,  pin13, pin14, pin17, pin18,   // D0..D7
    input  wire pin10,                // GND
    input  wire pin11,                // LE
    input  wire pin20                 // VCC
);
    wire [7:0] q;
    ttl_74ls373 u (
        .D({pin18, pin17, pin14, pin13, pin8, pin7, pin4, pin3}),
        .LE(pin11), .OE_N(pin1), .Q(q)
    );
    assign {pin19, pin16, pin15, pin12, pin9, pin6, pin5, pin2} = q;

    initial #1 if (pin20 !== 1'b1 || pin10 !== 1'b0)
        $display("POWER ERROR: %m Vcc(20)=%b GND(10)=%b", pin20, pin10);
endmodule

// ---------------------------------------------------------------------------
// 74LS245 octal bus transceiver, 20-pin DIP
//  1 DIR  2 A1  3 A2  4 A3  5 A4  6 A5  7 A6  8 A7  9 A8 10 GND
// 11 B8  12 B7 13 B6 14 B5 15 B4 16 B3 17 B2 18 B1 19 OE_N 20 VCC
// DIR HIGH: A -> B. DIR LOW: B -> A.
module chip_74ls245 (
    input  wire pin1,                                                   // DIR
    inout  wire pin2, pin3, pin4, pin5, pin6, pin7, pin8, pin9,         // A1..A8
    input  wire pin10,                                                  // GND
    inout  wire pin11, pin12, pin13, pin14, pin15, pin16, pin17, pin18, // B8..B1
    input  wire pin19,                                                  // OE_N
    input  wire pin20                                                   // VCC
);
    tri [7:0] a, b;
    tran (pin2, a[0]); tran (pin3, a[1]); tran (pin4, a[2]); tran (pin5, a[3]);
    tran (pin6, a[4]); tran (pin7, a[5]); tran (pin8, a[6]); tran (pin9, a[7]);
    tran (pin18, b[0]); tran (pin17, b[1]); tran (pin16, b[2]); tran (pin15, b[3]);
    tran (pin14, b[4]); tran (pin13, b[5]); tran (pin12, b[6]); tran (pin11, b[7]);

    ls245_timed u (.A(a), .B(b), .DIR(pin1), .OE_N(pin19));

    initial #1 if (pin20 !== 1'b1 || pin10 !== 1'b0)
        $display("POWER ERROR: %m Vcc(20)=%b GND(10)=%b", pin20, pin10);
endmodule

// ---------------------------------------------------------------------------
// 74LS138 3-to-8 decoder, 16-pin DIP
//  1 A  2 B  3 C  4 G2A_N  5 G2B_N  6 G1  7 Y7_N  8 GND
//  9 Y6_N 10 Y5_N 11 Y4_N 12 Y3_N 13 Y2_N 14 Y1_N 15 Y0_N 16 VCC
module chip_74ls138 (
    input  wire pin1, pin2, pin3,     // A, B, C
    input  wire pin4, pin5,           // G2A_N, G2B_N
    input  wire pin6,                 // G1
    output wire pin7,                 // Y7_N
    input  wire pin8,                 // GND
    output wire pin9, pin10, pin11, pin12, pin13, pin14, pin15,   // Y6_N..Y0_N
    input  wire pin16                 // VCC
);
    wire [7:0] y;
    ttl_74ls138 u (
        .A(pin1), .B(pin2), .C(pin3), .G1(pin6), .G2A_N(pin4), .G2B_N(pin5), .Y_N(y)
    );
    assign {pin7, pin9, pin10, pin11, pin12, pin13, pin14, pin15} = y;

    initial #1 if (pin16 !== 1'b1 || pin8 !== 1'b0)
        $display("POWER ERROR: %m Vcc(16)=%b GND(8)=%b", pin16, pin8);
endmodule

`default_nettype wire
