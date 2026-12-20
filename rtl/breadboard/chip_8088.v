`timescale 1ns/1ps
`default_nettype none

// Intel 8088 CPU, 40-pin DIP, minimum mode, pin-numbered.
// Wraps cpu_8088_system (z8086 core + 8088 adapter + minimum-mode BIU).
//
//  1 GND    2 A14   3 A13   4 A12   5 A11   6 A10   7 A9    8 A8
//  9 AD7   10 AD6  11 AD5  12 AD4  13 AD3  14 AD2  15 AD1  16 AD0
// 17 NMI   18 INTR 19 CLK  20 GND  21 RESET 22 READY 23 TEST_N 24 INTA_N
// 25 ALE   26 DEN_N 27 DT/R_N 28 IO/M_N 29 WR_N 30 HLDA 31 HOLD 32 RD_N
// 33 MN/MX_N 34 SS0_N 35 A19/S6 36 A18/S5 37 A17/S4 38 A16/S3 39 A15 40 VCC
//
// Strap checks: MN/MX_N must be HIGH (minimum mode is what is modelled),
// HOLD must stay LOW (bus hold is not modelled).
module chip_8088 (
    input  wire pin1,                                    // GND
    output wire pin2, pin3, pin4, pin5, pin6, pin7, pin8, // A14..A8
    inout  wire pin9, pin10, pin11, pin12, pin13, pin14, pin15, pin16, // AD7..AD0
    input  wire pin17,  // NMI
    input  wire pin18,  // INTR
    input  wire pin19,  // CLK
    input  wire pin20,  // GND
    input  wire pin21,  // RESET
    input  wire pin22,  // READY
    input  wire pin23,  // TEST_N
    output wire pin24,  // INTA_N
    output wire pin25,  // ALE
    output wire pin26,  // DEN_N
    output wire pin27,  // DT/R_N
    output wire pin28,  // IO/M_N
    output wire pin29,  // WR_N
    output wire pin30,  // HLDA
    input  wire pin31,  // HOLD
    output wire pin32,  // RD_N
    input  wire pin33,  // MN/MX_N
    output wire pin34,  // SS0_N
    output wire pin35,  // A19/S6
    output wire pin36,  // A18/S5
    output wire pin37,  // A17/S4
    output wire pin38,  // A16/S3
    output wire pin39,  // A15
    input  wire pin40   // VCC
);
    tri  [7:0] AD;
    wire [7:0] A8_A15;
    wire [3:0] A16_A19;
    wire       inta;

    // AD7..AD0 on pins 9..16
    tran (pin9,  AD[7]);
    tran (pin10, AD[6]);
    tran (pin11, AD[5]);
    tran (pin12, AD[4]);
    tran (pin13, AD[3]);
    tran (pin14, AD[2]);
    tran (pin15, AD[1]);
    tran (pin16, AD[0]);

    cpu_8088_system u_sys (
        .CLK(pin19), .RESET(pin21), .READY(pin22),
        .intr(pin18), .nmi(pin17),
        .AD(AD), .A8_A15(A8_A15), .A16_S3_A19_S6(A16_A19),
        .ALE(pin25), .DEN_N(pin26), .DT_R(pin27),
        .RD_N(pin32), .WR_N(pin29), .IO_M(pin28), .SSO(pin34),
        .inta(inta)
    );

    assign pin8  = A8_A15[0];
    assign pin7  = A8_A15[1];
    assign pin6  = A8_A15[2];
    assign pin5  = A8_A15[3];
    assign pin4  = A8_A15[4];
    assign pin3  = A8_A15[5];
    assign pin2  = A8_A15[6];
    assign pin39 = A8_A15[7];
    assign pin38 = A16_A19[0];
    assign pin37 = A16_A19[1];
    assign pin36 = A16_A19[2];
    assign pin35 = A16_A19[3];
    assign pin24 = ~inta;
    assign pin30 = 1'b0;

    // Power and strap checks
    initial #1 begin
        if (pin40 !== 1'b1 || pin1 !== 1'b0 || pin20 !== 1'b0)
            $display("POWER ERROR: %m Vcc(40)=%b GND(1)=%b GND(20)=%b", pin40, pin1, pin20);
        if (pin33 !== 1'b1)
            $display("STRAP ERROR: %m MN/MX_N (pin 33) = %b, must be HIGH for minimum mode", pin33);
    end
    always @(pin31) if ($time > 0 && pin31 === 1'b1)
        $display("STRAP ERROR: %m HOLD (pin 31) went HIGH; bus hold is not supported on this board");
endmodule

`default_nettype wire
