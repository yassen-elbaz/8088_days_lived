`timescale 1ns/1ps
`default_nettype none

// 16-bit CPU to 8-bit 8088 BIU transaction adapter.
// Development model: normal memory and I/O transfers.
// INTA, HOLD/HLDA and exact Intel timing are not implemented.

module cpu_8088_adapter (
    input  wire        clk,
    input  wire        reset,

    input  wire [19:0] cpu_addr,
    input  wire [15:0] cpu_dout,
    input  wire        cpu_rd,
    input  wire        cpu_wr,
    input  wire        cpu_io,
    input  wire        cpu_word,
    output reg  [15:0] cpu_din,
    output reg         cpu_ready,

    output reg         req_valid,
    output reg         req_write,
    output reg         req_io,
    output reg  [19:0] req_addr,
    output reg  [7:0]  req_wdata,
    input  wire        req_ready,
    input  wire        req_done,
    input  wire [7:0]  req_rdata
);

    localparam [2:0]
        IDLE      = 3'd0,
        ISSUE     = 3'd1,
        WAIT_DONE = 3'd2,
        NEXT_BYTE = 3'd3,
        COMPLETE  = 3'd4;

    reg [2:0] state;

    reg [19:0] saved_addr;
    reg [15:0] saved_wdata;
    reg        saved_write;
    reg        saved_io;
    reg        saved_word;
    reg        second_byte;
    reg [7:0]  low_byte;

    always @(posedge clk) begin
        if (reset) begin
            state       <= IDLE;
            saved_addr  <= 20'h00000;
            saved_wdata <= 16'h0000;
            saved_write <= 1'b0;
            saved_io    <= 1'b0;
            saved_word  <= 1'b0;
            second_byte <= 1'b0;
            low_byte    <= 8'h00;

            cpu_din     <= 16'h0000;
            cpu_ready   <= 1'b0;

            req_valid   <= 1'b0;
            req_write   <= 1'b0;
            req_io      <= 1'b0;
            req_addr    <= 20'h00000;
            req_wdata   <= 8'h00;
        end else begin
            cpu_ready <= 1'b0;

            case (state)

                IDLE: begin
                    req_valid <= 1'b0;

                    if (cpu_rd || cpu_wr) begin
                        saved_addr  <= cpu_addr;
                        saved_wdata <= cpu_dout;
                        saved_write <= cpu_wr;
                        saved_io    <= cpu_io;
                        saved_word  <= cpu_word;
                        second_byte <= 1'b0;

                        req_write <= cpu_wr;
                        req_io    <= cpu_io;
                        req_addr  <= cpu_addr;
                        req_wdata <= cpu_dout[7:0];
                        req_valid <= 1'b1;

                        state <= ISSUE;
                    end
                end

                ISSUE: begin
                    if (req_ready) begin
                        req_valid <= 1'b0;
                        state <= WAIT_DONE;
                    end
                end

                WAIT_DONE: begin
                    if (req_done) begin
                        if (!saved_write) begin
                            if (!saved_word)
                                cpu_din <= {8'h00, req_rdata};
                            else if (!second_byte)
                                low_byte <= req_rdata;
                            else
                                cpu_din <= {req_rdata, low_byte};
                        end

                        if (saved_word && !second_byte) begin
                            second_byte <= 1'b1;
                            state <= NEXT_BYTE;
                        end else begin
                            state <= COMPLETE;
                        end
                    end
                end

                NEXT_BYTE: begin
                    req_addr  <= saved_addr + 20'd1;
                    req_wdata <= saved_wdata[15:8];
                    req_write <= saved_write;
                    req_io    <= saved_io;
                    req_valid <= 1'b1;
                    state <= ISSUE;
                end

                COMPLETE: begin
                    cpu_ready <= 1'b1;
                    req_valid <= 1'b0;
                    state <= IDLE;
                end

                default: begin
                    state <= IDLE;
                    req_valid <= 1'b0;
                end

            endcase
        end
    end

endmodule

`default_nettype wire
