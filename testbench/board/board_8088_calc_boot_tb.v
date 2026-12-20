`timescale 1ns/1ps

// Phase 7: boot the calculator ROM on the board model.
//
// ROM_HEX = build/calculator_sim.hex (short delays): runs to the end and checks
//   every byte the program sends to the LCD, captured on the falling edge of
//   E (PB2) with RS = PB0 and data = PA, exactly as an HD44780 would see it.
// ROM_HEX = build/calculator.hex with REAL=1 (the image you burn): checks the
//   reset jump, the 8255A setup and that the CPU enters the power-up delay.
module board_8088_calc_boot_tb;
`ifdef REAL_IMAGE
    parameter ROM_HEX = "build/calculator.hex";
    parameter REAL    = 1;
`else
    parameter ROM_HEX = "build/calculator_sim.hex";
    parameter REAL    = 0;
`endif

    reg CLK = 0;
    reg RESET = 1;
    always #100 CLK = ~CLK;

    tri [7:0] PA, PB, PC;
    pullup (PC[4]); pullup (PC[5]); pullup (PC[6]); pullup (PC[7]);   // keypad columns, no key

    board_8088 #(.ROM_HEX(ROM_HEX)) dut (
        .CLK(CLK), .RESET(RESET), .PA(PA), .PB(PB), .PC(PC)
    );

    wire E  = PB[2];
    wire RS = PB[0];

    // ---------------- LCD capture ----------------
    localparam N_EXP = 28;
    reg [8:0] expected [0:N_EXP-1];   // {RS, byte}
    reg [8:0] got      [0:63];
    integer   n_got = 0;
    integer   n_bad_hold = 0;

    initial begin : fill
        integer k;
        reg [8*10-1:0] s1, s2;
        expected[0] = {1'b0, 8'h30}; expected[1] = {1'b0, 8'h30}; expected[2] = {1'b0, 8'h30};
        expected[3] = {1'b0, 8'h38}; expected[4] = {1'b0, 8'h0C}; expected[5] = {1'b0, 8'h01};
        expected[6] = {1'b0, 8'h06};
        s1 = "DAYS LIVED";
        for (k = 0; k < 10; k = k + 1) expected[7 + k]  = {1'b1, s1[8*(9-k) +: 8]};
        expected[17] = {1'b0, 8'hC0};
        s2 = "ENTER DOB:";
        for (k = 0; k < 10; k = k + 1) expected[18 + k] = {1'b1, s2[8*(9-k) +: 8]};
    end

    // Only a real HIGH -> LOW edge of E counts (not floating -> LOW when the
    // 8255A port B first becomes an output).
    reg E_prev = 1'bz;
    always @(E) begin
        if (!RESET && E_prev === 1'b1 && E === 1'b0 && n_got < 64) capture_lcd;
        E_prev = E;
    end

    task capture_lcd; begin
        got[n_got] = {RS, PA};
        if (RS) $display("LCD DATA %02h '%c'  t=%0t", PA, PA, $time);
        else    $display("LCD CMD  %02h        t=%0t", PA, $time);
        n_got = n_got + 1;
    end endtask

    // PA and RS must not change while E is HIGH.
    always @(PA or RS) if (!RESET && E === 1'b1) begin
        n_bad_hold = n_bad_hold + 1;
        $display("HOLD ERROR: PA/RS changed while E HIGH at t=%0t", $time);
    end

    // ---------------- run ----------------
    integer cycles = 0, fails = 0, i;
    reg [15:0] cx_seen;

    initial begin
        $display("Starting Phase 7 calculator boot test: %0s", ROM_HEX);
        repeat (5) @(negedge CLK);
        RESET = 0;

        if (REAL) begin
            // Run long enough to set up the 8255A and start the 65535-pass delay loop.
            repeat (3000) @(negedge CLK);
            cx_seen = dut.u_cpu.u_cpu.CX;
            $display("--------------------------------");
            $display("CS:IP region reached, CX = %04h (power-up delay counting down from FFFF)", cx_seen);
            if (dut.u_ppi.writes_ctrl !== 1 || dut.u_ppi.ctrl !== 8'h88) begin
                fails = fails + 1; $display("FAIL  8255A control word not 88h");
            end else $display("ok    8255A control word = 88h");
            if (PB !== 8'h00) begin
                fails = fails + 1; $display("FAIL  PB = %02h, expected 00 (E and RS LOW)", PB);
            end else $display("ok    PB = 00 (LCD E and RS LOW)");
            if (!(cx_seen < 16'hFFFF && cx_seen > 16'hF000)) begin
                fails = fails + 1; $display("FAIL  CPU is not in the power-up delay loop");
            end else $display("ok    CPU is in the power-up delay loop");
            if (n_got !== 0) begin
                fails = fails + 1; $display("FAIL  LCD written before the power-up delay ended");
            end else $display("ok    no LCD writes during power-up delay");
        end else begin
            while (n_got < N_EXP && cycles < 200000) begin
                @(negedge CLK); cycles = cycles + 1;
            end
            repeat (3000) @(negedge CLK);       // nothing more should be sent
            $display("--------------------------------");
            $display("Cycles to last LCD byte = %0d", cycles);
            if (n_got != N_EXP) begin
                fails = fails + 1;
                $display("FAIL  LCD received %0d bytes, expected %0d", n_got, N_EXP);
            end
            for (i = 0; i < N_EXP && i < n_got; i = i + 1)
                if (got[i] !== expected[i]) begin
                    fails = fails + 1;
                    $display("FAIL  LCD byte %0d = %s %02h, expected %s %02h", i,
                             got[i][8] ? "DATA" : "CMD", got[i][7:0],
                             expected[i][8] ? "DATA" : "CMD", expected[i][7:0]);
                end
            if (n_got == N_EXP && fails == 0)
                $display("ok    all %0d LCD bytes match (init 30 30 30 38 0C 01 06, \"DAYS LIVED\", C0, \"ENTER DOB:\")", N_EXP);
            if (n_bad_hold != 0) begin
                fails = fails + 1; $display("FAIL  %0d hold errors", n_bad_hold);
            end else $display("ok    PA/RS stable while E HIGH");
            if (dut.u_ppi.writes_ctrl !== 1 || dut.u_ppi.ctrl !== 8'h88) begin
                fails = fails + 1; $display("FAIL  8255A control word");
            end else $display("ok    8255A control word = 88h");
        end

        $display("--------------------------------");
        if (fails == 0 && REAL)  $display("PASS: calculator ROM boot on board (real image)");
        if (fails == 0 && !REAL) $display("PASS: calculator ROM boot on board (simulation image)");
        if (fails != 0)          $display("FAIL: calculator ROM boot, %0d check(s) failed", fails);
        $finish;
    end
endmodule
