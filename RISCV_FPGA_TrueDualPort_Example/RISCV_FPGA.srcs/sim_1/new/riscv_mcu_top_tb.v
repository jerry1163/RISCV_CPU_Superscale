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
    integer dump_i;
    reg dump_done;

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
      dump_done = 1'b0;
      $display("TB_START max_cpu_cycles=%0d print_every=%0d", MAX_CPU_CYCLES, PRINT_EVERY);
    end

    always @(posedge uut.clk_cpu) begin
      if (!uut.dcm_locked) begin
        tb_cpu_cycles <= 0;
      end else begin
        tb_cpu_cycles <= tb_cpu_cycles + 1;
        if ((tb_cpu_cycles < 20) || ((tb_cpu_cycles % PRINT_EVERY) == 0) || dbg_stall || dbg_mem_valid || dbg_halted) begin
          $display("TB_MON t=%0t tb_cycle=%0d cpu_cycle=%0d pc=%h stall=%0b mem_valid=%0b mem_ready=%0b commit_count=%0d ooo_count=%0d issue0=%0b issue1=%0b branch_wait=%0b core_flush=%0b ctrl_exec=%0b iq_count=%0d rob_count=%0d pipe0=%0b pipe1=%0b sel0=%0b sel1=%0b",
                   $time, tb_cpu_cycles, dbg_cycle, dbg_pc, dbg_stall, dbg_mem_valid, dbg_mem_ready,
                   dbg_commit_count, dbg_ooo_count, uut.riscv_cpu_inst.issue0, uut.riscv_cpu_inst.issue1, uut.riscv_cpu_inst.branch_wait_r, uut.riscv_cpu_inst.core_flush_valid_r, uut.riscv_cpu_inst.ctrl_exec_valid, uut.riscv_cpu_inst.iq_count_r, uut.riscv_cpu_inst.rob_count_r, uut.riscv_cpu_inst.issue_pipe0_valid_r, uut.riscv_cpu_inst.issue_pipe1_valid_r, uut.riscv_cpu_inst.issue0_sel_r, uut.riscv_cpu_inst.issue1_sel_r);
        end
        if (!dump_done && (tb_cpu_cycles > 60) && dbg_stall && !uut.riscv_cpu_inst.issue0_sel_r && !uut.riscv_cpu_inst.issue1_sel_r) begin
          dump_done <= 1'b1;
          $display("IQ_DUMP_BEGIN cycle=%0d pc=%h rob_head=%0d rob_tail=%0d rob_count=%0d iq_count=%0d", dbg_cycle, dbg_pc, uut.riscv_cpu_inst.rob_head_r, uut.riscv_cpu_inst.rob_tail_r, uut.riscv_cpu_inst.rob_count_r, uut.riscv_cpu_inst.iq_count_r);
          for (dump_i = 0; dump_i < 24; dump_i = dump_i + 1) begin
            if (uut.riscv_cpu_inst.iq_valid[dump_i]) begin
              $display("IQ idx=%0d issued=%0b rob=%0d pc=%h inst=%h s1tv=%0b s1tag=%0d s1done=%0b s2tv=%0b s2tag=%0d s2done=%0b load=%0b store=%0b br=%0b jalr=%0b",
                       dump_i,
                       uut.riscv_cpu_inst.iq_issued[dump_i],
                       uut.riscv_cpu_inst.iq_rob_tag[dump_i],
                       uut.riscv_cpu_inst.iq_pc[dump_i],
                       uut.riscv_cpu_inst.iq_inst[dump_i],
                       uut.riscv_cpu_inst.iq_src1_tag_valid[dump_i],
                       uut.riscv_cpu_inst.iq_src1_tag[dump_i],
                       uut.riscv_cpu_inst.rob_done[uut.riscv_cpu_inst.iq_src1_tag[dump_i]],
                       uut.riscv_cpu_inst.iq_src2_tag_valid[dump_i],
                       uut.riscv_cpu_inst.iq_src2_tag[dump_i],
                       uut.riscv_cpu_inst.rob_done[uut.riscv_cpu_inst.iq_src2_tag[dump_i]],
                       uut.riscv_cpu_inst.iq_is_load[dump_i],
                       uut.riscv_cpu_inst.iq_is_store[dump_i],
                       uut.riscv_cpu_inst.iq_is_branch[dump_i],
                       uut.riscv_cpu_inst.iq_is_jalr[dump_i]);
            end
          end
          for (dump_i = 0; dump_i < 32; dump_i = dump_i + 1) begin
            if (uut.riscv_cpu_inst.rob_valid[dump_i]) begin
              $display("ROB idx=%0d done=%0b dstv=%0b rd=%0d pc=%h inst=%h store=%0b store_addr_v=%0b term=%0b value=%h",
                       dump_i,
                       uut.riscv_cpu_inst.rob_done[dump_i],
                       uut.riscv_cpu_inst.rob_dst_valid[dump_i],
                       uut.riscv_cpu_inst.rob_rd[dump_i],
                       uut.riscv_cpu_inst.rob_pc[dump_i],
                       uut.riscv_cpu_inst.rob_inst[dump_i],
                       uut.riscv_cpu_inst.rob_is_store[dump_i],
                       uut.riscv_cpu_inst.rob_store_addr_valid[dump_i],
                       uut.riscv_cpu_inst.rob_terminal[dump_i],
                       uut.riscv_cpu_inst.rob_value[dump_i]);
            end
          end
          $display("IQ_DUMP_END");
        end
        if (dbg_halted) begin
          $display("TB_PASS halted=1 tb_cycle=%0d cpu_cycle=%0d pc=%h commit_count=%0d ooo_count=%0d",
                   tb_cpu_cycles, dbg_cycle, dbg_pc, dbg_commit_count, dbg_ooo_count);
          $finish;
        end
        if (tb_cpu_cycles >= MAX_CPU_CYCLES) begin
          $display("TB_TIMEOUT max_cpu_cycles=%0d tb_cycle=%0d cpu_cycle=%0d pc=%h stall=%0b mem_valid=%0b mem_ready=%0b commit_count=%0d ooo_count=%0d issue0=%0b issue1=%0b branch_wait=%0b core_flush=%0b ctrl_exec=%0b iq_count=%0d rob_count=%0d pipe0=%0b pipe1=%0b sel0=%0b sel1=%0b",
                   MAX_CPU_CYCLES, tb_cpu_cycles, dbg_cycle, dbg_pc, dbg_stall, dbg_mem_valid,
                   dbg_mem_ready, dbg_commit_count, dbg_ooo_count, uut.riscv_cpu_inst.issue0, uut.riscv_cpu_inst.issue1, uut.riscv_cpu_inst.branch_wait_r, uut.riscv_cpu_inst.core_flush_valid_r, uut.riscv_cpu_inst.ctrl_exec_valid, uut.riscv_cpu_inst.iq_count_r, uut.riscv_cpu_inst.rob_count_r, uut.riscv_cpu_inst.issue_pipe0_valid_r, uut.riscv_cpu_inst.issue_pipe1_valid_r, uut.riscv_cpu_inst.issue0_sel_r, uut.riscv_cpu_inst.issue1_sel_r);
          $finish;
        end
      end
    end

endmodule








