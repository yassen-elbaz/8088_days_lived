`timescale 1ns/1ps

module cpu_8088_address_tb;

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

    reg [7:0] rom [0:8191];
    reg [7:0] ram [0:65535];

    reg [19:0] latched_addr = 0;
    reg [7:0] mem_data = 0;
    reg mem_drive = 0;

    integer i;
    integer cycles = 0;
    integer write_count = 0;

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

        if (latched_addr >= 20'hFE000 &&
            latched_addr <= 20'hFFFFF)
            mem_data = rom[latched_addr[12:0]];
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

    initial begin
        for (i = 0; i < 8192; i = i + 1)
            rom[i] = 8'h90;

        for (i = 0; i < 65536; i = i + 1)
            ram[i] = 8'h90;

        // Reset vector at physical FFFF0h:
        // JMP FAR to FE00:0000 (physical FE000h)
        rom[16'h1FF0] = 8'hEA;
        rom[16'h1FF1] = 8'h00;
        rom[16'h1FF2] = 8'h00;
        rom[16'h1FF3] = 8'h00;
        rom[16'h1FF4] = 8'hFE;

        // Program begins at physical FE000h

        // MOV BX,0200h
        rom[0] = 8'hBB;
        rom[1] = 8'h00;
        rom[2] = 8'h02;

        // MOV AL,5Ah
        rom[3] = 8'hB0;
        rom[4] = 8'h5A;

        // MOV [BX],AL
        rom[5] = 8'h88;
        rom[6] = 8'h07;

        // MOV BX,0300h
        rom[7] = 8'hBB;
        rom[8] = 8'h00;
        rom[9] = 8'h03;

        // MOV AL,A5h
        rom[10] = 8'hB0;
        rom[11] = 8'hA5;

        // MOV [BX],AL
        rom[12] = 8'h88;
        rom[13] = 8'h07;

        // MOV CL,[BX]
        rom[14] = 8'h8A;
        rom[15] = 8'h0F;

        // MOV BX,0200h
        rom[16] = 8'hBB;
        rom[17] = 8'h00;
        rom[18] = 8'h02;

        // MOV DL,[BX]
        rom[19] = 8'h8A;
        rom[20] = 8'h17;

        // HLT
        rom[21] = 8'hF4;

        $display("Starting integrated CPU + adapter + BIU two-address RAM test");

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
        $display("BX           = %04h", dut.u_cpu.BX);
        $display("CL           = %02h", dut.u_cpu.CX[7:0]);
        $display("DL           = %02h", dut.u_cpu.DX[7:0]);
        $display("RAM[00200]   = %02h", ram[16'h0200]);
        $display("RAM[00300]   = %02h", ram[16'h0300]);
        $display("Write cycles = %0d", write_count);
        $display("HLT reached  = %b", !dut.u_cpu.not_halted);
        $display("--------------------------------");

        if (ram[16'h0200] !== 8'h5A ||
            ram[16'h0300] !== 8'hA5)
            $fatal(1, "FAIL: RAM values at the two addresses are incorrect");

        if (dut.u_cpu.CX[7:0] !== 8'hA5 ||
            dut.u_cpu.DX[7:0] !== 8'h5A)
            $fatal(1, "FAIL: readback from the two RAM addresses is incorrect");

        if (write_count !== 2)
            $fatal(1, "FAIL: expected exactly two byte write cycles");

        if (dut.u_cpu.not_halted !== 1'b0)
            $fatal(1, "FAIL: CPU did not reach HLT");

        $display("PASS: integrated CPU two-address RAM test");
        $finish;
    end

    initial begin
        #5000000;
        $fatal(1, "FAIL: integrated two-address memory simulation timeout");
    end

endmodule
