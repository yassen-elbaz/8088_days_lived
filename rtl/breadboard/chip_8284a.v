`timescale 1ns/1ps
`default_nettype none

// Intel 8284A clock generator, 18-pin DIP, pin-numbered (functional model).
//
//  1 CSYNC    2 PCLK   3 AEN1_N  4 RDY1   5 READY  6 RDY2   7 AEN2_N  8 CLK   9 GND
// 10 RESET   11 RES_N 12 OSC    13 F/C_N 14 EFI   15 ASYNC_N 16 X2   17 X1   18 VCC
//
// - Oscillator: X1/X2 crystal (F/C_N = 0) or EFI (F/C_N = 1); OSC = oscillator.
// - CLK = oscillator / 3, HIGH for 1/3 of the period (33% duty, as the 8284A).
// - PCLK = CLK / 2.
// - RESET = RES_N inverted, synchronised to the falling edge of CLK.
// - READY = (RDY1 & !AEN1_N) | (RDY2 & !AEN2_N), synchronised:
//   ASYNC_N = 0: two stages (rising then falling CLK edge); 1: one stage.
module chip_8284a (
    input  wire pin1,   // CSYNC
    output wire pin2,   // PCLK
    input  wire pin3,   // AEN1_N
    input  wire pin4,   // RDY1
    output wire pin5,   // READY
    input  wire pin6,   // RDY2
    input  wire pin7,   // AEN2_N
    output wire pin8,   // CLK
    input  wire pin9,   // GND
    output wire pin10,  // RESET
    input  wire pin11,  // RES_N
    output wire pin12,  // OSC
    input  wire pin13,  // F/C_N
    input  wire pin14,  // EFI
    input  wire pin15,  // ASYNC_N
    input  wire pin16,  // X2
    input  wire pin17,  // X1
    input  wire pin18   // VCC
);
    // Oscillator source
    wire osc = (pin13 === 1'b1) ? pin14 : pin17;
    assign pin12 = osc;

    // Divide by 3, 33% duty
    reg [1:0] div = 2'd0;
    reg       clk = 1'b0;
    always @(posedge osc) begin
        if (pin1 === 1'b1) div <= 2'd0;              // CSYNC holds the divider
        else div <= (div == 2'd2) ? 2'd0 : div + 2'd1;
    end
    always @(posedge osc) clk <= (pin1 !== 1'b1) && (div == 2'd2);   // HIGH for 1 of 3 osc periods
    assign pin8 = clk;

    reg pclk = 1'b0;
    always @(negedge clk) pclk <= ~pclk;
    assign pin2 = pclk;

    // RESET
    reg reset = 1'b1;
    always @(negedge clk) reset <= (pin11 !== 1'b1);
    assign pin10 = reset;

    // READY
    wire rdy_in = (pin4 === 1'b1 && pin3 === 1'b0) || (pin6 === 1'b1 && pin7 === 1'b0);
    reg  rdy_s1 = 1'b0, ready = 1'b0;
    always @(posedge clk) rdy_s1 <= rdy_in;
    always @(negedge clk) ready  <= (pin15 === 1'b0) ? rdy_s1 : rdy_in;
    assign pin5 = ready;

    // Power check
    initial #1 if (pin18 !== 1'b1 || pin9 !== 1'b0)
        $display("POWER ERROR: %m Vcc(18)=%b GND(9)=%b", pin18, pin9);
endmodule

`default_nettype wire
