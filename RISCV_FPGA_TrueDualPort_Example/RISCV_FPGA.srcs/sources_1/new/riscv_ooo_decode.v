`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Decode helper for the OoO/superscalar CPU frontend.
//////////////////////////////////////////////////////////////////////////////////

module riscv_ooo_decode(
    input      [31:0] inst,
    output     [4:0]  rs1,
    output     [4:0]  rs2,
    output     [4:0]  rd,
    output     [2:0]  funct3,
    output reg [31:0] imm,
    output reg [4:0]  alu_op,
    output reg        src1_valid,
    output reg        src2_valid,
    output            dst_valid,
    output            legal,
    output            is_control,
    output            is_load,
    output            is_store,
    output            is_branch,
    output            is_jal,
    output            is_jalr,
    output            is_lui,
    output            is_auipc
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
    localparam [4:0] ALU_NONE   = 5'd31;

    wire [6:0] opcode = inst[6:0];

    assign rs1    = inst[19:15];
    assign rs2    = inst[24:20];
    assign rd     = inst[11:7];
    assign funct3 = inst[14:12];

    assign is_lui     = (opcode == OPC_LUI);
    assign is_auipc   = (opcode == OPC_AUIPC);
    assign is_jal     = (opcode == OPC_JAL);
    assign is_jalr    = (opcode == OPC_JALR);
    assign is_branch  = (opcode == OPC_BRANCH);
    assign is_load    = (opcode == OPC_LOAD);
    assign is_store   = (opcode == OPC_STORE);
    assign is_control = is_branch || is_jal || is_jalr;
    assign dst_valid  = (rd != 5'd0) && (is_lui || is_auipc || is_jal || is_jalr || is_load || (opcode == OPC_OP_IMM) || (opcode == OPC_OP));

    assign legal =
        is_lui || is_auipc || is_jal ||
        (is_jalr && (funct3 == 3'b000)) ||
        (is_branch && ((funct3 == 3'b000) || (funct3 == 3'b001) || (funct3 == 3'b100) || (funct3 == 3'b101) || (funct3 == 3'b110) || (funct3 == 3'b111))) ||
        (is_load && ((funct3 == 3'b000) || (funct3 == 3'b001) || (funct3 == 3'b010) || (funct3 == 3'b100) || (funct3 == 3'b101))) ||
        (is_store && ((funct3 == 3'b000) || (funct3 == 3'b001) || (funct3 == 3'b010))) ||
        ((opcode == OPC_OP_IMM) && ((funct3 != 3'b001) || (inst[31:25] == 7'b0000000)) &&
                                  ((funct3 != 3'b101) || (inst[31:25] == 7'b0000000) || (inst[31:25] == 7'b0100000))) ||
        ((opcode == OPC_OP) && ((inst[31:25] == 7'b0000000) || ((inst[31:25] == 7'b0100000) && ((funct3 == 3'b000) || (funct3 == 3'b101)))));

    always @(*) begin
        case (opcode)
            OPC_LUI, OPC_AUIPC: imm = {inst[31:12], 12'b0};
            OPC_JAL:    imm = {{11{inst[31]}}, inst[31], inst[19:12], inst[20], inst[30:21], 1'b0};
            OPC_BRANCH: imm = {{19{inst[31]}}, inst[31], inst[7], inst[30:25], inst[11:8], 1'b0};
            OPC_STORE:  imm = {{20{inst[31]}}, inst[31:25], inst[11:7]};
            OPC_JALR, OPC_LOAD, OPC_OP_IMM: imm = {{20{inst[31]}}, inst[31:20]};
            default:    imm = 32'b0;
        endcase
    end

    always @(*) begin
        case (opcode)
            OPC_JALR, OPC_BRANCH, OPC_LOAD, OPC_STORE, OPC_OP_IMM, OPC_OP: src1_valid = 1'b1;
            default: src1_valid = 1'b0;
        endcase
    end

    always @(*) begin
        case (opcode)
            OPC_BRANCH, OPC_STORE, OPC_OP: src2_valid = 1'b1;
            default: src2_valid = 1'b0;
        endcase
    end

    always @(*) begin
        case (opcode)
            OPC_LUI: alu_op = ALU_PASS_B;
            OPC_AUIPC, OPC_JAL, OPC_JALR, OPC_LOAD, OPC_STORE: alu_op = ALU_ADD;
            OPC_OP_IMM: begin
                case (funct3)
                    3'b000: alu_op = ALU_ADD;
                    3'b001: alu_op = ALU_SLL;
                    3'b010: alu_op = ALU_SLT;
                    3'b011: alu_op = ALU_SLTU;
                    3'b100: alu_op = ALU_XOR;
                    3'b101: alu_op = inst[30] ? ALU_SRA : ALU_SRL;
                    3'b110: alu_op = ALU_OR;
                    3'b111: alu_op = ALU_AND;
                    default: alu_op = ALU_NONE;
                endcase
            end
            OPC_OP: begin
                case (funct3)
                    3'b000: alu_op = inst[30] ? ALU_SUB : ALU_ADD;
                    3'b001: alu_op = ALU_SLL;
                    3'b010: alu_op = ALU_SLT;
                    3'b011: alu_op = ALU_SLTU;
                    3'b100: alu_op = ALU_XOR;
                    3'b101: alu_op = inst[30] ? ALU_SRA : ALU_SRL;
                    3'b110: alu_op = ALU_OR;
                    3'b111: alu_op = ALU_AND;
                    default: alu_op = ALU_NONE;
                endcase
            end
            default: alu_op = ALU_NONE;
        endcase
    end
endmodule


