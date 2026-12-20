`timescale 1ns/1ps
`default_nettype none

// Passive parts on the breadboard, as simple digital equivalents.
// The 100 nF bypass capacitors and the 100 uF supply capacitor have no
// digital effect and are not modelled.

// Resistor used as a pull-up or pull-down: pin1 goes to the supply rail
// (+5V or GND), pin2 to the signal. The signal is pulled weakly to pin1's level,
// so any chip output overrides it.
module resistor (
    input wire pin1,    // to +5V (pull-up) or GND (pull-down)
    inout wire pin2     // signal
);
    assign (weak0, weak1) pin2 = pin1;
endmodule

// Schottky diode (BAT85, BAT43, 1N5817 or 1N5819) in a keypad row line:
// anode on the keypad side, cathode (band) on the 8255A side. A LOW cathode
// pulls the anode LOW (about 0.5 V at most, see Phase 12); a HIGH cathode
// leaves the anode free (diode blocks).
module diode_schottky (
    inout wire anode,
    input wire cathode
);
    assign anode = (cathode === 1'b0) ? 1'b0 : 1'bz;
endmodule

// 15 MHz crystal between 8284A X1 (pin 17) and X2 (pin 16).
// The 8284A's oscillator and the crystal together produce a 15 MHz
// square wave; it is driven onto pin1 (X1) here.
module crystal_15mhz (
    output reg  pin1,   // to X1
    inout  wire pin2    // to X2
);
    initial pin1 = 1'b0;
    always #(1000.0 / 15.0 / 2.0) pin1 = ~pin1;    // 66.667 ns period
endmodule

// Reset capacitor (10 uF, + leg on RES_N, - leg on GND) with the 10k pull-up:
// holds RES_N LOW after power-up until it charges. A real 10k x 10uF
// network takes ~100 ms; the simulation uses T_POR (default 2 us) to save time.
module reset_capacitor #(
    parameter real T_POR = 2000.0
) (
    inout wire pin_plus,
    input wire pin_minus
);
    reg charged = 1'b0;
    initial #(T_POR) charged = 1'b1;
    assign (strong0, highz1) pin_plus = charged ? 1'bz : pin_minus;
endmodule

// Push button between two nets. The testbench sets `pressed`.
module push_button (
    inout wire pin1,
    inout wire pin2
);
    reg pressed = 1'b0;
    tranif1 (pin1, pin2, pressed);
endmodule

`default_nettype wire
