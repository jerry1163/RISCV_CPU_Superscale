`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2021/10/03 15:48:48
// Design Name: 
// Module Name: riscv_alu_decode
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


module riscv_alu_decode(
    input [1:0] alu_opcode,
    input [2:0] funct3,
    input [6:0] funct7,
    output reg [3:0] alu_ctl
    );
    
    always @(*) begin
      casez(alu_opcode)
          2'b01: casez(funct3)
                    3'b00?: alu_ctl = 4'b0110;                  // beq & bne: sub
                    3'b1??: alu_ctl = {2'b01,~funct3[1],1'b1};  // blt(u) & bge(u): slt & sltu
                   default: alu_ctl = 4'b0110;
                 endcase
          2'b1?: case(funct3)
                    3'b000: alu_ctl = {1'b0, (~alu_opcode[0])&funct7[5], 2'b10}; // add & sub
                    3'b001: alu_ctl = 4'b0011; // sll
                    3'b010: alu_ctl = 4'b0111; // slt
                    3'b011: alu_ctl = 4'b0101; // sltu
                    3'b100: alu_ctl = 4'b1100; // xor
                    3'b101: alu_ctl = {1'b1, funct7[5], 2'b11}; // srl & sra
                    3'b110: alu_ctl = 4'b0001; // or
                    3'b111: alu_ctl = 4'b0000; // and
                   default: alu_ctl = 4'b0010;
                 endcase
        default: alu_ctl = 4'b0010;                   // alu_opcode == 2'b00: load, store, jalr: add
      endcase
    end
endmodule
