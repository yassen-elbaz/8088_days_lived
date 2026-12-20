`timescale 1ns/1ps
`default_nettype none

// 8255A programmable peripheral interface, mode 0 only (functional model).
// Pins: 34..27 D0-D7, 5 RD_N, 36 WR_N, 6 CS_N, 9 A0, 8 A1, 35 RESET,
//       PA0-PA7, PB0-PB7, PC0-PC7.
// Port select (A1 A0): 00 = A, 01 = B, 10 = C, 11 = control.
// Writes are taken on the rising edge of WR_N (end of the write pulse).
module ppi_8255 (
    inout  wire [7:0] D,
    input  wire       RD_N,
    input  wire       WR_N,
    input  wire       CS_N,
    input  wire       A0,
    input  wire       A1,
    input  wire       RESET,
    inout  wire [7:0] PA,
    inout  wire [7:0] PB,
    inout  wire [7:0] PC
);
    reg [7:0] ctrl;               // last mode word
    reg [7:0] la, lb, lc;         // output latches

    // Direction from the mode word: 1 = input.
    wire a_in   = ctrl[4];
    wire cu_in  = ctrl[3];
    wire b_in   = ctrl[1];
    wire cl_in  = ctrl[0];

    assign PA      = a_in  ? 8'bz : la;
    assign PB      = b_in  ? 8'bz : lb;
    assign PC[7:4] = cu_in ? 4'bz : lc[7:4];
    assign PC[3:0] = cl_in ? 4'bz : lc[3:0];

    wire [1:0] port = {A1, A0};

    // Read data: inputs read the pins, outputs read the latch.
    reg [7:0] rdata;
    always @* begin
        case (port)
            2'b00: rdata = a_in ? PA : la;
            2'b01: rdata = b_in ? PB : lb;
            2'b10: rdata = {cu_in ? PC[7:4] : lc[7:4], cl_in ? PC[3:0] : lc[3:0]};
            default: rdata = 8'hFF;   // control register is write-only
        endcase
    end

    assign D = (!CS_N && !RD_N && WR_N) ? rdata : 8'bz;

    // Count of accepted writes per register, for testbench checks.
    integer writes_a = 0, writes_b = 0, writes_c = 0, writes_ctrl = 0;

    always @(posedge WR_N or posedge RESET) begin
        if (RESET) begin
            ctrl <= 8'h9B;            // all ports input after reset
            la <= 8'h00; lb <= 8'h00; lc <= 8'h00;
        end else if (!CS_N) begin
            case (port)
                2'b00: begin la <= D; writes_a = writes_a + 1; end
                2'b01: begin lb <= D; writes_b = writes_b + 1; end
                2'b10: begin lc <= D; writes_c = writes_c + 1; end
                2'b11: begin
                    writes_ctrl = writes_ctrl + 1;
                    if (D[7]) begin
                        if (D[6:5] != 2'b00 || D[2] != 1'b0)
                            $display("PPI_8255: mode %b/%b not modelled (word %02h)", D[6:5], D[2], D);
                        ctrl <= D;
                        la <= 8'h00; lb <= 8'h00; lc <= 8'h00;   // mode set clears outputs
                    end else begin
                        lc[D[3:1]] <= D[0];                      // bit set/reset on port C
                    end
                end
            endcase
        end
    end
endmodule

`default_nettype wire
