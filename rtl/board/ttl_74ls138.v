`timescale 1ns/1ps
`default_nettype none

// 74LS138 3-to-8 decoder (functional model).
// Pins: 1 A, 2 B, 3 C, 4 G2A_N, 5 G2B_N, 6 G1, 15..9 Y0_N..Y6_N, 7 Y7_N.
module ttl_74ls138 #(
    parameter T_PD = 22          // select/enable -> output, typical ns
) (
    input  wire       A,
    input  wire       B,
    input  wire       C,
    input  wire       G1,
    input  wire       G2A_N,
    input  wire       G2B_N,
    output wire [7:0] Y_N        // Y_N[0] = Y0_N (pin 15) ... Y_N[7] = Y7_N (pin 7)
);
    wire       en  = G1 & ~G2A_N & ~G2B_N;
    wire [2:0] sel = {C, B, A};

    assign #(T_PD) Y_N = en ? ~(8'b1 << sel) : 8'hFF;
endmodule

`default_nettype wire
