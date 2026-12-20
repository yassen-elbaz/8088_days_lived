`timescale 1ns/1ps
`default_nettype none

// AT28C64B 8K x 8 EEPROM, read-only use (WE_N tied HIGH on the board).
// Pins: 2-10,21,23-25 A0-A12, 11-13/15-19 D0-D7, 20 CE_N, 22 OE_N, 27 WE_N.
// The image is loaded from HEX_FILE (one byte per line, $readmemh format).
module eeprom_28c64 #(
    parameter HEX_FILE = "rom.hex",
    parameter T_ACC = 150,       // AT28C64B-15: address -> data
    parameter T_OE  = 70,
    parameter T_DF  = 50
) (
    input  wire [12:0] A,
    inout  wire [7:0]  D,
    input  wire        CE_N,
    input  wire        OE_N,
    input  wire        WE_N
);
    reg [7:0] mem [0:8191];
    integer i;
    initial begin
        for (i = 0; i < 8192; i = i + 1) mem[i] = 8'hFF;
        $readmemh(HEX_FILE, mem);
    end

    wire reading = !CE_N && !OE_N && WE_N;

    wire [7:0] q = mem[A];
    wire [7:0] q_d;
    wire       drive;
    assign #(T_ACC) q_d = q;
    assign #(T_OE, T_DF) drive = reading;

    assign D = drive ? q_d : 8'bz;

    // A write needs WE_N low; on this board it is tied HIGH.
    always @(negedge WE_N)
        if (!CE_N) $display("EEPROM: unexpected write strobe at %t", $time);
endmodule

`default_nettype wire
