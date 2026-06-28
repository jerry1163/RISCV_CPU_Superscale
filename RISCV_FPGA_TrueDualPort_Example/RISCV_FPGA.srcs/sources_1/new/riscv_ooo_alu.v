`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Small combinational ALU used by the OoO/superscalar CPU.
//////////////////////////////////////////////////////////////////////////////////

module riscv_ooo_alu(
    input      [4:0]  alu_op,
    input      [31:0] src_a,
    input      [31:0] src_b,
    output reg [31:0] result
    );

    localparam [4:0] ALU_ADD    = 5'd0;
    localparam [4:0] ALU_SUB    = 5'd1;
    localparam [4:0] ALU_SLL    = 5'd2;
    localparam [4:0] ALU_SLT    = 5'd3;
    localparam [4:0] ALU_SLTU   = 5'd4;
    localparam [4:0] ALU_XOR    = 5'd5;
    localparam [4:0] ALU_SRL    = 5'd6;
    localparam [4:0] ALU_SRA    = 5'd7;
    localparam [4:0] ALU_OR     = 5'd8;
    localparam [4:0] ALU_AND    = 5'd9;
    localparam [4:0] ALU_PASS_B = 5'd10;

    always @(*) begin
        case (alu_op)
            ALU_ADD:    result = src_a + src_b;
            ALU_SUB:    result = src_a - src_b;
            ALU_SLL:    result = src_a << src_b[4:0];
            ALU_SLT:    result = ($signed(src_a) < $signed(src_b)) ? 32'd1 : 32'd0;
            ALU_SLTU:   result = (src_a < src_b) ? 32'd1 : 32'd0;
            ALU_XOR:    result = src_a ^ src_b;
            ALU_SRL:    result = src_a >> src_b[4:0];
            ALU_SRA:    result = $signed(src_a) >>> src_b[4:0];
            ALU_OR:     result = src_a | src_b;
            ALU_AND:    result = src_a & src_b;
            ALU_PASS_B: result = src_b;
            default:    result = 32'b0;
        endcase
    end
endmodule

