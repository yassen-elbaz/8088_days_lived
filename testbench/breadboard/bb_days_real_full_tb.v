`timescale 1ns/1ps

// Phase 11: a full user session on the REAL days-lived image (build/days_lived.hex,
// the image to burn, full delays) on the pin-level breadboard, LCD timing checked
// the whole time. bb_days_tb.v -DREAL_IMAGE only goes as far as the first digit.
//
//   1. DOB 15/07/1998 typed with one '*' correction, '#', today 11/12/2026, '#'
//      -> DAYS LIVED: 10376
//   2. any key restarts; 31/02/2000 '#' -> INVALID DATE shown (time measured),
//      then the DOB prompt again
//
// Key presses are synchronised to the program by counting its reads of port C,
// as in bb_days_tb.v.
module bb_days_real_full_tb;
    parameter ROM_HEX = "build/days_lived.hex";

    breadboard_8088 #(.ROM_HEX(ROM_HEX), .LCD_CHECK_TIMING(1)) dut ();
    wire CLK   = dut.CLK;
    wire RESET = dut.RESET;

    integer portc_reads = 0;
    always @(negedge dut.RD_N)
        if (!RESET && dut.IO_M && dut.PPI_CS_N === 1'b0 && {dut.LA1, dut.LA0} == 2'b10)
            portc_reads = portc_reads + 1;

    // INVALID DATE on line 1: when it appeared and when it went away
    reg seen_invalid = 0;
    realtime t_inv_on = 0, t_inv_off = 0;
    always @(dut.LCD1.u.n_writes) begin
        if (dut.LCD1.u.line(0) == "INVALID DATE    ") begin
            if (!seen_invalid) t_inv_on = $realtime;
            seen_invalid = 1;
        end else if (seen_invalid && t_inv_off == 0)
            t_inv_off = $realtime;
    end

    integer fails = 0, checks = 0, keys = 0;
    realtime t_boot, t_result;

    task automatic wait_reads(input integer n);
        integer start;
        begin
            start = portc_reads;
            while (portc_reads < start + n) @(negedge CLK);
        end
    endtask

    task automatic press(input [7:0] k);
        integer idx;
        begin
            idx = dut.KP1.key_index(k);
            if (idx < 0) $display("TB ERROR: no key '%c'", k);
            wait_reads(40);
            dut.KP1.pressed[idx] = 1'b1;
            wait_reads(40);
            dut.KP1.pressed[idx] = 1'b0;
            keys = keys + 1;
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
                $display("ok    %-38s [%s] [%s]  t = %0.1f ms", what, l1, l2, $realtime / 1.0e6);
        end
    endtask

    task automatic flag(input got, input [8*48-1:0] what);
        begin
            checks = checks + 1;
            if (!got) begin fails = fails + 1; $display("FAIL  %0s", what); end
            else $display("ok    %0s", what);
        end
    endtask

    initial begin
        $display("Starting Phase 11 full session on the REAL days-lived image: %0s", ROM_HEX);
        wait (RESET === 1'b0);

        // ---- 1. DOB with a correction, today, result
        screen("DATE OF BIRTH:  ", "__/__/____      ", "first prompt");
        t_boot = $realtime;
        type_keys("1509");
        screen("DATE OF BIRTH:  ", "15/09/____      ", "four digits");
        press("*");
        screen("DATE OF BIRTH:  ", "15/0_/____      ", "* deletes last digit");
        type_keys("71998");
        screen("DATE OF BIRTH:  ", "15/07/1998      ", "full date of birth");
        press("#");
        screen("TODAY'S DATE:   ", "__/__/____      ", "# moves to today's date");
        type_keys("11122026");
        screen("TODAY'S DATE:   ", "11/12/2026      ", "today typed");
        press("#");
        screen("DAYS LIVED:     ", "10376           ", "15/07/1998 -> 11/12/2026");
        t_result = $realtime;

        // ---- 2. restart, invalid date with the 1 s message
        press("A");
        screen("DATE OF BIRTH:  ", "__/__/____      ", "any key restarts");
        type_keys("31022000");
        press("#");
        screen("DATE OF BIRTH:  ", "__/__/____      ", "31/02/2000 rejected, asks again");
        flag(seen_invalid, "INVALID DATE was shown");
        if (seen_invalid && t_inv_off > t_inv_on)
            $display("      INVALID DATE on screen for %0.1f ms (program: 1000 ms on a real 8088)",
                     (t_inv_off - t_inv_on) / 1.0e6);
        flag(seen_invalid && (t_inv_off - t_inv_on) >= 900.0e6,
             "INVALID DATE stays at least 0.9 s (readable)");

        flag(dut.LCD1.u.n_errors == 0, "no LCD timing violations in the whole session");

        $display("--------------------------------");
        $display("%0d keys pressed, %0d LCD writes, first prompt at %0.1f ms, result at %0.1f ms",
                 keys, dut.LCD1.u.n_writes, t_boot / 1.0e6, t_result / 1.0e6);
        $display("%0d checks, %0d failed, %0.1f ms simulated", checks, fails, $realtime / 1.0e6);
        if (fails == 0) $display("PASS: full session on the real days-lived image");
        if (fails != 0) $display("FAIL: full session on the real days-lived image, %0d check(s) failed", fails);
        $finish;
    end

    initial begin
        #(64'd30_000_000_000);
        $display("FAIL: timeout at %0.1f ms (program stopped scanning the keypad?)", $realtime / 1.0e6);
        $display("      LCD [%s] [%s]", dut.LCD1.u.line(0), dut.LCD1.u.line(1));
        $finish;
    end
endmodule
