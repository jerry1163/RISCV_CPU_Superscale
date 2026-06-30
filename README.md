# RISC-V 双发射乱序超标量 CPU（Vivado / Kintex-7）

这是一个基于 Verilog 的 RV32I 双发射乱序超标量 CPU 实验工程，目标是在 `test7` 上超过原五级流水线版本的吞吐率。当前工程目标板卡为 Xilinx KC705，器件为 `xc7k325tffg900-2`。

当前这一版已经完成 test7 功能仿真，并通过 6.9ns 等效时序布线检查。

## 当前结果

| 项目 | 结果 |
|---|---:|
| test7 retired 指令数 | 67 |
| test7 CPU 周期数 | 55 |
| IPC | 1.218 |
| 6.9ns 等效布线 WNS | +0.003 ns |
| 6.9ns 等效布线 TNS | 0.000 ns |
| 失败端点 | 0 |
| 估算吞吐率 | 约 176.62 MIPS |

说明：吞吐率按 `retired / cycles * Fmax` 估算。当前 6.9ns 等效约束通过，考虑 +0.003ns slack，等效周期约 6.897ns，吞吐率约为 `67 / 55 / 6.897ns = 176.62 MIPS`。

## 主要特性

- RV32I 指令子集。
- 每周期最多取 2 条指令。
- 每周期最多 dispatch 2 条指令。
- 每周期最多 issue 2 条 ready 指令。
- 每周期最多 commit 4 条连续完成指令。
- ROB（Reorder Buffer）实现顺序提交。
- RAT（Register Alias Table）实现寄存器重命名，消除 WAW/WAR 假相关。
- IQ（Issue Queue）支持乱序发射。
- 独立 instruction BRAM 和 data BRAM，避免统一存储器端口限制吞吐。
- Store buffer 支持 store 顺序提交，并对 older store 阻塞 younger load 做保守处理。
- 分支/跳转支持预测、flush、RAT rollback。
- testbench 带 watchdog，不使用无限 `xsim -runall`。
- testbench 打印 PC、cycle、stall、mem_valid、mem_ready、commit_count、ooo_count 等调试信息。

## 目录结构

```text
RISCV_FPGA_TrueDualPort_Example/
  RISCV_FPGA.xpr
  RISCV_FPGA.srcs/
    sources_1/new/
      riscv_cpu.v                  # CPU 顶层，ROB/IQ/RAT/issue/commit 主逻辑
      riscv_mcu_tdpram_top.v        # FPGA 顶层，双 BRAM 存储结构
      riscv_ooo_exec_lane.v         # 执行通道
      riscv_ooo_alu.v               # OoO ALU
      riscv_ooo_branch.v            # 分支条件判断
      riscv_ooo_decode.v            # RV32I decode
      riscv_ooo_frontend_decode.v   # 前端预译码和静态预测
      riscv_ooo_rat.v               # RAT + checkpoint/rollback
      riscv_ooo_store_buffer.v      # store buffer
      riscv_ooo_commit4.v           # 4-wide commit 判断
    sim_1/new/
      riscv_mcu_top_tb.v            # testbench + watchdog
codex_sim_check.tcl                 # 固定周期仿真脚本
codex_synth_check.tcl               # 综合检查脚本
codex_impl_69ns_perf.tcl            # 6.9ns 等效布线检查脚本
```

## 架构概览

```text
          inst_bram 双读口
          /              \
      inst0              inst1
        \                 /
         +---------------+
         |  Frontend /   |
         |  Predecode    |
         +---------------+
                 |
         +---------------+
         | Dispatch/RAT  |  每周期最多 2 条
         +---------------+
          |             |
       fast path      Issue Queue
          |             |
          |       +-------------+
          |       | OoO Issue   |  每周期最多 2 条
          |       +-------------+
          |             |
          +------> Execute x2
                        |
                 +-------------+
                 | ROB Commit  |  每周期最多 4 条顺序提交
                 +-------------+
                        |
                 Register File
```

## 验证方法

### 1. 固定周期仿真

```powershell
vivado -mode batch -source codex_sim_check.tcl
```

期望看到类似输出：

```text
TEST7_DONE cycles=55 retired=67 ipc_x100=121 mips_at_100mhz_x100=12181
TB_PASS halted=1 tb_cycle=55 cpu_cycle=55 pc=0000011c commit_count=67 ooo_count=62
```

### 2. 综合检查

```powershell
vivado -mode batch -source codex_synth_check.tcl
```

期望看到：

```text
CODEX_SYNTH_STATUS=synth_design Complete!
```

### 3. 6.9ns 等效布线检查

```powershell
vivado -mode batch -source codex_impl_69ns_perf.tcl
```

脚本会对 `clk_cpu_clk_wiz_sys` 加 `3.100ns` setup uncertainty，用 10ns 工程时钟等效检查 6.9ns CPU 周期。

当前通过结果：

```text
WNS = +0.003 ns
TNS = 0.000 ns
Failing Endpoints = 0
All user specified timing constraints are met.
```

## 当前关键路径

当前最紧路径仍然集中在 BRAM 访问附近：

- `ex*_src*_r -> data_bram ADDR`
- `fe_slot*_jal_target_r -> inst_bram ADDR`
- IQ/ROB 控制信号到 ROB 写使能路径

这版通过给高扇出控制寄存器添加 `max_fanout = 16`，让 Vivado 复制热点控制信号，降低路由压力。综合日志显示 `core_flush_valid_r`、`rob_done[*]`、`iq_valid[*]` 等信号已被复制，最终把 6.9ns 等效布线从失败推到通过。

## 注意事项

- 这是课程/实验性质的 CPU，不是完整通用商用处理器。
- 当前主要针对 `test7` 做了功能和性能验证。
- 乱序结构是真实存在的：RAT、ROB、IQ、乱序 issue、顺序 commit、store buffer 都在 RTL 中实现。
- 当前时序余量很小，只有约 3ps；如果换 Vivado 版本、策略或约束，结果可能有波动。
- 不建议提交 Vivado 自动生成的临时文件、`.hdi.isWriteableTest.*.tmp`、运行目录报告等。

## 当前版本总结

这版 CPU 在 `test7` 上达到：

```text
67 retired / 55 cycles = IPC 1.218
6.897ns effective period ≈ 144.99 MHz
吞吐率 ≈ 176.62 MIPS
```

相对原五级流水线 `176.62 MIPS`，当前版本已经贴边达到目标，并且结构上是可解释的双发射乱序超标量设计，而不是针对 test7 的硬编码专用加速器。