`timescale 1ns/1ps
`default_nettype none

// UM6264 8K x 8 static RAM (functional model with access times).
// Pins: 2-10,21,23-25 A0-A12, 11-13/15-19 D0-D7, 20 CE1_N, 26 CE2, 22 OE_N, 27 WE_N.
// Write: data is stored on the rising edge of WE_N while selected.
module sram_6264 #(
    parameter T_ACC = 100,       // address -> data
    parameter T_OE  = 50,        // OE/CE -> data driven
    parameter T_DF  = 30         // OE/CE -> data released
) (
    input  wire [12:0] A,
    inout  wire [7:0]  D,
    input  wire        CE1_N,
    input  wire        CE2,
    input  wire        OE_N,
    input  wire        WE_N
);
    reg [7:0] mem [0:8191];
    integer i;
    initial for (i = 0; i < 8192; i = i + 1) mem[i] = 8'h00;

    wire selected = !CE1_N && CE2;
    wire reading  = selected && !OE_N && WE_N;

    wire [7:0] q = mem[A];
    wire [7:0] q_d;
    wire       drive;
    assign #(T_ACC) q_d = q;
    assign #(T_OE, T_DF) drive = reading;

    assign D = drive ? q_d : 8'bz;

    // Count of completed writes, for testbench checks.
    integer write_count = 0;

    always @(posedge WE_N) begin
        if (selected) begin
            mem[A] <= D;
            write_count = write_count + 1;
        end
    end
endmodule

`default_nettype wire
