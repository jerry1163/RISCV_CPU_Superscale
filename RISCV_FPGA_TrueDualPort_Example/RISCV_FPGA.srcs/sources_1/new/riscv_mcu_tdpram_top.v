`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: riscv_mcu_tdpram_top
// Description:
//   Top wrapper for the 2-issue CPU experiment.
//
//   The original design used one true-dual-port BRAM as unified instruction/data
//   memory.  That physically prevents sustained 2-issue execution.  This version
//   uses two BRAM instances initialized from the same memory image:
//     - inst_bram: both ports are read-only instruction fetch ports
//     - data_bram: both ports are data load/store ports
//
//   This gives the CPU a real 64-bit instruction fetch path and two data-memory
//   access slots per cycle for the test7 superscalar throughput experiment.
//////////////////////////////////////////////////////////////////////////////////

module riscv_mcu_tdpram_top#(
    parameter bitwidth = 32
    )(
    input CLK_FPGA,
    inout [31:0] PA
    );

    wire clk_cpu, dcm_locked;
    clk_wiz_sys clk_wiz_sys_inst(
      .clk_cpu(clk_cpu),
      .locked(dcm_locked),
      .clk_in1(CLK_FPGA)
    );

    localparam data_bram_addr_hi = 32'h000FFFFF;

    wire [bitwidth-1:0] inst_bram_addr0;
    wire [bitwidth-1:0] inst_bram_addr1;
    wire [31:0] inst0_bram_rd_data;
    wire [31:0] inst1_bram_rd_data;

    wire [bitwidth-1:0] data0_bram_addr;
    wire [bitwidth-1:0] data1_bram_addr;
    wire [bitwidth-1:0] data0_bram_wr_data;
    wire [bitwidth-1:0] data1_bram_wr_data;
    wire [bitwidth-1:0] data0_bram_wr_addr;
    wire [bitwidth-1:0] data1_bram_wr_addr;
    wire [3:0] data0_bram_wr_byte_mask;
    wire [3:0] data1_bram_wr_byte_mask;
    wire [3:0] data0_bram_wr_byte_mask_mux;
    wire [3:0] data1_bram_wr_byte_mask_mux;
    wire data0_bram_wr_en;
    wire data1_bram_wr_en;
    wire data0_bram_rd_en;
    wire data1_bram_rd_en;
    wire [bitwidth-1:0] data0_bram_dout;
    wire [bitwidth-1:0] data1_bram_dout;
    reg [bitwidth-1:0] data0_bram_rd_data;
    reg [bitwidth-1:0] data1_bram_rd_data;

    riscv_cpu #(
      .bitwidth(bitwidth)
    ) riscv_cpu_inst (
      .clk(clk_cpu),
      .rst_n(dcm_locked),
      .inst0(inst0_bram_rd_data),
      .inst1(inst1_bram_rd_data),
      .inst_bram_addr0(inst_bram_addr0),
      .inst_bram_addr1(inst_bram_addr1),
      .data0_bram_rd_data(data0_bram_rd_data),
      .data1_bram_rd_data(data1_bram_rd_data),
      .data0_bram_addr(data0_bram_addr),
      .data1_bram_addr(data1_bram_addr),
      .data0_bram_wr_data(data0_bram_wr_data),
      .data1_bram_wr_data(data1_bram_wr_data),
      .data0_bram_wr_addr(data0_bram_wr_addr),
      .data1_bram_wr_addr(data1_bram_wr_addr),
      .data0_bram_wr_byte_mask(data0_bram_wr_byte_mask),
      .data1_bram_wr_byte_mask(data1_bram_wr_byte_mask),
      .data0_bram_wr_en(data0_bram_wr_en),
      .data1_bram_wr_en(data1_bram_wr_en),
      .data0_bram_rd_en(data0_bram_rd_en),
      .data1_bram_rd_en(data1_bram_rd_en)
    );

    tdp_bram inst_bram_inst (
      .clka(clk_cpu),
      .ena(1'b1),
      .wea(4'b0000),
      .addra(inst_bram_addr0[16:2]),
      .dina(32'b0),
      .douta(inst0_bram_rd_data),
      .clkb(clk_cpu),
      .enb(1'b1),
      .web(4'b0000),
      .addrb(inst_bram_addr1[16:2]),
      .dinb(32'b0),
      .doutb(inst1_bram_rd_data)
    );

    assign data0_bram_wr_byte_mask_mux = (data0_bram_wr_en && (data0_bram_wr_addr < data_bram_addr_hi)) ? data0_bram_wr_byte_mask : 4'b0000;
    assign data1_bram_wr_byte_mask_mux = (data1_bram_wr_en && (data1_bram_wr_addr < data_bram_addr_hi)) ? data1_bram_wr_byte_mask : 4'b0000;

    tdp_bram data_bram_inst (
      .clka(clk_cpu),
      .ena(1'b1),
      .wea(data0_bram_wr_byte_mask_mux),
      .addra(data0_bram_addr[16:2]),
      .dina(data0_bram_wr_data),
      .douta(data0_bram_dout),
      .clkb(clk_cpu),
      .enb(1'b1),
      .web(data1_bram_wr_byte_mask_mux),
      .addrb(data1_bram_addr[16:2]),
      .dinb(data1_bram_wr_data),
      .doutb(data1_bram_dout)
    );

    reg [bitwidth-1:0] data0_bram_addr_r1 = 0;
    reg [bitwidth-1:0] data1_bram_addr_r1 = 0;
    reg data0_bram_rd_en_r1 = 0;
    reg data1_bram_rd_en_r1 = 0;
    reg [bitwidth-1:0] pout = 0;
    reg [bitwidth-1:0] pa_t = 32'hffffffff;

    always @(posedge clk_cpu) begin
      data0_bram_addr_r1 <= data0_bram_addr;
      data1_bram_addr_r1 <= data1_bram_addr;
      data0_bram_rd_en_r1 <= data0_bram_rd_en;
      data1_bram_rd_en_r1 <= data1_bram_rd_en;
    end

    always @(posedge clk_cpu) begin
      if (data0_bram_wr_en && (data0_bram_wr_addr == 32'h80000000)) pout <= data0_bram_wr_data;
      else if (data1_bram_wr_en && (data1_bram_wr_addr == 32'h80000000)) pout <= data1_bram_wr_data;
    end

    always @(posedge clk_cpu) begin
      if (data0_bram_wr_en && (data0_bram_wr_addr == 32'h80000001)) pa_t <= data0_bram_wr_data;
      else if (data1_bram_wr_en && (data1_bram_wr_addr == 32'h80000001)) pa_t <= data1_bram_wr_data;
    end

    genvar i;
    generate
      for (i = 0; i < bitwidth; i = i + 1) begin: port_loop
        assign PA[i] = pa_t[i] ? 1'bz : pout[i];
      end
    endgenerate

    reg [bitwidth-1:0] pin_r = 0;
    always @(posedge clk_cpu) begin
      pin_r <= PA;
    end

    always @(*) begin
      if (data0_bram_rd_en_r1 && (data0_bram_addr_r1 == 32'h80000000)) data0_bram_rd_data = pin_r;
      else data0_bram_rd_data = data0_bram_dout;
    end

    always @(*) begin
      if (data1_bram_rd_en_r1 && (data1_bram_addr_r1 == 32'h80000000)) data1_bram_rd_data = pin_r;
      else data1_bram_rd_data = data1_bram_dout;
    end
endmodule

