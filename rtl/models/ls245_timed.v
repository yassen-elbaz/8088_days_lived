`timescale 1ns/1ps

// Digital timing abstraction based on TI SN74LS245 Rev. B.
// DIR=1: A -> B. DIR=0: B -> A.
// OE_N is active low.
// This is not an analog or electrical model.
module ls245_timed #(
    parameter time T_DATA_NS    = 12,
    parameter time T_ENABLE_NS  = 40,
    parameter time T_DISABLE_NS = 28
) (
    inout wire [7:0] A,
    inout wire [7:0] B,
    input wire DIR,
    input wire OE_N
);

    reg ab_enabled;
    reg ba_enabled;
    reg [7:0] a_to_b_data;
    reg [7:0] b_to_a_data;

    integer ab_generation;
    integer ba_generation;

    wire ab_request = (OE_N === 1'b0) && (DIR === 1'b1);
    wire ba_request = (OE_N === 1'b0) && (DIR === 1'b0);

    initial begin
        ab_enabled = 1'b0;
        ba_enabled = 1'b0;
        a_to_b_data = 8'hxx;
        b_to_a_data = 8'hxx;
        ab_generation = 0;
        ba_generation = 0;
    end

    always @(A)
        a_to_b_data <= #(T_DATA_NS) A;

    always @(B)
        b_to_a_data <= #(T_DATA_NS) B;

    task automatic schedule_ab(
        input integer generation,
        input reg enable_value,
        input time delay_value
    );
        begin
            #(delay_value);
            if (generation == ab_generation)
                ab_enabled = enable_value;
        end
    endtask

    task automatic schedule_ba(
        input integer generation,
        input reg enable_value,
        input time delay_value
    );
        begin
            #(delay_value);
            if (generation == ba_generation)
                ba_enabled = enable_value;
        end
    endtask

    always @(ab_request) begin
        ab_generation = ab_generation + 1;
        fork
            schedule_ab(
                ab_generation,
                ab_request,
                ab_request ? T_ENABLE_NS : T_DISABLE_NS
            );
        join_none
    end

    always @(ba_request) begin
        ba_generation = ba_generation + 1;
        fork
            schedule_ba(
                ba_generation,
                ba_request,
                ba_request ? T_ENABLE_NS : T_DISABLE_NS
            );
        join_none
    end

    assign B = ab_enabled ? a_to_b_data : 8'bz;
    assign A = ba_enabled ? b_to_a_data : 8'bz;

endmodule
