`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Frontend-only predecode for fetch steering.
// This keeps the expensive PC target calculation off the dispatch-to-BRAM path.
//////////////////////////////////////////////////////////////////////////////////

module riscv_ooo_frontend_decode(
    input      [31:0] pc,
    input      [31:0] inst,
    output            legal,
    output            is_control,
    output            is_branch,
    output            is_jal,
    output            is_jalr,
    output            branch_predict_taken,
    output     [31:0] jal_target,
    output     [31:0] branch_pred_next_pc
    );

    localparam [6:0] OPC_LUI    = 7'b0110111;
    localparam [6:0] OPC_AUIPC  = 7'b0010111;
    localparam [6:0] OPC_JAL    = 7'b1101111;
    localparam [6:0] OPC_JALR   = 7'b1100111;
    localparam [6:0] OPC_BRANCH = 7'b1100011;
    localparam [6:0] OPC_LOAD   = 7'b0000011;
    localparam [6:0] OPC_STORE  = 7'b0100011;
    localparam [6:0] OPC_OP_IMM = 7'b0010011;
    localparam [6:0] OPC_OP     = 7'b0110011;

    wire [6:0] opcode = inst[6:0];
    wire [2:0] funct3 = inst[14:12];
    wire [31:0] seq_pc = pc + 32'd4;
    wire [31:0] jal_imm = {{11{inst[31]}}, inst[31], inst[19:12], inst[20], inst[30:21], 1'b0};
    wire [31:0] branch_imm = {{19{inst[31]}}, inst[31], inst[7], inst[30:25], inst[11:8], 1'b0};
    wire [31:0] branch_target = pc + branch_imm;

    assign is_jal    = (opcode == OPC_JAL);
    assign is_jalr   = (opcode == OPC_JALR);
    assign is_branch = (opcode == OPC_BRANCH);
    assign is_control = is_branch || is_jal || is_jalr;

    assign legal =
        (opcode == OPC_LUI) || (opcode == OPC_AUIPC) || is_jal ||
        (is_jalr && (funct3 == 3'b000)) ||
        (is_branch && ((funct3 == 3'b000) || (funct3 == 3'b001) || (funct3 == 3'b100) ||
                       (funct3 == 3'b101) || (funct3 == 3'b110) || (funct3 == 3'b111))) ||
        ((opcode == OPC_LOAD) && ((funct3 == 3'b000) || (funct3 == 3'b001) || (funct3 == 3'b010) ||
                                  (funct3 == 3'b100) || (funct3 == 3'b101))) ||
        ((opcode == OPC_STORE) && ((funct3 == 3'b000) || (funct3 == 3'b001) || (funct3 == 3'b010))) ||
        ((opcode == OPC_OP_IMM) && ((funct3 != 3'b001) || (inst[31:25] == 7'b0000000)) &&
                                  ((funct3 != 3'b101) || (inst[31:25] == 7'b0000000) || (inst[31:25] == 7'b0100000))) ||
        ((opcode == OPC_OP) && ((inst[31:25] == 7'b0000000) ||
                               ((inst[31:25] == 7'b0100000) && ((funct3 == 3'b000) || (funct3 == 3'b101)))));

    // Simple static predictor: forward branches taken, backward branches not taken.
    assign branch_predict_taken = is_branch && !branch_imm[31];
    assign jal_target = pc + jal_imm;
    assign branch_pred_next_pc = branch_predict_taken ? branch_target : seq_pc;

endmodule
