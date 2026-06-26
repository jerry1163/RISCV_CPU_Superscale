`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Finite watchdog testbench for the superscalar/OoO CPU experiment.
//////////////////////////////////////////////////////////////////////////////////

module riscv_mcu_top_tb();

    localparam integer MAX_CPU_CYCLES = 5000;
    localparam integer PRINT_EVERY    = 25;

    wire [31:0] PA = 32'h87654321;
    reg clk_sim;
    integer tb_cpu_cycles;

    initial begin
      clk_sim = 0;
      forever #5 clk_sim = ~clk_sim;
    end

    riscv_mcu_tdpram_top uut(
      .CLK_FPGA(clk_sim),
      .PA(PA)
    );

    wire [31:0] dbg_pc           = uut.riscv_cpu_inst.pc_r;
    wire [31:0] dbg_cycle        = uut.riscv_cpu_inst.cycle_count_r;
    wire [31:0] dbg_commit_count = uut.riscv_cpu_inst.instret_count_r;
    wire [31:0] dbg_ooo_count    = uut.riscv_cpu_inst.ooo_issue_count_r;
    wire        dbg_halted       = uut.riscv_cpu_inst.halted_r;
    wire        dbg_stall        = uut.riscv_cpu_inst.stall_debug;

    wire dbg_mem_valid = uut.data0_bram_rd_en || uut.data0_bram_wr_en ||
                         uut.data1_bram_rd_en || uut.data1_bram_wr_en;
    wire dbg_mem_ready = 1'b1;

    initial begin
      tb_cpu_cycles = 0;
      $display("TB_START max_cpu_cycles=%0d print_every=%0d", MAX_CPU_CYCLES, PRINT_EVERY);
    end

    always @(posedge uut.clk_cpu) begin
      if (!uut.dcm_locked) begin
        tb_cpu_cycles <= 0;
      end else begin
        tb_cpu_cycles <= tb_cpu_cycles + 1;
        if ((tb_cpu_cycles < 20) || ((tb_cpu_cycles % PRINT_EVERY) == 0) || dbg_stall || dbg_mem_valid || dbg_halted) begin
          $display("TB_MON t=%0t tb_cycle=%0d cpu_cycle=%0d pc=%h stall=%0b mem_valid=%0b mem_ready=%0b commit_count=%0d ooo_count=%0d issue0=%0b issue1=%0b",
                   $time, tb_cpu_cycles, dbg_cycle, dbg_pc, dbg_stall, dbg_mem_valid, dbg_mem_ready,
                   dbg_commit_count, dbg_ooo_count, uut.riscv_cpu_inst.issue0, uut.riscv_cpu_inst.issue1);
        end
        if (dbg_halted) begin
          $display("TB_PASS halted=1 tb_cycle=%0d cpu_cycle=%0d pc=%h commit_count=%0d ooo_count=%0d",
                   tb_cpu_cycles, dbg_cycle, dbg_pc, dbg_commit_count, dbg_ooo_count);
          $finish;
        end
        if (tb_cpu_cycles >= MAX_CPU_CYCLES) begin
          $display("TB_TIMEOUT max_cpu_cycles=%0d tb_cycle=%0d cpu_cycle=%0d pc=%h stall=%0b mem_valid=%0b mem_ready=%0b commit_count=%0d ooo_count=%0d issue0=%0b issue1=%0b",
                   MAX_CPU_CYCLES, tb_cpu_cycles, dbg_cycle, dbg_pc, dbg_stall, dbg_mem_valid,
                   dbg_mem_ready, dbg_commit_count, dbg_ooo_count, uut.riscv_cpu_inst.issue0, uut.riscv_cpu_inst.issue1);
          $finish;
        end
      end
    end

endmodule






