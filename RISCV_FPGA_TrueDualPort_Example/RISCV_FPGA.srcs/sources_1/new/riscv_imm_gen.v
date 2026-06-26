`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2021/10/03 15:17:25
// Design Name: 
// Module Name: riscv_imm_gen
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


module riscv_imm_gen#(
    parameter bitwidth = 32
    )(
    input [31:0] inst,
    output reg [bitwidth-1:0] imm
    );
    
    wire [6:0] opcode;
    assign opcode = inst[6:0];
    
    always @(*) begin
      casex (opcode)
        7'b0110111: imm = {{(bitwidth-31){inst[31]}}, inst[30:12], 12'd0};                                      // lui
        7'b0010111: imm = {{(bitwidth-31){inst[31]}}, inst[30:12], 12'd0};                                      // auipc
        7'b1101111: imm = {{(bitwidth+11-32){inst[31]}}, inst[31], inst[19:12], inst[20], inst[30:21], 1'b0};   // jal
        //7'b1100111: imm = {{(bitwidth+20-32){inst[31]}}, inst[31:20]};                                          // jalr
        7'b1100011: imm = {{(bitwidth+19-32){inst[31]}}, inst[31], inst[7], inst[30:25], inst[11:8], 1'b0};     // branch
        //7'b0000011: imm = {{(bitwidth+20-32){inst[31]}}, inst[31:20]};                                          // load
        //7'b001x011: imm = {{(bitwidth+20-32){inst[31]}}, inst[31:20]};                                          // base ALU operation
        7'b0100011: imm = {{(bitwidth+20-32){inst[31]}}, inst[31:25], inst[11:7]};                              // store
           default: imm = {{(bitwidth+20-32){inst[31]}}, inst[31:20]};
      endcase
    end
    
endmodule
