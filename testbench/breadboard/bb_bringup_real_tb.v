`timescale 1ns/1ps

// Phase 11: the REAL bring-up images (the .bin files in release v1.0, full delays)
// on the pin-level breadboard. bb_bringup_tb.v (Phase 10) runs the short-delay SIM
// builds; this one runs the burn images.
//
//   default                     build/bringup_blink.hex    PA0 blinks; half-period measured
//   -DRAMTEST                   build/bringup_ramtest.hex  all 8192 RAM addresses written with
//                                                          both patterns, then fast blink
//   -DRAMTEST -DFAULT_A11       real ramtest, RAM pin A11 stuck LOW: LED must stay ON
//   -DRAMTEST -DFAULT_A11 -DSIM_IMAGE
//                               same fault on the SIM build (first 256 bytes only):
//                               expected NOT to be caught, which shows why the real
//                               image is needed to check address lines A8-A12
module bb_bringup_real_tb;
`ifdef RAMTEST
  `ifdef SIM_IMAGE
    parameter ROM_HEX = "build/bringup_ramtest_sim.hex";
  `else
    parameter ROM_HEX = "build/bringup_ramtest.hex";
  `endif
`else
    parameter ROM_HEX = "build/bringup_blink.hex";
`endif

    breadboard_8088 #(.ROM_HEX(ROM_HEX), .LCD_CHECK_TIMING(0)) dut ();

    wire CLK = dut.CLK;
    wire [7:0] PA = {dut.PA7, dut.PA6, dut.PA5, dut.PA4, dut.PA3, dut.PA2, dut.PA1, dut.PA0};

`ifdef FAULT_A11
    initial force dut.U8.u.A[11] = 1'b0;     // RAM chip address pin A11 (pin 23) stuck LOW
`endif

    // ---- PA0 changes, with time stamps ----
    integer toggles = 0;
    realtime t_toggle [0:7];
    reg pa0_prev = 1'bx;
    always @(dut.PA0) begin
        if ((pa0_prev === 1'b0 || pa0_prev === 1'b1) && (dut.PA0 === 1'b0 || dut.PA0 === 1'b1) &&
            dut.PA0 !== pa0_prev) begin
            if (toggles < 8) t_toggle[toggles] = $realtime;
            toggles = toggles + 1;
        end
        pa0_prev = dut.PA0;
    end

    // ---- RAM activity, seen at the UM6264 pins ----
    integer ram_writes = 0, ram_reads = 0;
    reg [1:0] wr_count [0:8191];               // writes per address (saturates at 3)
    integer i;
    initial for (i = 0; i < 8192; i = i + 1) wr_count[i] = 0;
    wire ram_sel = (dut.U8.u.CE1_N === 1'b0) && (dut.U8.u.CE2 === 1'b1) && (dut.RESET === 1'b0);
    always @(posedge dut.U8.u.WE_N) if (ram_sel) begin
        ram_writes = ram_writes + 1;
        if (wr_count[dut.U8.u.A] != 3) wr_count[dut.U8.u.A] = wr_count[dut.U8.u.A] + 1;
    end
    always @(posedge dut.U8.u.OE_N) if (ram_sel && dut.U8.u.WE_N === 1'b1) ram_reads = ram_reads + 1;

    // ---- run ----
    integer cycles = 0, fails = 0, want_toggles, max_cycles, covered;
    reg stop = 1'b0;
    real hp1, hp2, loops_per_half, clk_per_loop;

    initial begin
`ifdef RAMTEST
        want_toggles = 3;
  `ifdef FAULT_A11
    `ifdef SIM_IMAGE
        $display("Starting REAL-vs-SIM check: SIM ramtest build with RAM A11 stuck LOW");
    `else
        $display("Starting real bring-up RAM test with a fault (RAM A11 stuck LOW)");
    `endif
        max_cycles = 6000000;
  `else
        $display("Starting real bring-up RAM test (build/bringup_ramtest.hex)");
        max_cycles = 20000000;
  `endif
        loops_per_half = 32768.0;
`else
        $display("Starting real bring-up blink test (build/bringup_blink.hex)");
        want_toggles = 3;
        max_cycles = 30000000;
        loops_per_half = 2.0 * 65535.0;
`endif
        wait (dut.RESET === 1'b0);
        while (toggles < want_toggles && cycles < max_cycles && !stop) begin
            @(negedge CLK); cycles = cycles + 1;
`ifdef FAULT_A11
            if (!dut.U2.u_sys.u_cpu.not_halted && cycles > 1000) begin
                // halted on the fail path; let a few more clocks pass, then stop
                repeat (200) begin @(negedge CLK); cycles = cycles + 1; end
                stop = 1'b1;
            end
`endif
        end

        covered = 0;
        for (i = 0; i < 8192; i = i + 1) if (wr_count[i] >= 2) covered = covered + 1;

        $display("--------------------------------");
        $display("PA0 toggles = %0d, clocks = %0d (%.3f s simulated), PA = %02h, LCD E = %b",
                 toggles, cycles, $realtime * 1.0e-9, PA, dut.LCD_E);
        $display("RAM at the UM6264 pins: %0d writes, %0d reads, %0d of 8192 addresses written >= 2 times",
                 ram_writes, ram_reads, covered);
`ifndef SIM_IMAGE
        if (toggles >= 3) begin
            hp1 = (t_toggle[1] - t_toggle[0]) * 1.0e-9;
            hp2 = (t_toggle[2] - t_toggle[1]) * 1.0e-9;
            clk_per_loop = (hp2 / 200.0e-9) / loops_per_half;
            $display("LED half-periods: %.4f s, %.4f s (%.1f model clocks per LOOP pass)", hp1, hp2, clk_per_loop);
            $display("On a real 8088 (LOOP = 17 clocks at 5 MHz) the half-period would be %.3f s",
                     loops_per_half * 17.0 * 200.0e-9);
        end
`endif

`ifdef RAMTEST
  `ifdef FAULT_A11
    `ifdef SIM_IMAGE
        // expected: the 256-byte SIM test never drives A11 high, so it reports OK
        if (toggles >= 3 && dut.U2.u_sys.u_cpu.not_halted)
            $display("ok    as expected, the SIM build misses the A11 fault (LED blinks = false OK)");
        else begin fails = fails + 1; $display("FAIL  expected the SIM build to miss the A11 fault"); end
    `else
        if (toggles > 1 || PA !== 8'hFF) begin
            fails = fails + 1; $display("FAIL  A11 fault not detected: LED should be solid ON");
        end else $display("ok    A11 fault detected: LED solid ON, CPU halted = %b", !dut.U2.u_sys.u_cpu.not_halted);
    `endif
  `else
        if (covered != 8192) begin fails = fails + 1; $display("FAIL  only %0d of 8192 addresses written with both patterns", covered); end
        else $display("ok    every RAM address 0000h-1FFFh written with both patterns");
        if (ram_reads < 2 * 8192) begin fails = fails + 1; $display("FAIL  too few RAM reads (%0d)", ram_reads); end
        else $display("ok    every address read back (%0d reads)", ram_reads);
        if (toggles < 3) begin fails = fails + 1; $display("FAIL  LED did not blink: RAM test failed"); end
        else if (hp2 > 0.5) begin fails = fails + 1; $display("FAIL  blink too slow for the 'fast' OK signal (%.3f s)", hp2); end
        else $display("ok    LED blinks fast: RAM test passed");
  `endif
`else
        if (toggles < 3) begin fails = fails + 1; $display("FAIL  PA0 did not blink"); end
        else begin
            if (hp1 < 0.40) begin fails = fails + 1; $display("FAIL  half-period %.3f s too short to see", hp1); end
            else $display("ok    PA0 blinks slowly enough to see (half-period >= 0.40 s)");
            if (hp2 < hp1 * 0.99 || hp2 > hp1 * 1.01) begin
                fails = fails + 1; $display("FAIL  blink not regular (%.4f s vs %.4f s)", hp1, hp2);
            end else $display("ok    blink is regular (half-periods within 1%%)");
        end
        if (ram_writes + ram_reads != 0) begin fails = fails + 1; $display("FAIL  program touched RAM"); end
        else $display("ok    no RAM cycles (works before the RAM is fitted)");
`endif
        if (dut.LCD_E !== 1'b0) begin fails = fails + 1; $display("FAIL  LCD E not LOW"); end
        else $display("ok    LCD E held LOW");

        $display("--------------------------------");
        if (fails == 0) $display("PASS: real bring-up image behaves as described");
        if (fails != 0) $display("FAIL: real bring-up image, %0d check(s) failed", fails);
        $finish;
    end
endmodule
