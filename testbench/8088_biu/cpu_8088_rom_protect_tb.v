`timescale 1ns/1ps

module cpu_8088_rom_protect_tb;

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
    integer rom_write_attempt_count = 0;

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

    // Capture writes during T2. ROM writes are detected but not stored.
    always @(posedge CLK) begin
        if (!RESET &&
            dut.u_biu.debug_state == 4'd2 &&
            !WR_N) begin

            $display("WRITE TRACE: address=%05h data=%02h DS=%04h BX=%04h",
                     latched_addr, AD, dut.u_cpu.DS, dut.u_cpu.BX);

            if (latched_addr <= 20'h0FFFF) begin
                ram[latched_addr[15:0]] <= AD;
                write_count <= write_count + 1;
            end
            else if (latched_addr >= 20'hFE000 &&
                     latched_addr <= 20'hFFFFF) begin
                rom_write_attempt_count <= rom_write_attempt_count + 1;
                $display("ROM write attempt blocked at %05h, data=%02h",
                         latched_addr, AD);
            end
            else begin
                $fatal(1, "FAIL: write to unmapped address %05h",
                       latched_addr);
            end
        end
    end


    // Temporary CPU-to-adapter-to-BIU transaction trace.
    always @(negedge CLK) begin
        #2;
        if (!RESET &&
            (dut.cpu_wr || dut.req_valid || !WR_N)) begin
            $display(
                "BUS TRACE: cpu_wr=%b cpu_rd=%b cpu_addr=%05h cpu_data=%04h cpu_ready=%b | req_valid=%b req_write=%b req_addr=%05h req_data=%02h req_ready=%b req_done=%b | BIU_state=%0d WR_N=%b",
                dut.cpu_wr, dut.cpu_rd, dut.cpu_addr, dut.cpu_dout,
                dut.cpu_ready, dut.req_valid, dut.req_write,
                dut.req_addr, dut.req_wdata, dut.req_ready,
                dut.req_done, dut.u_biu.debug_state, WR_N
            );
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

        // MOV AX,FE00h
        rom[21] = 8'hB8;
        rom[22] = 8'h00;
        rom[23] = 8'hFE;

        // MOV DS,AX
        rom[24] = 8'h8E;
        rom[25] = 8'hD8;

        // MOV BX,0000h
        rom[26] = 8'hBB;
        rom[27] = 8'h00;
        rom[28] = 8'h00;

        // MOV AL,CCh
        rom[29] = 8'hB0;
        rom[30] = 8'hCC;

        // MOV [BX],AL -- attempts write to physical FE000h
        rom[31] = 8'h88;
        rom[32] = 8'h07;

        // HLT
        rom[33] = 8'hF4;

        $display("Starting integrated CPU + adapter + BIU ROM protection test");

        repeat (5) @(negedge CLK);

        dut.u_cpu.SS = 16'h0000;
        dut.u_cpu.DS = 16'h0000;

        RESET = 0;

        while (dut.u_cpu.not_halted !== 1'b0 &&
       cycles < 10000) begin
    @(negedge CLK);
    cycles = cycles + 1;
end

// Let the last in-flight store reach the BIU/adapter
repeat (30) @(negedge CLK);

#2;

        $display("--------------------------------");
        $display("Cycles       = %0d", cycles);
        $display("Last address = %05h", latched_addr);
        $display("BX           = %04h", dut.u_cpu.BX);
        $display("DS           = %04h", dut.u_cpu.DS);
        $display("AX           = %04h", dut.u_cpu.AX);
        $display("CL           = %02h", dut.u_cpu.CX[7:0]);
        $display("DL           = %02h", dut.u_cpu.DX[7:0]);
        $display("RAM[00200]   = %02h", ram[16'h0200]);
        $display("RAM[00300]   = %02h", ram[16'h0300]);
        $display("Write cycles = %0d", write_count);
        $display("ROM write attempts = %0d", rom_write_attempt_count);
        $display("ROM[00000] = %02h", rom[0]);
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

        if (rom_write_attempt_count !== 1)
            $fatal(1, "FAIL: expected exactly one ROM write attempt");

        if (rom[0] !== 8'hBB)
            $fatal(1, "FAIL: ROM program byte changed after write attempt");

        if (rom[16'h1FF0] !== 8'hEA ||
            rom[16'h1FF1] !== 8'h00 ||
            rom[16'h1FF2] !== 8'h00 ||
            rom[16'h1FF3] !== 8'h00 ||
            rom[16'h1FF4] !== 8'hFE)
            $fatal(1, "FAIL: reset vector ROM contents changed");

        if (dut.u_cpu.not_halted !== 1'b0)
            $fatal(1, "FAIL: CPU did not reach HLT");

        $display("PASS: integrated CPU ROM write protection test");
        $finish;
    end

    initial begin
        #5000000;
        $fatal(1, "FAIL: integrated two-address memory simulation timeout");
    end
// Temporary instruction decode trace.
always @(negedge CLK) begin
    #2;
    if (!RESET &&
        dut.u_cpu.SC &&
        (dut.u_cpu.IR == 8'h88 ||
         dut.u_cpu.IR == 8'h8E)) begin

        $display(
            "DECODE TRACE: IR=%02h q_bus=%02h g_d=%b modrm_present=%b writes_memory=%b DS=%04h BX=%04h uaddr=%03h uc=%06h",
            dut.u_cpu.IR,
            dut.u_cpu.q_bus,
            dut.u_cpu.g_d,
            dut.u_cpu.modrm_present,
            dut.u_cpu.writes_memory,
            dut.u_cpu.DS,
            dut.u_cpu.BX,
            dut.u_cpu.uaddr,
            dut.u_cpu.uc
        );
    end
end
// Decode trace sampled after rising-edge updates.
always @(posedge CLK) begin
    #1;
    if (!RESET && dut.u_cpu.IR == 8'h88) begin
        $display(
            "DECODE POST: IR=%02h q_bus=%02h SC=%b loader=%0d g_d=%b g_1bl=%b modrm=%b writes_memory=%b DS=%04h BX=%04h",
            dut.u_cpu.IR,
            dut.u_cpu.q_bus,
            dut.u_cpu.SC,
            dut.u_cpu.loader_state,
            dut.u_cpu.g_d,
            dut.u_cpu.g_1bl,
            dut.u_cpu.modrm_present,
            dut.u_cpu.writes_memory,
            dut.u_cpu.DS,
            dut.u_cpu.BX
        );
    end
end
// Trace microcode execution of the final ROM store.
always @(negedge CLK) begin
    #2;
    if (!RESET &&
        dut.u_cpu.IR == 8'h88 &&
        dut.u_cpu.DS == 16'hFE00) begin

        $display(
            "ROM MICROCODE: AR=%03h CR=%01h ROME=%b uc=%06h type=%0d writes_memory=%b stall=%b RNI=%b NXT=%b bus_pending=%b bus_wait=%b bus_wr=%b cpu_wr=%b",
            dut.u_cpu.AR,
            dut.u_cpu.CR,
            dut.u_cpu.ROME,
            dut.u_cpu.uc,
            dut.u_cpu.uc_typ,
            dut.u_cpu.writes_memory,
            dut.u_cpu.stall,
            dut.u_cpu.RNI,
            dut.u_cpu.NXT,
            dut.u_cpu.bus_pending,
            dut.u_cpu.bus_wait,
            dut.u_cpu.bus_wr,
            dut.cpu_wr
        );
    end
end
always @(posedge CLK) begin
    #1;
    if (!RESET && dut.u_cpu.ROME && dut.u_cpu.uc_typ == 3'd6) begin
        $display(
            "T6 POST: uc=%06h uc6=%b ROME=%b stall=%b bus_pending=%b bus_wr=%b bus_addr=%05h",
            dut.u_cpu.uc,
            dut.u_cpu.uc[6],
            dut.u_cpu.ROME,
            dut.u_cpu.stall,
            dut.u_cpu.bus_pending,
            dut.u_cpu.bus_wr,
            dut.u_cpu.bus_addr
        );
    end
end
always @(posedge CLK) begin
    if (!RESET &&
        dut.u_cpu.ROME &&
        dut.u_cpu.uc_typ == 3'd6) begin
        $display(
            "T6 EDGE: ROME=%b stall=%b T6=%b uc=%06h bus_pending(before)=%b bus_wr(before)=%b bus_wait=%b",
            dut.u_cpu.ROME,
            dut.u_cpu.stall,
            dut.u_cpu.T6,
            dut.u_cpu.uc,
            dut.u_cpu.bus_pending,
            dut.u_cpu.bus_wr,
            dut.u_cpu.bus_wait
        );
    end
end
always @(posedge CLK) begin
    #1;
    if (!RESET &&
        dut.u_cpu.ROME &&
        dut.u_cpu.uc_typ == 3'd6) begin
        $display(
            "T6 AFTER EDGE: pending=%b bus_wr=%b bus_state=%0d bus_wait=%b ROME=%b stall=%b",
            dut.u_cpu.bus_pending,
            dut.u_cpu.bus_wr,
            dut.u_cpu.bus_state,
            dut.u_cpu.bus_wait,
            dut.u_cpu.ROME,
            dut.u_cpu.stall
        );
    end
end
endmodule
