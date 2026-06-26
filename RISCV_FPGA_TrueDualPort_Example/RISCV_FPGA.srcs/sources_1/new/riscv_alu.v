`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2021/09/27 09:18:23
// Design Name: 
// Module Name: riscv_alu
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


module riscv_alu #(
    parameter bitwidth = 32
    )(
    input [3:0] ctl_in,
    input [bitwidth-1:0] din_a, din_b,
    output [bitwidth-1:0] dout,
    output zero_flag
    );
    
    wire signed [bitwidth-1:0] din_a_s, din_b_s;
    assign din_a_s = din_a;
    assign din_b_s = din_b;
    wire signed [bitwidth:0] sub_s;
    assign sub_s = din_a_s - din_b_s;
    wire din_a_sign, din_b_sign, sub_s_sign;
    assign din_a_sign = din_a[bitwidth-1];
    assign din_b_sign = din_b[bitwidth-1];
    assign sub_s_sign = sub_s[bitwidth];
    
    reg [bitwidth-1:0] dout_s;
    always @(*) begin
      case (ctl_in)
        4'b0000: dout_s = din_a_s & din_b_s;
        4'b0001: dout_s = din_a_s | din_b_s;
        4'b0010: dout_s = din_a_s + din_b_s;
        4'b0110: dout_s = din_a_s - din_b_s;
        //4'b0110: dout_s = sub_s;
        //4'b0111: dout_s = (din_a_sign&~din_b_sign) | (sub_s_sign&~din_a_sign&~din_b_sign) | (sub_s_sign&din_a_sign&din_b_sign);
        4'b0111: dout_s = din_a_s < din_b_s;
        //4'b0101: dout_s = (~din_a_sign&din_b_sign) | (sub_s_sign&~din_a_sign&~din_b_sign) | (sub_s_sign&din_a_sign&din_b_sign);
        4'b0101: dout_s = din_a < din_b;
        4'b1100: dout_s = din_a_s ^ din_b_s;
        4'b0011: dout_s = din_a_s << din_b[4:0];
        4'b1011: dout_s = din_a_s >> din_b[4:0];
        4'b1111: dout_s = din_a_s >>> din_b[4:0];
        default: dout_s = 0;
      endcase
    end
    assign dout = dout_s;
    assign zero_flag = (dout == 0);
endmodule
