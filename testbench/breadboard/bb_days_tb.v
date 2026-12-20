`timescale 1ns/1ps

// Phase 9b: the days-lived application on the pin-level breadboard (rtl/breadboard):
// crystal -> 8284A clock, RC power-on reset, keypad as a switch matrix with
// row diodes and column pull-ups. Same scenarios as testbench/board/board_8088_days_tb.v.
//
// Default: build/days_lived_sim.hex (short delays) - full user scenarios.
// -DREAL_IMAGE: build/days_lived.hex (the image to burn) with LCD timing checks:
//   boot to the first prompt and type one digit.
//
// Key presses are synchronised to the program by counting its reads of
// port C: while the program waits for a key it scans the keypad continuously.
module bb_days_tb;
`ifdef REAL_IMAGE
    parameter ROM_HEX = "build/days_lived.hex";
    parameter REAL    = 1;
`else
    parameter ROM_HEX = "build/days_lived_sim.hex";
    parameter REAL    = 0;
`endif

    breadboard_8088 #(.ROM_HEX(ROM_HEX), .LCD_CHECK_TIMING(REAL)) dut ();
    wire CLK   = dut.CLK;
    wire RESET = dut.RESET;

    // ---------------- program activity ----------------
    integer portc_reads = 0;
    always @(negedge dut.RD_N)
        if (!RESET && dut.IO_M && dut.PPI_CS_N === 1'b0 && {dut.LA1, dut.LA0} == 2'b10)
            portc_reads = portc_reads + 1;

    // Remember whether a message was ever shown on line 1.
    reg seen_invalid = 0, seen_before = 0;
    always @(dut.LCD1.u.n_writes) begin
        if (dut.LCD1.u.line(0) == "INVALID DATE    ") seen_invalid = 1;
        if (dut.LCD1.u.line(0) == "BEFORE BIRTH!   ") seen_before  = 1;
    end

    integer fails = 0, checks = 0;

    // Wait until the program has made N more reads of port C.
    task automatic wait_reads(input integer n);
        integer start;
        begin
            start = portc_reads;
            while (portc_reads < start + n) @(negedge CLK);
        end
    endtask

    // Press and release one key, each time letting the program reach its scan loop.
    task automatic press(input [7:0] k);
        integer idx;
        begin
            idx = dut.KP1.key_index(k);
            if (idx < 0) $display("TB ERROR: no key '%c'", k);
            wait_reads(40);                       // program is polling for a press
            dut.KP1.pressed[idx] = 1'b1;
            wait_reads(40);                       // accepted, handled, now waiting for release
            dut.KP1.pressed[idx] = 1'b0;
        end
    endtask

    task automatic type_keys(input [8*16-1:0] s);
        integer k;
        begin
            for (k = 15; k >= 0; k = k - 1)
                if (s[8*k +: 8] != 8'h00) press(s[8*k +: 8]);
        end
    endtask

    task automatic screen(input [8*16-1:0] l1, input [8*16-1:0] l2, input [8*40-1:0] what);
        begin
            wait_reads(40);
            checks = checks + 1;
            if (dut.LCD1.u.line(0) !== l1 || dut.LCD1.u.line(1) !== l2) begin
                fails = fails + 1;
                $display("FAIL  %0s", what);
                $display("      got      [%s] [%s]", dut.LCD1.u.line(0), dut.LCD1.u.line(1));
                $display("      expected [%s] [%s]", l1, l2);
            end else
                $display("ok    %-38s [%s] [%s]", what, l1, l2);
        end
    endtask

    task automatic flag(input got, input [8*40-1:0] what);
        begin
            checks = checks + 1;
            if (!got) begin fails = fails + 1; $display("FAIL  %0s", what); end
            else $display("ok    %0s", what);
        end
    endtask

    initial begin
        $display("Starting Phase 9b breadboard days-lived test: %0s", ROM_HEX);
        wait (RESET === 1'b0);

        if (REAL) begin
            screen("DATE OF BIRTH:  ", "__/__/____      ", "real image: first prompt");
            press("1");
            screen("DATE OF BIRTH:  ", "1_/__/____      ", "real image: one digit typed");
            flag(dut.LCD1.u.n_errors == 0, "no LCD timing violations");
        end else begin
            // 1. Normal use, with a delete.
            screen("DATE OF BIRTH:  ", "__/__/____      ", "first prompt");
            type_keys("1509");
            screen("DATE OF BIRTH:  ", "15/09/____      ", "four digits");
            press("*");
            screen("DATE OF BIRTH:  ", "15/0_/____      ", "* deletes last digit");
            type_keys("71998");
            screen("DATE OF BIRTH:  ", "15/07/1998      ", "full date");
            press("9");
            screen("DATE OF BIRTH:  ", "15/07/1998      ", "ninth digit ignored");
            press("#");
            screen("TODAY'S DATE:   ", "__/__/____      ", "# moves to today's date");
            type_keys("11122026");
            press("#");
            screen("DAYS LIVED:     ", "10376           ", "15/07/1998 -> 11/12/2026");
            press("A");
            screen("DATE OF BIRTH:  ", "__/__/____      ", "any key restarts");

            // 2. Invalid dates.
            type_keys("31022000");
            press("#");
            screen("DATE OF BIRTH:  ", "__/__/____      ", "31/02/2000 rejected, asks again");
            flag(seen_invalid, "INVALID DATE was shown");
            seen_invalid = 0;
            type_keys("01010000");
            press("#");
            screen("DATE OF BIRTH:  ", "__/__/____      ", "year 0000 rejected");
            flag(seen_invalid, "INVALID DATE was shown");
            seen_invalid = 0;
            type_keys("01132000");
            press("#");
            screen("DATE OF BIRTH:  ", "__/__/____      ", "month 13 rejected");
            flag(seen_invalid, "INVALID DATE was shown");

            // 3. Short entry, D clears, ignored letter keys.
            type_keys("123");
            press("#");
            screen("DATE OF BIRTH:  ", "12/3_/____      ", "# with 3 digits ignored");
            press("B");
            screen("DATE OF BIRTH:  ", "12/3_/____      ", "B ignored");
            press("D");
            screen("DATE OF BIRTH:  ", "__/__/____      ", "D clears the field");

            // 4. Leap day.
            type_keys("29022000");
            press("#");
            screen("TODAY'S DATE:   ", "__/__/____      ", "29/02/2000 accepted (leap)");
            type_keys("29022023");
            press("#");
            screen("TODAY'S DATE:   ", "__/__/____      ", "29/02/2023 rejected (not leap)");
            type_keys("28022024");
            press("#");
            screen("DAYS LIVED:     ", "8765            ", "29/02/2000 -> 28/02/2024");
            press("1");

            // 5. Today before birth, then same day.
            type_keys("11122026");
            press("#");
            type_keys("10122026");
            press("#");
            screen("TODAY'S DATE:   ", "__/__/____      ", "today before birth: asks again");
            flag(seen_before, "BEFORE BIRTH! was shown");
            type_keys("11122026");
            press("#");
            screen("DAYS LIVED:     ", "0               ", "same day = 0");
            press("0");

            // 6. Widest range.
            type_keys("01010001");
            press("#");
            type_keys("31129999");
            press("#");
            screen("DAYS LIVED:     ", "3652058         ", "01/01/0001 -> 31/12/9999");
        end

        $display("--------------------------------");
        $display("%0d checks, %0d failed, %0.1f ms simulated", checks, fails, $realtime / 1.0e6);
        if (fails == 0 && REAL)  $display("PASS: breadboard days-lived application (real image)");
        if (fails == 0 && !REAL) $display("PASS: breadboard days-lived application (simulation image)");
        if (fails != 0)          $display("FAIL: breadboard days-lived application, %0d check(s) failed", fails);
        $finish;
    end

    initial begin
        #(REAL ? 64'd6_000_000_000 : 64'd4_000_000_000);
        $display("FAIL: timeout (program stopped scanning the keypad?) at %0.1f ms", $realtime / 1.0e6);
        $display("      LCD [%s] [%s]", dut.LCD1.u.line(0), dut.LCD1.u.line(1));
        $finish;
    end
endmodule
