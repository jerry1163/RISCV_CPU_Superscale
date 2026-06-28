`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// One combinational execution lane for the OoO/superscalar CPU.
//////////////////////////////////////////////////////////////////////////////////

module riscv_ooo_exec_lane(
    input         issue,
    input  [31:0] pc,
    input  [31:0] inst,
    input  [31:0] imm,
    input  [4:0]  alu_op,
    input  [2:0]  funct3,
    input  [31:0] src1,
    input  [31:0] src2,
    input         is_load,
    input         is_store,
    input         is_branch,
    input         is_jal,
    input         is_jalr,
    input         is_lui,
    input         is_auipc,
    input         predicted,
    input  [31:0] pred_next_pc,
    output        load,
    output        store,
    output        control,
    output [31:0] mem_addr,
    output        branch_taken,
    output [31:0] ctrl_next_pc,
    output        redirect,
    output [31:0] alu_result,
    output [31:0] result
    );

    localparam [6:0] OPC_OP = 7'b0110011;

    wire [31:0] alu_a = is_lui ? 32'b0 : ((is_auipc || is_jal) ? pc : src1);
    wire [31:0] alu_b = ((inst[6:0] == OPC_OP) || is_branch) ? src2 : imm;
    wire branch_taken_raw;

    riscv_ooo_alu u_alu(
        .alu_op(alu_op),
        .src_a(alu_a),
        .src_b(alu_b),
        .result(alu_result)
    );

    riscv_ooo_branch u_branch(
        .funct3(funct3),
        .src_a(src1),
        .src_b(src2),
        .taken(branch_taken_raw)
    );

    assign load         = issue && is_load;
    assign store        = issue && is_store;
    assign control      = issue && (is_branch || is_jal || is_jalr);
    assign mem_addr     = src1 + imm;
    assign branch_taken = is_branch && branch_taken_raw;
    assign ctrl_next_pc = is_jal  ? (pc + imm) :
                          is_jalr ? ((src1 + imm) & 32'hfffffffe) :
                          (branch_taken ? (pc + imm) : (pc + 32'd4));
    assign redirect     = control && (!predicted || (ctrl_next_pc != pred_next_pc));
    assign result       = (is_jal || is_jalr) ? (pc + 32'd4) : alu_result;
endmodule

