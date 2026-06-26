`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2021/09/27 21:34:58
// Design Name: 
// Module Name: riscv_reg_file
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


module riscv_reg_file #(
    parameter bitwidth = 32
    )(
    input clk, rst_n, wr_en, wr_en_load_data_r1,
    input [4:0] rd_idx_1, rd_idx_2, wr_idx, wr_idx_r1,
    input [bitwidth-1:0] wr_data, wr_load_data_r1,
    output [bitwidth-1:0] rd_dout_1, rd_dout_2
    );
    
    reg [bitwidth-1:0] x [0:31];
    assign rd_dout_1 = ((rd_idx_1 == wr_idx_r1) && wr_en_load_data_r1) ? wr_load_data_r1 : x[rd_idx_1];
    assign rd_dout_2 = ((rd_idx_2 == wr_idx_r1) && wr_en_load_data_r1) ? wr_load_data_r1 : x[rd_idx_2];
    
    integer i;
    always @(posedge clk) begin
      if (!rst_n) begin
        for (i = 0; i < 32; i = i + 1) begin
          x[i] <= {bitwidth{1'b0}};
        end
      end
      else begin
        x[0] <= {bitwidth{1'b0}};
        for (i = 1 ; i < 32; i = i + 1) begin
          if ((i == wr_idx) && wr_en) begin
            x[i] <= wr_data;
          end
          else if ((i == wr_idx_r1) && wr_en_load_data_r1) begin
            x[i] <= wr_load_data_r1;
          end
          else begin
            x[i] <= x[i];
          end
        end
//        if (wr_en && (wr_idx != 0)) x[wr_idx] <= wr_data;
//        else x[wr_idx] <= x[wr_idx];
      end
    end
endmodule
