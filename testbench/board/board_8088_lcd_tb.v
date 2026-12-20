`timescale 1ns/1ps

// Phase 8: run the REAL calculator ROM image (full delays, the one to burn)
// on the board model with the HD44780 timing checker enabled, then check
// what the LCD shows.
module board_8088_lcd_tb;
    parameter ROM_HEX = "build/calculator.hex";

    reg CLK = 0;
    reg RESET = 1;
    always #100 CLK = ~CLK;              // 5 MHz

    tri [7:0] PA, PB, PC;
    pullup (PC[4]); pullup (PC[5]); pullup (PC[6]); pullup (PC[7]);

    board_8088 #(.ROM_HEX(ROM_HEX), .LCD_CHECK_TIMING(1)) dut (
        .CLK(CLK), .RESET(RESET), .PA(PA), .PB(PB), .PC(PC)
    );

    integer cycles = 0, fails = 0;
    localparam N_WRITES = 28;            // 7 init commands + 10 chars + C0 + 10 chars

    // Progress, so a long run shows it is alive.
    always @(dut.u_lcd.n_writes)
        $display("LCD write %0d at %0.3f ms", dut.u_lcd.n_writes, $realtime / 1.0e6);

    task automatic expect_str(input [8*16-1:0] got, input [8*16-1:0] want, input [8*16-1:0] what);
        begin
            if (got !== want) begin
                fails = fails + 1;
                $display("FAIL  %0s = \"%s\", expected \"%s\"", what, got, want);
            end else
                $display("ok    %0s = \"%s\"", what, got);
        end
    endtask

    task automatic expect_bit(input got, input want, input [8*24-1:0] what);
        begin
            if (got !== want) begin
                fails = fails + 1; $display("FAIL  %0s = %b, expected %b", what, got, want);
            end else $display("ok    %0s = %b", what, got);
        end
    endtask

    initial begin
        $display("Starting Phase 8 LCD test, real image %0s, timing margin x%0.1f", ROM_HEX, dut.u_lcd.MARGIN);
        repeat (5) @(negedge CLK);
        RESET = 0;

        while (dut.u_lcd.n_writes < N_WRITES && cycles < 8000000) begin
            @(negedge CLK); cycles = cycles + 1;
        end
        repeat (60000) @(negedge CLK);   // > one SHORT_DELAY: nothing more may arrive

        $display("--------------------------------");
        $display("Simulated time %0.1f ms, %0d clocks", $realtime / 1.0e6, cycles);
        dut.u_lcd.show;
        $display("Timing margins (measured / datasheet minimum; must stay above x%0.1f):", dut.u_lcd.MARGIN);
        $display("  power-up to first write  %0.1f ms   (x%0.1f of 40 ms)", dut.u_lcd.gap_power / 1.0e6, dut.u_lcd.gap_power / 40.0e6);
        $display("  wait after 1st 30h       %0.2f ms  (x%0.1f of 4.1 ms)", dut.u_lcd.gap_init1 / 1.0e6, dut.u_lcd.gap_init1 / 4.1e6);
        $display("  wait after 2nd 30h       %0.2f ms  (x%0.1f of 0.1 ms)", dut.u_lcd.gap_init2 / 1.0e6, dut.u_lcd.gap_init2 / 0.1e6);
        $display("  after Clear/Home         x%0.1f of 1.52 ms", dut.u_lcd.min_long_ratio);
        $display("  after other writes       x%0.1f of 37 us", dut.u_lcd.min_exec_ratio);
        $display("  E pulse width            x%0.1f of 450 ns", dut.u_lcd.min_pweh);
        $display("  data setup to E fall     x%0.1f of 195 ns", dut.u_lcd.min_dsw);
        $display("  E cycle                  x%0.1f of 1000 ns", dut.u_lcd.min_cyce);
        $display("--------------------------------");

        if (dut.u_lcd.n_writes != N_WRITES) begin
            fails = fails + 1;
            $display("FAIL  LCD writes = %0d, expected %0d", dut.u_lcd.n_writes, N_WRITES);
        end else $display("ok    LCD writes = %0d", N_WRITES);
        if (dut.u_lcd.n_errors != 0) begin
            fails = fails + 1;
            $display("FAIL  %0d LCD timing violation(s)", dut.u_lcd.n_errors);
        end else $display("ok    no LCD timing violations");

        expect_str(dut.u_lcd.line(0), "DAYS LIVED      ", "line 1");
        expect_str(dut.u_lcd.line(1), "ENTER DOB:      ", "line 2");
        expect_bit(dut.u_lcd.disp_on,   1'b1, "display on");
        expect_bit(dut.u_lcd.cursor_on, 1'b0, "cursor on");
        expect_bit(dut.u_lcd.blink_on,  1'b0, "blink on");
        expect_bit(dut.u_lcd.dl8,       1'b1, "8-bit interface");
        expect_bit(dut.u_lcd.two_lines, 1'b1, "2-line mode");

        $display("--------------------------------");
        if (fails == 0) $display("PASS: LCD shows the calculator start screen with real ROM delays");
        else            $display("FAIL: LCD test, %0d check(s) failed", fails);
        $finish;
    end
endmodule
