
`timescale 1ns/1ps
`default_nettype none

// Intel 8088 Minimum Mode bus-cycle sequencing model.
//
// Development model:
// - 8-bit multiplexed AD bus
// - T1, T2, T3, optional Tw, T4
// - Memory and I/O transactions
// - READY-controlled wait states
//
// Not yet a fully timing-qualified 8088 pin model.
// Exact sub-cycle delays, HOLD/HLDA and INTA remain future work.

module biu_8088_min (
    input  wire        clk,
    input  wire        reset,
    input  wire        ready,

    input  wire        req_valid,
    input  wire        req_write,
    input  wire        req_io,
    input  wire [19:0] req_addr,
    input  wire [7:0]  req_wdata,
    input  wire [3:0]  req_status, // {S6,S5,S4,S3}
    input  wire        req_sso,

    output wire        req_ready,
    output reg         req_done,
    output reg  [7:0]  req_rdata,

    inout  wire [7:0]  AD,

    output reg  [7:0]  A8_A15,
    output reg  [3:0]  A16_S3_A19_S6,

    output wire        ALE,
    output wire        DEN_N,
    output wire        DT_R,
    output wire        RD_N,
    output wire        WR_N,
    output wire        IO_M,
    output wire        SSO,
    output wire [3:0]  debug_state
);

    localparam [2:0]
        IDLE = 3'd0,
        T1   = 3'd1,
        T2   = 3'd2,
        T3   = 3'd3,
        TW   = 3'd4,
        T4   = 3'd5;

    reg [2:0] state;

    // Debug-only visibility of the internal bus-cycle state.
    assign debug_state = {1'b0, state};

    reg [19:0] address_reg;
    reg [7:0]  write_data_reg;
    reg [3:0]  status_reg;
    reg        write_reg;
    reg        io_reg;
    reg        sso_reg;

    reg        ad_drive;
    reg [7:0]  ad_out;

    assign AD = ad_drive ? ad_out : 8'bz;

    assign req_ready = (state == IDLE);

    // ALE is HIGH during CLK low in T1.
    assign ALE = (state == T1) && !clk;

    // Address/status pins carry address in T1.
    // They carry S6:S3 during T2, T3, Tw and T4.
    // For I/O cycles, upper address bits are zero in T1.

    // Direction: HIGH = CPU transmits, LOW = CPU receives.
    assign DT_R = write_reg;

    // I/O is HIGH; memory is LOW.
    assign IO_M = io_reg;

    // SSO is supplied as transaction status.
    assign SSO = sso_reg;

    // Read and write strobes.
    // A state starts at the rising CLK edge, so CLK is HIGH in the first part of
    // each state and LOW in the second part. RD goes active in the LOW part of T2
    // (after the AD bus has turned around, together with DEN) and stays active
    // through T3 and any Tw: one continuous pulse per read, as on a real 8088.
    //
    // t2_low is set at the falling CLK edge inside T2 and is still set when the
    // state moves T2 -> T3, so only one signal changes at that rising edge and RD
    // has no zero-width gap there. (Before Phase 11, RD used the HIGH part of T2
    // and "clk" directly: every read showed two pulses, a short one in T2 and
    // one in T3, and DEN had the same gap.)
    reg t2_low;
    always @(negedge clk) t2_low <= (state == T2);

    assign RD_N =
        !((state == T2 && t2_low && !write_reg) ||
          (state == T3 && !write_reg) ||
          (state == TW && !write_reg));

    assign WR_N =
        !((state == T2 && write_reg) ||
          (state == T3 && write_reg) ||
          (state == TW && write_reg));

    // DEN is active LOW.
    // Read: middle of T2 through middle of T4.
    // Write: beginning of T2 through middle of T4.
    assign DEN_N =
        !((state == T2 && (write_reg || t2_low)) ||
          (state == T3) ||
          (state == TW) ||
          (state == T4 && clk));

    // AD bus:
    // T1: CPU drives low address byte.
    // Write data: CPU drives during T2, T3, Tw, T4.
    // Read data: external memory/peripheral drives AD.
    always @(*) begin
        ad_drive = 1'b0;
        ad_out   = 8'h00;

        if (state == T1) begin
            ad_drive = 1'b1;
            ad_out   = address_reg[7:0];
        end else if (write_reg &&
                    (state == T2 || state == T3 ||
                     state == TW || state == T4)) begin
            ad_drive = 1'b1;
            ad_out   = write_data_reg;
        end
    end

    // Bus-cycle sequencer.
    // One state occupies one complete CLK period.
    always @(posedge clk) begin
        if (reset) begin
            state         <= IDLE;
            address_reg   <= 20'h00000;
            write_data_reg<= 8'h00;
            status_reg    <= 4'h0;
            write_reg     <= 1'b0;
            io_reg        <= 1'b0;
            sso_reg       <= 1'b0;

            A8_A15        <= 8'h00;
            A16_S3_A19_S6 <= 4'h0;

            req_done      <= 1'b0;
            req_rdata     <= 8'h00;
        end else begin
            req_done <= 1'b0;

            case (state)

                IDLE: begin
                    if (req_valid) begin
                        address_reg    <= req_addr;
                        write_data_reg <= req_wdata;
                        status_reg     <= req_status;
                        write_reg      <= req_write;
                        io_reg         <= req_io;
                        sso_reg        <= req_sso;

                        A8_A15 <= req_addr[15:8];

                        if (req_io)
                            A16_S3_A19_S6 <= 4'h0;
                        else
                            A16_S3_A19_S6 <= req_addr[19:16];

                        state <= T1;
                    end
                end

                T1: begin
                    A16_S3_A19_S6 <= status_reg;
                    state <= T2;
                end

                T2: begin
                    // T2 always advances to T3.
                    state <= T3;
                end

                T3: begin
                    // Check READY at the end of T3.
                    if (ready) begin
                        if (!write_reg)
                            req_rdata <= AD;
                        state <= T4;
                    end else begin
                        state <= TW;
                    end
                end

                TW: begin
                    // Remain in Tw until READY is asserted.
                    if (ready) begin
                        if (!write_reg)
                            req_rdata <= AD;
                        state <= T4;
                    end
                end

                T4: begin
                    req_done <= 1'b1;
                    state <= IDLE;
                end

                default: begin
                    state <= IDLE;
                end

            endcase
        end
    end

endmodule

`default_nettype wire
