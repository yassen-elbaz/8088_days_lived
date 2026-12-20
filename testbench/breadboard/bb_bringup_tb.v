`timescale 1ns/1ps

// Phase 10: bring-up ROMs on the pin-level breadboard.
//   default        build/bringup_blink_sim.hex    PA0 must blink, no RAM cycles at all
//   -DRAMTEST      build/bringup_ramtest_sim.hex  PA0 must blink fast (RAM OK)
//   -DRAMTEST -DRAM_FAULT                         RAM address pin A5 stuck LOW:
//                                                 PA0 must stay ON (test catches it)
module bb_bringup_tb;
`ifdef RAMTEST
    parameter ROM_HEX = "build/bringup_ramtest_sim.hex";
`else
    parameter ROM_HEX = "build/bringup_blink_sim.hex";
`endif

    breadboard_8088 #(.ROM_HEX(ROM_HEX), .LCD_CHECK_TIMING(0)) dut ();

    wire CLK = dut.CLK;
    wire [7:0] PA = {dut.PA7, dut.PA6, dut.PA5, dut.PA4, dut.PA3, dut.PA2, dut.PA1, dut.PA0};

`ifdef RAM_FAULT
    initial force dut.U8.u.A[5] = 1'b0;      // RAM chip address pin A5 (pin 5) stuck LOW
`endif

    integer toggles = 0, ram_cycles = 0, cycles = 0, fails = 0;
    reg pa0_prev = 1'bx;
    always @(dut.PA0) begin
        // count only real 0 <-> 1 changes (not z -> 0 when the 8255A mode set drives port A)
        if ((pa0_prev === 1'b0 || pa0_prev === 1'b1) && (dut.PA0 === 1'b0 || dut.PA0 === 1'b1) &&
            dut.PA0 !== pa0_prev) toggles = toggles + 1;
        pa0_prev = dut.PA0;
    end
    always @(negedge dut.RD_N or negedge dut.WR_N) begin
        #80 if (dut.RAM_CS_N === 1'b0) ram_cycles = ram_cycles + 1;
    end

    initial begin
`ifdef RAMTEST
  `ifdef RAM_FAULT
        $display("Starting bring-up RAM test with a fault (RAM A5 stuck LOW)");
  `else
        $display("Starting bring-up RAM test");
  `endif
`else
        $display("Starting bring-up blink test");
`endif
        wait (dut.RESET === 1'b0);
        while (toggles < 6 && cycles < 400000) begin
            @(negedge CLK); cycles = cycles + 1;
        end
        $display("--------------------------------");
        $display("PA0 toggles = %0d in %0d clocks, RAM bus cycles = %0d, PA = %02h, LCD E = %b",
                 toggles, cycles, ram_cycles, PA, dut.LCD_E);

`ifdef RAMTEST
  `ifdef RAM_FAULT
        // solid ON = one off -> on change at most, then no blinking, PA = FF at the end
        if (toggles > 1 || PA !== 8'hFF) begin
            fails = fails + 1; $display("FAIL  fault not detected: LED should be solid ON (PA = FF, no blinking)");
        end else $display("ok    fault detected: LED solid ON, CPU halted = %b", !dut.U2.u_sys.u_cpu.not_halted);
  `else
        if (toggles < 6) begin fails = fails + 1; $display("FAIL  LED did not blink: RAM test failed"); end
        else $display("ok    LED blinks: RAM test passed");
        if (ram_cycles < 1000) begin fails = fails + 1; $display("FAIL  too few RAM cycles (%0d)", ram_cycles); end
        else $display("ok    RAM exercised (%0d bus cycles)", ram_cycles);
  `endif
`else
        if (toggles < 6) begin fails = fails + 1; $display("FAIL  PA0 did not blink"); end
        else $display("ok    PA0 blinks");
        if (ram_cycles != 0) begin fails = fails + 1; $display("FAIL  program touched RAM (%0d cycles)", ram_cycles); end
        else $display("ok    no RAM cycles (works before the RAM is fitted)");
`endif
        if (dut.LCD_E !== 1'b0) begin fails = fails + 1; $display("FAIL  LCD E not LOW"); end
        else $display("ok    LCD E held LOW");

        $display("--------------------------------");
        if (fails == 0) $display("PASS: bring-up ROM behaves as described");
        if (fails != 0) $display("FAIL: bring-up ROM, %0d check(s) failed", fails);
        $finish;
    end
endmodule
