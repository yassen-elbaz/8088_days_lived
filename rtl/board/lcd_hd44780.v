`timescale 1ns/1ps

// HD44780 16x2 character LCD, 8-bit interface, write-only (RW tied to GND).
// Functional model plus timing checker. Board connections (hardware/wiring.md):
//   D0-D7 <- 8255A PA0-PA7, RS <- PB0, E <- PB2, RW -> GND.
//
// Timing limits are the stricter of the HD44780U datasheet's 5 V and 3 V
// columns, then multiplied by MARGIN. MARGIN covers the CPU model being
// slower than a real 8088: z8086 takes about 36 clocks per LOOP pass, a real
// 8088 at least 17, so real delays may be ~2.1x shorter than simulated ones.
//
// The RW pin is grounded, so the program cannot read the busy flag: every
// command must be followed by a software delay at least as long as its
// execution time. The model flags any write that arrives while still busy.
module lcd_hd44780 #(
    parameter      CHECK_TIMING = 1,         // 0: functional only (short-delay simulation images)
    parameter real MARGIN      = 2.2,
    // Bus timing (ns)
    parameter real T_CYCE      = 1000.0,     // E cycle time
    parameter real T_PWEH      = 450.0,      // E HIGH pulse width
    parameter real T_AS        = 60.0,       // RS setup before E rises
    parameter real T_DSW       = 195.0,      // data setup before E falls
    parameter real T_H         = 10.0,       // data/RS hold after E falls
    // Execution times at fosc = 270 kHz (ns)
    parameter real T_EXEC      = 37000.0,    // most instructions and data writes
    parameter real T_EXEC_LONG = 1520000.0,  // Clear Display, Return Home
    // Power-up and initialization by instruction (ns)
    parameter real T_POWER     = 40000000.0, // first write after power-up (40 ms at 3 V, 15 ms at 5 V)
    parameter real T_INIT1     = 4100000.0,  // after the first 30h
    parameter real T_INIT2     = 100000.0    // after the second 30h
) (
    input wire       RS,
    input wire       E,
    input wire [7:0] D
);
    // ---------------- state ----------------
    reg [7:0] ddram [0:127];
    reg [6:0] ac = 7'd0;           // address counter
    reg       inc = 1'b1;          // entry mode: increment
    reg       shift = 1'b0;
    reg       disp_on = 1'b0, cursor_on = 1'b0, blink_on = 1'b0;
    reg       dl8 = 1'b1, two_lines = 1'b0, font5x10 = 1'b0;

    integer n_cmd = 0, n_data = 0, n_errors = 0, n_writes = 0;

    // ---------------- timing bookkeeping ----------------
    realtime t_e_rise = -1.0e12, t_e_fall = -1.0e12, t_d_change = 0.0, t_rs_change = 0.0;
    realtime busy_until = 0.0;
    realtime t_first_write = -1.0;
    realtime t_prev_write = -1.0;
    reg [8:0] prev_write = 9'h1FF;   // {RS, D} of the previous write
    integer   init_30_count = 0;

    // Smallest margins seen (measured / required), for the report.
    real min_pweh = 1.0e9, min_cyce = 1.0e9, min_dsw = 1.0e9, min_as = 1.0e9;
    real min_exec_ratio = 1.0e9, min_long_ratio = 1.0e9;
    realtime gap_power = 0, gap_init1 = 0, gap_init2 = 0;

    integer i;
    initial for (i = 0; i < 128; i = i + 1) ddram[i] = 8'h20;

    task automatic violation(input [8*64-1:0] what, input realtime got, input realtime need);
        if (CHECK_TIMING) begin
            n_errors = n_errors + 1;
            $display("LCD TIMING ERROR t=%0t: %0s: %0.0f ns, need >= %0.0f ns", $realtime, what, got, need);
        end
    endtask

    always @(D)  t_d_change  = $realtime;
    always @(RS) t_rs_change = $realtime;

    // Hold after E falls.
    always @(D or RS) begin
        if (E === 1'b0 && ($realtime - t_e_fall) < T_H && t_e_fall > 0)
            violation("data/RS hold after E falls", $realtime - t_e_fall, T_H);
    end

    always @(posedge E) begin
        if (E === 1'b1 && $realtime > 0) begin
            if (($realtime - t_e_rise) < T_CYCE * MARGIN)
                violation("E cycle time", $realtime - t_e_rise, T_CYCE * MARGIN);
            if (($realtime - t_rs_change) < T_AS * MARGIN)
                violation("RS setup before E rises", $realtime - t_rs_change, T_AS * MARGIN);
            if (t_e_rise > 0 && ($realtime - t_e_rise) / T_CYCE < min_cyce) min_cyce = ($realtime - t_e_rise) / T_CYCE;
            if (($realtime - t_rs_change) / T_AS < min_as) min_as = ($realtime - t_rs_change) / T_AS;
            t_e_rise = $realtime;
        end
    end

    always @(negedge E) begin
        if (E === 1'b0 && t_e_rise > 0) begin
            t_e_fall = $realtime;
            if ((t_e_fall - t_e_rise) < T_PWEH * MARGIN)
                violation("E pulse width", t_e_fall - t_e_rise, T_PWEH * MARGIN);
            if ((t_e_fall - t_d_change) < T_DSW * MARGIN)
                violation("data setup before E falls", t_e_fall - t_d_change, T_DSW * MARGIN);
            if ((t_e_fall - t_e_rise) / T_PWEH < min_pweh) min_pweh = (t_e_fall - t_e_rise) / T_PWEH;
            if ((t_e_fall - t_d_change) / T_DSW < min_dsw) min_dsw = (t_e_fall - t_d_change) / T_DSW;
            do_write(RS, D);
        end
    end

    // ---------------- write handling ----------------
    task automatic do_write(input rs, input [7:0] d);
        realtime now, need;
        begin
            now = $realtime;
            n_writes = n_writes + 1;

            // Power-up and busy checks.
            if (t_first_write < 0) begin
                t_first_write = now;
                gap_power = now;
                if (now < T_POWER * MARGIN)
                    violation("first write after power-up", now, T_POWER * MARGIN);
            end else if (now < busy_until) begin
                violation("write while LCD still busy (no busy-flag read possible)",
                          now - t_prev_write, busy_until - t_prev_write);
            end

            // Initialization by instruction: 30h, >4.1 ms, 30h, >100 us, 30h.
            if (!rs && d[7:4] == 4'h3 && init_30_count < 3 && n_writes == init_30_count + 1) begin
                if (init_30_count == 1) begin
                    gap_init1 = now - t_prev_write;
                    if (gap_init1 < T_INIT1 * MARGIN) violation("init wait after first 30h", gap_init1, T_INIT1 * MARGIN);
                end
                if (init_30_count == 2) begin
                    gap_init2 = now - t_prev_write;
                    if (gap_init2 < T_INIT2 * MARGIN) violation("init wait after second 30h", gap_init2, T_INIT2 * MARGIN);
                end
                init_30_count = init_30_count + 1;
            end

            // Margin report for execution times (previous write -> this write).
            if (t_prev_write >= 0) begin
                if (prev_write[8] == 1'b0 && (prev_write[7:0] == 8'h01 || prev_write[7:1] == 7'h01)) begin
                    if ((now - t_prev_write) / T_EXEC_LONG < min_long_ratio) min_long_ratio = (now - t_prev_write) / T_EXEC_LONG;
                end else begin
                    if ((now - t_prev_write) / T_EXEC < min_exec_ratio) min_exec_ratio = (now - t_prev_write) / T_EXEC;
                end
            end

            // Execute.
            need = T_EXEC;
            if (rs) begin
                ddram[ac] = d;
                n_data = n_data + 1;
                step_ac;
            end else begin
                n_cmd = n_cmd + 1;
                casez (d)
                    8'b1???_????: ac = d[6:0];                                       // set DDRAM address
                    8'b01??_????: ;                                                  // set CGRAM address (not modelled)
                    8'b001?_????: begin dl8 = d[4]; two_lines = d[3]; font5x10 = d[2]; end
                    8'b0001_????: ;                                                  // cursor/display shift (not modelled)
                    8'b0000_1???: begin disp_on = d[2]; cursor_on = d[1]; blink_on = d[0]; end
                    8'b0000_01??: begin inc = d[1]; shift = d[0]; end
                    8'b0000_001?: begin ac = 0; need = T_EXEC_LONG; end              // return home
                    8'b0000_0001: begin                                              // clear display
                        for (i = 0; i < 128; i = i + 1) ddram[i] = 8'h20;
                        ac = 0; inc = 1'b1; need = T_EXEC_LONG;
                    end
                    default: ;
                endcase
            end

            busy_until   = now + need * MARGIN;
            t_prev_write = now;
            prev_write   = {rs, d};
        end
    endtask

    task automatic step_ac;
        begin
            if (inc) ac = ac + 1; else ac = ac - 1;
            if (two_lines) begin
                if (ac == 7'h28) ac = 7'h40;
                else if (ac == 7'h68) ac = 7'h00;
            end
        end
    endtask

    // ---------------- what the display shows ----------------
    function [8*16-1:0] line;
        input integer row;
        integer k;
        begin
            for (k = 0; k < 16; k = k + 1)
                line[8*(15-k) +: 8] = ddram[(row ? 7'h40 : 7'h00) + k];
        end
    endfunction

    task show;
        begin
            $display("+----------------+");
            $display("|%s|", disp_on ? line(0) : "                ");
            $display("|%s|", disp_on ? line(1) : "                ");
            $display("+----------------+");
            $display("display %s, cursor %s, blink %s, %0s, %0s",
                     disp_on ? "on" : "off", cursor_on ? "on" : "off", blink_on ? "on" : "off",
                     dl8 ? "8-bit" : "4-bit", two_lines ? "2 lines" : "1 line");
        end
    endtask
endmodule
