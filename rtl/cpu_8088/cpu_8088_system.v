`timescale 1ns/1ps
`default_nettype none

module cpu_8088_system (
    input  wire       CLK,
    input  wire       RESET,
    input  wire       READY,
    input  wire       intr,
    input  wire       nmi,

    inout  wire [7:0] AD,
    output wire [7:0] A8_A15,
    output wire [3:0] A16_S3_A19_S6,

    output wire ALE,
    output wire DEN_N,
    output wire DT_R,
    output wire RD_N,
    output wire WR_N,
    output wire IO_M,
    output wire SSO,

    output wire inta
);

    // CPU internal 16-bit bus.
    wire [19:0] cpu_addr;
    wire [15:0] cpu_dout;
    wire [15:0] cpu_din;
    wire cpu_wr;
    wire cpu_rd;
    wire cpu_io;
    wire cpu_word;
    wire cpu_ready;

    // Adapter-to-BIU request interface.
    wire        req_valid;
    wire        req_write;
    wire        req_io;
    wire [19:0] req_addr;
    wire [7:0]  req_wdata;
    wire        req_ready;
    wire        req_done;
    wire [7:0]  req_rdata;

    // CPU core.
    z8086 #(
        .POPF_HI_IS_F(1'b1)
    ) u_cpu (
        .clk     (CLK),
        .reset_n (~RESET),
        .addr    (cpu_addr),
        .din     (cpu_din),
        .dout    (cpu_dout),
        .wr      (cpu_wr),
        .rd      (cpu_rd),
        .io      (cpu_io),
        .word    (cpu_word),
        .ready   (cpu_ready),
        .intr    (intr),
        .nmi     (nmi),
        .inta    (inta)
    );

    // 16-bit CPU bus to 8-bit 8088 transaction adapter.
    cpu_8088_adapter u_adapter (
        .clk       (CLK),
        .reset     (RESET),
        .cpu_addr  (cpu_addr),
        .cpu_dout  (cpu_dout),
        .cpu_rd    (cpu_rd),
        .cpu_wr    (cpu_wr),
        .cpu_io    (cpu_io),
        .cpu_word  (cpu_word),
        .cpu_din   (cpu_din),
        .cpu_ready (cpu_ready),

        .req_valid (req_valid),
        .req_write (req_write),
        .req_io    (req_io),
        .req_addr  (req_addr),
        .req_wdata (req_wdata),
        .req_ready (req_ready),
        .req_done  (req_done),
        .req_rdata (req_rdata)
    );

    // 8088 minimum-mode Bus Interface Unit.
    biu_8088_min u_biu (
        .clk                (CLK),
        .reset              (RESET),
        .ready              (READY),

        .req_valid          (req_valid),
        .req_write          (req_write),
        .req_io             (req_io),
        .req_addr           (req_addr),
        .req_wdata          (req_wdata),
        .req_status         (4'h0),
        .req_sso            (1'b0),
        .req_ready          (req_ready),
        .req_done           (req_done),
        .req_rdata          (req_rdata),

        .AD                 (AD),
        .A8_A15             (A8_A15),
        .A16_S3_A19_S6      (A16_S3_A19_S6),
        .ALE                (ALE),
        .DEN_N              (DEN_N),
        .DT_R               (DT_R),
        .RD_N               (RD_N),
        .WR_N               (WR_N),
        .IO_M               (IO_M),
        .SSO                (SSO),
        .debug_state        ()
    );


endmodule

`default_nettype wire
