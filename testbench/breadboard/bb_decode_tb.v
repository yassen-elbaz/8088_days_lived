`timescale 1ns/1ps

// Phase 9b: address-map test on the pin-level breadboard (rtl/breadboard).
// Same program and checks as testbench/board/board_8088_decode_tb.v, but the
// clock comes from the 15 MHz crystal through the 8284A, reset from the RC
// network, and port C's column input is pulled LOW by holding key "3"
// (row 0, column 2 -> PC6).
module bb_decode_tb;

    breadboard_8088 #(.ROM_HEX("build/board_decode_test.hex"), .LCD_CHECK_TIMING(0)) dut ();

    wire CLK = dut.CLK;
    wire [19:0] cpu_addr = {dut.U2.A16_A19, dut.U2.A8_A15, dut.U2.AD};
    wire [7:0]  LA = {dut.LA7, dut.LA6, dut.LA5, dut.LA4, dut.LA3, dut.LA2, dut.LA1, dut.LA0};
    wire [7:0]  PA = {dut.PA7, dut.PA6, dut.PA5, dut.PA4, dut.PA3, dut.PA2, dut.PA1, dut.PA0};
    wire [3:0]  PC_LO = {dut.PC3, dut.PC2, dut.PC1, dut.PC0};

    // ---------------- bus-cycle checker ----------------
    reg  [19:0] cyc_addr;
    reg         cyc_io;
    always @(negedge dut.ALE) begin
        cyc_addr = cpu_addr;
        cyc_io   = dut.IO_M;
    end

    integer n_ram = 0, n_rom = 0, n_ppi = 0, n_mem_none = 0, n_io_none = 0, n_err = 0;

    task automatic check_cycle(input is_write);
        reg exp_ram, exp_rom, exp_ppi;
        begin
            #80;
            exp_ram = !cyc_io && (cyc_addr[19:17] == 3'b000);
            exp_rom = !cyc_io && (cyc_addr[19:17] == 3'b111);
            exp_ppi =  cyc_io && (cyc_addr[4:2]   == 3'b000);
            if (exp_ram) n_ram = n_ram + 1;
            else if (exp_rom) n_rom = n_rom + 1;
            else if (exp_ppi) n_ppi = n_ppi + 1;
            else if (cyc_io) n_io_none = n_io_none + 1;
            else n_mem_none = n_mem_none + 1;
            if ((dut.RAM_CS_N !== !exp_ram) || (dut.ROM_CE_N !== !exp_rom) ||
                (dut.PPI_CS_N !== !exp_ppi) || (LA !== cyc_addr[7:0]) ||
                ({dut.LA19, dut.LA18, dut.LA17} !== cyc_addr[19:17])) begin
                n_err = n_err + 1;
                $display("DECODE ERROR t=%0t %s %s addr=%05h RAM_CS_N=%b ROM_CE_N=%b PPI_CS_N=%b LA=%02h",
                         $time, cyc_io ? "IO " : "MEM", is_write ? "WR" : "RD", cyc_addr,
                         dut.RAM_CS_N, dut.ROM_CE_N, dut.PPI_CS_N, LA);
            end
        end
    endtask

    always @(negedge dut.RD_N) if (!dut.RESET) check_cycle(1'b0);
    always @(negedge dut.WR_N) if (!dut.RESET) check_cycle(1'b1);

    // ---------------- checks ----------------
    integer cycles = 0, fails = 0;

    task automatic expect_ram(input [12:0] a, input [7:0] v, input [8*40-1:0] what);
        begin
            if (dut.U8.u.mem[a] !== v) begin
                fails = fails + 1;
                $display("FAIL  RAM[%04h] = %02h, expected %02h  (%0s)", a, dut.U8.u.mem[a], v, what);
            end else $display("ok    RAM[%04h] = %02h  (%0s)", a, v, what);
        end
    endtask
    task automatic expect_val(input [7:0] got, input [7:0] v, input [8*40-1:0] what);
        begin
            if (got !== v) begin fails = fails + 1; $display("FAIL  %0s = %02h, expected %02h", what, got, v); end
            else $display("ok    %0s = %02h", what, v);
        end
    endtask
    task automatic expect_int(input integer got, input integer v, input [8*40-1:0] what);
        begin
            if (got != v) begin fails = fails + 1; $display("FAIL  %0s = %0d, expected %0d", what, got, v); end
            else $display("ok    %0s = %0d", what, v);
        end
    endtask

    initial begin
        $display("Starting Phase 9b breadboard decode test (pin-level netlist)");
        dut.KP1.pressed[dut.KP1.key_index("3")] = 1'b1;     // holds PC6 LOW when row 0 is LOW

        wait (dut.RESET === 1'b0);
        while (dut.U2.u_sys.u_cpu.not_halted !== 1'b0 && cycles < 50000) begin
            @(negedge CLK); cycles = cycles + 1;
        end
        repeat (30) @(negedge CLK);

        $display("--------------------------------");
        $display("Cycles = %0d, HLT reached = %b, CLK period = 200 ns from 15 MHz / 3",
                 cycles, !dut.U2.u_sys.u_cpu.not_halted);
        $display("Bus cycles: RAM %0d, ROM %0d, 8255A %0d, unmapped memory %0d, unselected I/O %0d",
                 n_ram, n_rom, n_ppi, n_mem_none, n_io_none);
        $display("--------------------------------");
        if (dut.U2.u_sys.u_cpu.not_halted !== 1'b0) begin fails = fails + 1; $display("FAIL  CPU did not reach HLT"); end

        expect_int(n_err, 0, "chip-select / latch mismatches");
        expect_ram(13'h0400, 8'h11, "RAM write/read 00100h");
        expect_ram(13'h0401, 8'h22, "write via mirror 10100h");
        expect_ram(13'h0402, 8'h22, "read via mirror 02100h");
        expect_ram(13'h0403, 8'h33, "read 1FFFFh = RAM 1FFFh");
        expect_ram(13'h0404, 8'hC5, "ROM byte at FE0B3h");
        expect_ram(13'h0405, 8'hC5, "ROM mirror at E00B3h");
        expect_ram(13'h0406, 8'hC5, "ROM unchanged after write");
        expect_ram(13'h0407, 8'h22, "write to 20100h missed RAM");
        expect_ram(13'h0408, 8'hBE, "IN port C (key 3 held)");
        expect_ram(13'h0409, 8'h55, "IN port A reads latch");
        expect_ram(13'h040F, 8'hD0, "done marker");
        expect_val(dut.U9.u.mem[13'h00B3], 8'hC5, "ROM[00B3h] after run");
        expect_val(PA, 8'hAA, "PA pins (last write via port 20h)");
        expect_val({6'b0, dut.LCD_E, dut.LCD_RS}, 8'h03, "PB2 (E), PB0 (RS) = PB 05h");
        expect_val({4'h0, PC_LO}, 8'h0E, "PC0-PC3 pins");
        expect_int(dut.U10.u.writes_ctrl, 1, "8255A control writes");
        expect_int(dut.U10.u.writes_a, 2, "8255A port A writes (00h, 20h)");
        expect_int(n_mem_none, 1, "unmapped memory cycles (20100h)");
        expect_int(n_io_none, 1, "unselected I/O cycles (port 04h)");

        $display("--------------------------------");
        if (fails == 0) $display("PASS: breadboard decode test (pin-level netlist, 8284A clock)");
        if (fails != 0) $display("FAIL: breadboard decode test, %0d check(s) failed", fails);
        $finish;
    end

    initial begin
        #20000000;
        $display("FAIL: breadboard decode test timeout");
        $finish;
    end
endmodule
