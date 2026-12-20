`timescale 1ns/1ps

// Phase 11: bus-cycle shape on the pin-level breadboard (programs/tests/bus_cycle_test.S).
//   - every read strobe is ONE pulse per bus cycle, at least 325 ns long
//     (8088 datasheet TRLRH min = 2*TCLCL - 75 = 325 ns at 5 MHz)
//   - every write strobe is one pulse per bus cycle
//   - CMP / TEST with a memory operand: no RAM write (phase PA = 01)
//   - ADD / SUB with a memory destination: 3 RAM byte writes (phase PA = 02)
//   - all flag results right (program ends with PA = 03)
module bb_bus_cycle_tb;
    breadboard_8088 #(.ROM_HEX("build/bus_cycle_test.hex"), .LCD_CHECK_TIMING(0)) dut ();

    wire CLK = dut.CLK;
    wire [7:0] PA = {dut.PA7, dut.PA6, dut.PA5, dut.PA4, dut.PA3, dut.PA2, dut.PA1, dut.PA0};

    // ---- strobe shape, per bus cycle (a bus cycle starts with ALE) ----
    integer bus_cycles = 0, rd_pulses = 0, wr_pulses = 0, rd_this = 0, wr_this = 0;
    integer split_rd = 0, split_wr = 0, short_rd = 0;
    realtime rd_fall, rd_min = 1.0e9;
    always @(posedge dut.ALE) if (dut.RESET === 1'b0) begin
        bus_cycles = bus_cycles + 1;
        rd_this = 0; wr_this = 0;
    end
    always @(negedge dut.RD_N) if (dut.RESET === 1'b0) begin
        rd_fall = $realtime;
        rd_this = rd_this + 1; rd_pulses = rd_pulses + 1;
        if (rd_this > 1) split_rd = split_rd + 1;
    end
    always @(posedge dut.RD_N) if (dut.RESET === 1'b0 && rd_this > 0) begin
        if ($realtime - rd_fall < rd_min) rd_min = $realtime - rd_fall;
        if ($realtime - rd_fall < 325.0) short_rd = short_rd + 1;
    end
    always @(negedge dut.WR_N) if (dut.RESET === 1'b0) begin
        wr_this = wr_this + 1; wr_pulses = wr_pulses + 1;
        if (wr_this > 1) split_wr = split_wr + 1;
    end

    // ---- RAM writes at the UM6264 pins, per phase (PA value) ----
    integer ram_wr [0:3];
    integer i;
    initial for (i = 0; i < 4; i = i + 1) ram_wr[i] = 0;
    wire ram_sel = (dut.U8.u.CE1_N === 1'b0) && (dut.U8.u.CE2 === 1'b1) && (dut.RESET === 1'b0);
    always @(posedge dut.U8.u.WE_N) if (ram_sel) begin
        if (PA <= 8'h03) ram_wr[PA] = ram_wr[PA] + 1;
        $display("%t  RAM write A=%04h D=%02h  (phase %02h)", $realtime, dut.U8.u.A, dut.U8.u.D, PA);
    end

    integer cycles = 0, fails = 0;
    initial begin
        $display("Starting bus-cycle test (CMP write-back, RD/WR strobe shape)");
        wait (dut.RESET === 1'b0);
        while (dut.U2.u_sys.u_cpu.not_halted && cycles < 200000) begin
            @(negedge CLK); cycles = cycles + 1;
        end
        repeat (50) @(negedge CLK);

        $display("--------------------------------");
        $display("%0d clocks, %0d bus cycles, %0d RD pulses, %0d WR pulses, PA = %02h",
                 cycles, bus_cycles, rd_pulses, wr_pulses, PA);
        $display("RAM writes: setup %0d, CMP/TEST phase %0d, ADD/SUB phase %0d",
                 ram_wr[0], ram_wr[1], ram_wr[2]);
        $display("Shortest RD pulse: %.1f ns (8088 minimum 325 ns)", rd_min);

        if (PA !== 8'h03) begin fails = fails + 1; $display("FAIL  program ended with PA = %02h (03 = all flag results right)", PA); end
        else $display("ok    all CMP / TEST / ADD / SUB results right");
        if (ram_wr[0] != 3) begin fails = fails + 1; $display("FAIL  setup wrote %0d bytes (expected 3)", ram_wr[0]); end
        else $display("ok    setup wrote 3 bytes");
        if (ram_wr[1] != 0) begin fails = fails + 1; $display("FAIL  CMP / TEST wrote RAM %0d time(s)", ram_wr[1]); end
        else $display("ok    CMP / TEST with memory operands wrote nothing");
        if (ram_wr[2] != 3) begin fails = fails + 1; $display("FAIL  ADD / SUB wrote %0d bytes (expected 3)", ram_wr[2]); end
        else $display("ok    ADD / SUB wrote their 3 result bytes");
        if (split_rd != 0) begin fails = fails + 1; $display("FAIL  %0d bus cycle(s) with a split RD pulse", split_rd); end
        else $display("ok    one RD pulse per read cycle");
        if (split_wr != 0) begin fails = fails + 1; $display("FAIL  %0d bus cycle(s) with a split WR pulse", split_wr); end
        else $display("ok    one WR pulse per write cycle");
        if (short_rd != 0) begin fails = fails + 1; $display("FAIL  %0d RD pulse(s) shorter than 325 ns", short_rd); end
        else $display("ok    every RD pulse >= 325 ns");
        if (rd_pulses + wr_pulses > bus_cycles) begin
            fails = fails + 1; $display("FAIL  more strobes (%0d) than bus cycles (%0d)", rd_pulses + wr_pulses, bus_cycles);
        end else $display("ok    strobes <= bus cycles");

        $display("--------------------------------");
        if (fails == 0) $display("PASS: bus cycles match a real 8088 (no CMP write-back, single RD/WR pulses)");
        if (fails != 0) $display("FAIL: bus-cycle test, %0d check(s) failed", fails);
        $finish;
    end
endmodule
