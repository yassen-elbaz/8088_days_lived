`timescale 1ns/1ps
`default_nettype none

// 74LS373 octal transparent latch (functional model).
// Pins: 1 OE_N, 3/4/7/8/13/14/17/18 D0-D7, 2/5/6/9/12/15/16/19 Q0-Q7, 11 LE.
// LE high: Q follows D. LE falling: Q holds. OE_N high: Q floats.
module ttl_74ls373 #(
    parameter T_PD = 18          // D->Q / LE->Q, typical ns
) (
    input  wire [7:0] D,
    input  wire       LE,
    input  wire       OE_N,
    output wire [7:0] Q
);
    reg [7:0] latch = 8'h00;

    always @* if (LE) latch = D;

    assign #(T_PD) Q = OE_N ? 8'bz : latch;
endmodule

`default_nettype wire
