`timescale 1ns/1ps

module cpu_8088_ready_tb;

    reg CLK = 0;
    reg RESET = 1;
    reg READY = 1;
    reg intr = 0;
    reg nmi = 0;

    tri [7:0] AD;
    wire [7:0] A8_A15;
    wire [3:0] A16_S3_A19_S6;
    wire ALE, DEN_N, DT_R, RD_N, WR_N, IO_M, SSO;
    wire inta;

    reg [7:0] rom [0:15];
    reg [7:0] ram [0:65535];

    reg [19:0] latched_addr = 0;
    reg [7:0] mem_data = 0;
    reg mem_drive = 0;

    integer i;
    integer cycles = 0;
    integer write_count = 0;
    integer tw_cycles = 0;
    integer stall_remaining = 3;
    reg stall_injected = 0;
    reg stall_active = 0;

    always #100 CLK = ~CLK;

    assign AD = mem_drive ? mem_data : 8'bz;

    cpu_8088_system dut (
        .CLK(CLK),
        .RESET(RESET),
        .READY(READY),
        .intr(intr),
        .nmi(nmi),
        .AD(AD),
        .A8_A15(A8_A15),
        .A16_S3_A19_S6(A16_S3_A19_S6),
        .ALE(ALE),
        .DEN_N(DEN_N),
        .DT_R(DT_R),
        .RD_N(RD_N),
        .WR_N(WR_N),
        .IO_M(IO_M),
        .SSO(SSO),
        .inta(inta)
    );

    // Capture the multiplexed address during T1.
    always @(negedge CLK) begin
        #1;
        if (!RESET && ALE)
            latched_addr <= {
                A16_S3_A19_S6,
                A8_A15,
                AD
            };
    end

    // Simulated ROM and RAM drive the bus during read cycles.
    always @(*) begin
        mem_drive = (!RESET && !RD_N && !DT_R);

        if (latched_addr >= 20'hFFFF0 &&
            latched_addr <= 20'hFFFFF)
            mem_data = rom[latched_addr[3:0]];
        else if (latched_addr <= 20'h0FFFF)
            mem_data = ram[latched_addr[15:0]];
        else
            mem_data = 8'h90;
    end

    // Capture writes during T2, using the proven BIU timing.
    always @(posedge CLK) begin
        if (!RESET &&
            dut.u_biu.debug_state == 4'd2 &&
            !WR_N) begin

            if (latched_addr <= 20'h0FFFF) begin
                ram[latched_addr[15:0]] <= AD;
                write_count <= write_count + 1;
            end
            else begin
                $display("ERROR: unexpected write to %05h",
                         latched_addr);
            end
        end
    end

    // Inject exactly three READY wait cycles during the first RAM write.
    always @(negedge CLK) begin
        if (!RESET && !stall_injected &&
            dut.u_biu.debug_state == 4'd3 &&
            latched_addr == 20'h00200 && !WR_N) begin

            READY = 0;
            stall_injected = 1;
            stall_active = 1;
            $display("READY test: beginning wait at address 00200");
        end
        else if (!RESET && stall_active &&
                 dut.u_biu.debug_state == 4'd4) begin

            tw_cycles = tw_cycles + 1;

            if (tw_cycles >= stall_remaining) begin
                READY = 1;
                stall_active = 0;
                $display("READY test: released after %0d TW cycles",
                         tw_cycles);
            end
        end
    end

    initial begin
        for (i = 0; i < 16; i = i + 1)
            rom[i] = 8'h90;

        for (i = 0; i < 65536; i = i + 1)
            ram[i] = 8'h90;

        // MOV BX,0200h
        rom[0] = 8'hBB;
        rom[1] = 8'h00;
        rom[2] = 8'h02;

        // MOV AX,1234h
        rom[3] = 8'hB8;
        rom[4] = 8'h34;
        rom[5] = 8'h12;

        // MOV [BX],AX
        rom[6] = 8'h89;
        rom[7] = 8'h07;

        // MOV AX,0000h
        rom[8]  = 8'hB8;
        rom[9]  = 8'h00;
        rom[10] = 8'h00;

        // MOV AX,[BX]
        rom[11] = 8'h8B;
        rom[12] = 8'h07;

        // HLT
        rom[13] = 8'hF4;

        $display("Starting integrated CPU + adapter + BIU READY wait-state test");

        repeat (5) @(negedge CLK);

        dut.u_cpu.SS = 16'h0000;
        dut.u_cpu.DS = 16'h0000;

        RESET = 0;

        while (dut.u_cpu.not_halted !== 1'b0 &&
               cycles < 10000) begin
            @(negedge CLK);
            cycles = cycles + 1;
        end

        #2;

        $display("--------------------------------");
        $display("Cycles       = %0d", cycles);
        $display("Last address = %05h", latched_addr);
        $display("AX           = %04h", dut.u_cpu.AX);
        $display("BX           = %04h", dut.u_cpu.BX);
        $display("RAM[00200]   = %02h", ram[16'h0200]);
        $display("RAM[00201]   = %02h", ram[16'h0201]);
        $display("Write cycles = %0d", write_count);
        $display("TW cycles    = %0d", tw_cycles);
        $display("HLT reached  = %b", !dut.u_cpu.not_halted);
        $display("--------------------------------");

        if (ram[16'h0200] !== 8'h34 ||
            ram[16'h0201] !== 8'h12)
            $fatal(1, "FAIL: word was not written correctly to RAM");

        if (dut.u_cpu.AX !== 16'h1234)
            $fatal(1, "FAIL: word was not read correctly from RAM");

        if (tw_cycles !== 3)
            $fatal(1, "FAIL: expected exactly three READY wait cycles");

        if (!stall_injected)
            $fatal(1, "FAIL: READY stall was never injected");

        if (write_count !== 2)
            $fatal(1, "FAIL: expected two 8-bit RAM write cycles");

        if (dut.u_cpu.not_halted !== 1'b0)
            $fatal(1, "FAIL: CPU did not reach HLT");

        $display("PASS: integrated CPU READY wait-state test");
        $finish;
    end

    initial begin
        #5000000;
        $fatal(1, "FAIL: integrated memory simulation timeout");
    end

endmodule
