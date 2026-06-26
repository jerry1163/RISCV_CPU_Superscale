`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2021/09/27 23:49:35
// Design Name: 
// Module Name: riscv_inst_decode
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module riscv_inst_decode(
    input [31:0] inst,
    output [2:0] funct3,
    output [6:0] funct7,
    output reg [1:0] alu_opcode,
    output alu_src_b_is_imm,
    output reg [1:0] reg_wr_src,
    output reg_wr_en,
    output mem_wr_en,
    output mem_rd_en,
    output reg [4:0] branch_opcode,
    output reg pc_gen_src,
    output reg opr_is_32b = 0,
    output [3:0] rd_mem_byte_mask, wr_mem_byte_mask,
    output ld_unsigned,
    output ebreak, ecall
    );
    
    wire [6:0] opcode = inst[6:0];
    assign funct3 = inst[14:12];
    assign funct7 = inst[31:25];
    assign ld_unsigned = funct3[2];
    
    always @(*) begin
      casex (opcode)
        7'b1100011: alu_opcode = 2'b01; // branch
        7'b011x011: alu_opcode = 2'b10; // base R-type ALU operation
        7'b001x011: alu_opcode = 2'b11; // base I-type ALU operation
           default: alu_opcode = 2'b00; // load, store, jalr
      endcase
    end
    
    always @(*) begin
      casex (opcode)
        7'b1100011: branch_opcode = {funct3, 2'b01};           // branch
        7'b110x111: branch_opcode = {2'b00, opcode[3], 2'b11}; // jal(1) & jalr(0)
        7'b1110011: branch_opcode = {2'b01, 1'b1, 2'b11};      // ebreak
           default: branch_opcode = 5'b00000;                  // no branch
      endcase
    end
    
    always @(*) begin
      casex (opcode)
        7'b110x111: pc_gen_src = 0; // jal & jalr: Rd = PC + 4
           default: pc_gen_src = 1; //      auipc: Rd = PC + imm
      endcase
    end
    
    assign alu_src_b_is_imm = (opcode == 7'b0000011) |  // load
                              (opcode == 7'b0100011) |  // store
                              (opcode == 7'b1100111) |  // jalr
                              (opcode == 7'b0010011) |  // base I-type ALU operation
                              (opcode == 7'b0011011);   // base I-type ALU operation 32-bit
    
    assign mem_rd_en = (opcode == 7'b0000011);            // load
    
    always @(*) begin
      casex(opcode)
        7'b0000011: reg_wr_src = 2'b01;                 // load
        7'b0010111: reg_wr_src = 2'b10;                 // auipc
        7'b110x111: reg_wr_src = 2'b10;                 // jal, jalr
        7'b0110111: reg_wr_src = 2'b11;                 // imm
        default: reg_wr_src = 2'b00;
      endcase 
    end
    
    assign reg_wr_en = (opcode == 7'b0110111) |         // lui 
                       (opcode == 7'b0010111) |         // auipc
                       (opcode == 7'b1101111) |         // jal
                       (opcode == 7'b1100111) |         // jalr
                       //(opcode == 7'b0000011) |       // load (delayed, generated with reg_wr_src for the next cycle)
                       (opcode == 7'b0010011) |         // base I-type ALU operation
                       (opcode == 7'b0011011) |         // base I-type ALU operation 32-bit
                       (opcode == 7'b0110011) |         // base R-type ALU operation
                       (opcode == 7'b0111011) ;         // base R-type ALU operation 32-bit
    
    assign mem_wr_en = (opcode == 7'b0100011);            // store
    
//    always @(*) begin
//      casex (opcode)
//        7'b0x11011: opr_is_32b = 1; // base ALU operation 32-bit
//           default: opr_is_32b = 0; // 64-bit operations
//      endcase
//    end

    reg [3:0] mem_byte_mask = 0;
    always @(*) begin
        casex (funct3[1:0])
            2'b00: mem_byte_mask = 4'b0001;             // lb & sb
            2'b01: mem_byte_mask = 4'b0011;             // lh & sh
          default: mem_byte_mask = 4'b1111;             // lw & sw
        endcase
    end
    assign rd_mem_byte_mask = mem_byte_mask;
    assign wr_mem_byte_mask = mem_wr_en ? mem_byte_mask : 4'b0000;
    
    assign ebreak = (opcode == 7'b1110011) & inst[20];
    assign ecall = (opcode == 7'b1110011) & (~inst[20]);
endmodule
