`timescale 1ns/1ps
`default_nettype none

// 4x4 matrix keypad (passive switches), wired as hardware/wiring.md:
//   rows    R0-R3 -> 8255A PC0-PC3 (outputs, through Schottky diodes, cathode to the 8255A)
//   columns C0-C3 -> 8255A PC4-PC7 (inputs, 10k pull-ups on the board)
//
// Assumed key layout (check your keypad with a multimeter):
//          C0  C1  C2  C3
//   R0      1   2   3   A
//   R1      4   5   6   B
//   R2      7   8   9   C
//   R3      *   0   #   D
//
// A pressed key connects its row and column. With the row diodes, a LOW
// row pulls the column LOW; a HIGH row does not drive the column.
// The testbench presses keys by setting `pressed`.
module keypad_4x4 (
    input  wire [3:0] ROW,     // from PC0-PC3
    output wire [3:0] COL      // to PC4-PC7 (open: pulled up on the board)
);
    reg [15:0] pressed = 16'h0000;    // bit (row*4 + col)

    genvar c;
    generate
        for (c = 0; c < 4; c = c + 1) begin : g_col
            wire pull_low = (pressed[0*4 + c] && ROW[0] === 1'b0) ||
                            (pressed[1*4 + c] && ROW[1] === 1'b0) ||
                            (pressed[2*4 + c] && ROW[2] === 1'b0) ||
                            (pressed[3*4 + c] && ROW[3] === 1'b0);
            assign COL[c] = pull_low ? 1'b0 : 1'bz;
        end
    endgenerate

    // Key character -> matrix bit, for testbench use.
    function integer key_index(input [7:0] k);
        case (k)
            "1": key_index = 0;  "2": key_index = 1;  "3": key_index = 2;  "A": key_index = 3;
            "4": key_index = 4;  "5": key_index = 5;  "6": key_index = 6;  "B": key_index = 7;
            "7": key_index = 8;  "8": key_index = 9;  "9": key_index = 10; "C": key_index = 11;
            "*": key_index = 12; "0": key_index = 13; "#": key_index = 14; "D": key_index = 15;
            default: key_index = -1;
        endcase
    endfunction
endmodule

`default_nettype wire
