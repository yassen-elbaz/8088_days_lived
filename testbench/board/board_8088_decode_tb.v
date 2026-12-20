`timescale 1ns/1ps

// Phase 6: board-level decode test.
// Runs build/board_decode_test.hex on board_8088 (the wiring in hardware/wiring.md)
// and checks, on every bus cycle, that exactly the chip the address map
// names is selected, plus the program's own results in RAM and on the ports.
module board_8088_decode_tb;

    reg CLK = 0;
    reg RESET = 1;
    always #100 CLK = ~CLK;          // 5 MHz, as from the 8284A with a 15 MHz crystal

    tri [7:0] PA, PB, PC;

    // Keypad columns PC4-PC7 have 10k pull-ups; the testbench holds PC6 LOW
    // as if a key in row 0 / column 2 were pressed.
    pullup (PC[4]);
    pullup (PC[5]);
    pullup (PC[7]);
    assign PC[6] = 1'b0;

    board_8088 #(.ROM_HEX("build/board_decode_test.hex")) dut (
        .CLK(CLK), .RESET(RESET), .PA(PA), .PB(PB), .PC(PC)
    );

    // ---------------- Bus-cycle checker ----------------
    // Address straight from the CPU pins at the end of ALE (independent of the latches).
    reg  [19:0] cyc_addr;
    reg         cyc_io;
    always @(negedge dut.ALE) begin
        cyc_addr = {dut.A16_A19, dut.A8_A15, dut.AD};
        cyc_io   = dut.IO_M;
    end

    integer n_ram = 0, n_rom = 0, n_ppi = 0, n_mem_none = 0, n_io_none = 0;
    integer n_err = 0;

    task automatic check_cycle(input is_write);
        reg exp_ram, exp_rom, exp_ppi;
        begin
            #80;                     // allow latch + decoder delay after the strobe starts
            exp_ram = !cyc_io && (cyc_addr[19:17] == 3'b000);
            exp_rom = !cyc_io && (cyc_addr[19:17] == 3'b111);
            exp_ppi =  cyc_io && (cyc_addr[4:2]   == 3'b000);

            if (exp_ram) n_ram = n_ram + 1;
            else if (exp_rom) n_rom = n_rom + 1;
            else if (exp_ppi) n_ppi = n_ppi + 1;
            else if (cyc_io) n_io_none = n_io_none + 1;
            else n_mem_none = n_mem_none + 1;

            if ((dut.RAM_CS_N !== !exp_ram) ||
                (dut.ROM_CE_N !== !exp_rom) ||
                (dut.PPI_CS_N !== !exp_ppi) ||
                (dut.LA !== cyc_addr[7:0]) ||
                (dut.LQ2[3:0] !== cyc_addr[19:16])) begin
                n_err = n_err + 1;
                $display("DECODE ERROR t=%0t %s %s addr=%05h  RAM_CS_N=%b ROM_CE_N=%b PPI_CS_N=%b  LA=%02h LQ2=%h",
                         $time, cyc_io ? "IO " : "MEM", is_write ? "WR" : "RD", cyc_addr,
                         dut.RAM_CS_N, dut.ROM_CE_N, dut.PPI_CS_N, dut.LA, dut.LQ2[3:0]);
            end

            if (is_write && (!exp_ram) && !(exp_ppi))
                $display("NOTE t=%0t write to %s %05h selects %s", $time,
                         cyc_io ? "port" : "address", cyc_addr,
                         exp_rom ? "ROM (WE_N tied HIGH, ignored)" : "no chip");
        end
    endtask

    always @(negedge dut.RD_N) if (!RESET) check_cycle(1'b0);
    always @(negedge dut.WR_N) if (!RESET) check_cycle(1'b1);

    // ---------------- Port A history ----------------
    integer n_pa_changes = 0;
    always @(PA) if (!RESET && PA !== 8'hzz) begin
        n_pa_changes = n_pa_changes + 1;
        $display("PORT A = %02h at t=%0t", PA, $time);
    end

    // ---------------- Result checks ----------------
    integer cycles = 0;
    integer fails = 0;

    task automatic expect_ram(input [12:0] a, input [7:0] v, input [8*40-1:0] what);
        begin
            if (dut.u_ram.mem[a] !== v) begin
                fails = fails + 1;
                $display("FAIL  RAM[%04h] = %02h, expected %02h  (%0s)", a, dut.u_ram.mem[a], v, what);
            end else
                $display("ok    RAM[%04h] = %02h  (%0s)", a, v, what);
        end
    endtask

    task automatic expect_val(input [7:0] got, input [7:0] v, input [8*40-1:0] what);
        begin
            if (got !== v) begin
                fails = fails + 1;
                $display("FAIL  %0s = %02h, expected %02h", what, got, v);
            end else
                $display("ok    %0s = %02h", what, v);
        end
    endtask

    task automatic expect_int(input integer got, input integer v, input [8*40-1:0] what);
        begin
            if (got != v) begin
                fails = fails + 1;
                $display("FAIL  %0s = %0d, expected %0d", what, got, v);
            end else
                $display("ok    %0s = %0d", what, v);
        end
    endtask

    initial begin
        $display("Starting Phase 6 board decode test (hardware/wiring.md)");
        repeat (5) @(negedge CLK);
        RESET = 0;

        while (dut.u_cpu.u_cpu.not_halted !== 1'b0 && cycles < 50000) begin
            @(negedge CLK);
            cycles = cycles + 1;
        end
        repeat (30) @(negedge CLK);   // let the last store finish

        $display("--------------------------------");
        $display("Cycles = %0d, HLT reached = %b", cycles, !dut.u_cpu.u_cpu.not_halted);
        $display("Bus cycles: RAM %0d, ROM %0d, 8255A %0d, unmapped memory %0d, unselected I/O %0d",
                 n_ram, n_rom, n_ppi, n_mem_none, n_io_none);
        $display("--------------------------------");

        if (dut.u_cpu.u_cpu.not_halted !== 1'b0) begin
            fails = fails + 1;
            $display("FAIL  CPU did not reach HLT");
        end

        expect_int(n_err, 0, "chip-select / latch mismatches");
        expect_ram(13'h0400, 8'h11, "RAM write/read 00100h");
        expect_ram(13'h0401, 8'h22, "write via mirror 10100h");
        expect_ram(13'h0402, 8'h22, "read via mirror 02100h");
        expect_ram(13'h0403, 8'h33, "read 1FFFFh = RAM 1FFFh");
        expect_ram(13'h0404, 8'hC5, "ROM byte at FE0B3h");
        expect_ram(13'h0405, 8'hC5, "ROM mirror at E00B3h");
        expect_ram(13'h0406, 8'hC5, "ROM unchanged after write");
        expect_ram(13'h0407, 8'h22, "write to 20100h missed RAM");
        expect_ram(13'h0408, 8'hBE, "IN port C (PC6 held LOW)");
        expect_ram(13'h0409, 8'h55, "IN port A reads latch");
        expect_ram(13'h040F, 8'hD0, "done marker");
        expect_val(dut.u_rom.mem[13'h00B3], 8'hC5, "ROM[00B3h] after run");
        expect_val(PA, 8'hAA, "PA pins (last write via port 20h)");
        expect_val(PB, 8'h05, "PB pins");
        expect_val({4'h0, PC[3:0]}, 8'h0E, "PC0-PC3 pins");
        expect_int(dut.u_ppi.writes_ctrl, 1, "8255A control writes");
        expect_int(dut.u_ppi.writes_a, 2, "8255A port A writes (00h, 20h)");
        expect_int(n_mem_none, 1, "unmapped memory cycles (20100h)");
        expect_int(n_io_none, 1, "unselected I/O cycles (port 04h)");

        $display("--------------------------------");
        if (fails == 0)
            $display("PASS: board decode test (memory map, mirrors, ROM protect, 8255A I/O)");
        else
            $display("FAIL: board decode test, %0d check(s) failed", fails);
        $finish;
    end

    initial begin
        #20000000;
        $display("FAIL: board decode test timeout");
        $finish;
    end
endmodule
