# RV32I 双发射乱序执行 CPU（Vivado / Kintex-7）

这是一个使用 Verilog 实现的 **RV32I 双发射（Superscalar）乱序执行（Out-of-Order）** CPU 工程。工程以探索超标量处理器架构、寄存器重命名、乱序发射和顺序提交为主要目标，能够在 Vivado 2019.2 中运行 test7，并通过自动 testbench 检查执行结果。

与同一作者的五级顺序流水线版本（[RISCV_CPU](https://github.com/jerry1163/RISCV_CPU)）不同，本工程实现了：

- **每周期双指令取指**（64-bit 取指宽度）。
- **寄存器重命名**（RAT — Register Alias Table），消除 WAW/WAR 假相关。
- **32 项重排序缓冲**（ROB — Reorder Buffer），实现顺序提交。
- **32 项发射队列**（IQ — Issue Queue），支持乱序发射。
- **每周期最多 2 条指令发射 + 最多 4 条指令提交**。
- **Fast Path**：JAL、操作数立即可用的 JALR 和条件分支绕过 IQ 直接完成。
- **双 True Dual Port BRAM**：1 个专用于取指（双读口），1 个专用于数据访问（双读写口）。
- 静态分支预测（前向跳转预测 taken，后向跳转预测 not-taken）。
- Store-to-load 保守阻塞检测。
- 自动 watchdog testbench，支持性能统计。

## 1. 当前工程状态

| 项目 | 当前配置 |
|---|---|
| Vivado 版本 | 2019.2 |
| FPGA | `xc7k325tffg900-2`（Kintex-7） |
| 综合顶层 | `riscv_mcu_tdpram_top` |
| 默认仿真顶层 | `riscv_mcu_top_tb` |
| 输入时钟 | 100 MHz |
| CPU 时钟 | 200 MHz |
| CPU 时钟周期 | 5 ns |
| 指令集 | RV32I（无乘除法 M 扩展） |
| test7 | PASS，性能统计见仿真输出 |

## 2. 为什么需要超标量 + 乱序执行

### 2.1 超标量 vs 标量流水线

标量流水线（如五级顺序）每周期最多取指 1 条、完成 1 条。超标量（Superscalar）每周期取指 N 条、完成最多 N 条：

```text
标量五级流水线：                双发射超标量：
周期  1    2    3    4    5     周期  1    2    3    4
I1   IF   ID   EX   MEM  WB     I1   IF   ID   EX   WB
I2        IF   ID   EX   MEM    I2   IF   ID   EX   WB
I3             IF   ID   EX     I3        IF   ID   EX
I4                  IF   ID     I4        IF   ID   EX
```

### 2.2 乱序执行解决什么问题

假设指令序列：

```assembly
lw   x5, 0(x1)     # 需要等待内存，3 周期延迟
add  x6, x2, x3    # 与 x5 无关，可以立即执行
sub  x7, x4, x8    # 与 x5 无关，可以立即执行
```

顺序流水线中，add 和 sub 必须等待 lw 完成（因为要按顺序写回）。乱序执行中，add 和 sub 可以**越过 lw 先执行**，只在提交阶段按顺序写回寄存器堆。

```text
Dispatch 顺序：   lw  |  add  |  sub
                    ↓      ↓       ↓
执行完成顺序：   add  |  sub  |  lw     ← 乱序！
                    ↓      ↓       ↓
Commit 顺序：     lw  |  add  |  sub    ← 顺序提交，保证精确异常
```

### 2.3 假相关问题与重命名

```assembly
add  x5, x1, x2    # x5 = x1 + x2
sub  x5, x3, x4    # x5 = x3 - x4  （与上条写同一寄存器）
xor  x6, x5, x7    # x6 = x5 ^ x7  （只依赖第二条的结果）
```

在没有重命名的 CPU 中，第三条指令只能等第二条完成后才能读 x5（WAW 假相关）。通过 RAT 重命名：

```text
add  x5, x1, x2 → 分配 ROB tag=3，RAT[x5]=3
sub  x5, x3, x4 → 分配 ROB tag=4，RAT[x5]=4（覆盖！tag=3 的结果无人读）
xor  x6, x5, x7 → 读 RAT[x5]=4，依赖 tag=4，与 tag=3 无关
```

## 3. 整体架构

```text
                         +--------------+
        取指地址0 ────────| Port A  (读) |  指令 BRAM
        取指地址1 ────────| Port B  (读) |  (2个只读口, 64-bit取指)
                         +--------------+
                               |
                         inst0, inst1 (2条/周期)
                               |
                               v
                    +-------------------+
                    |    Dispatch       |  每周期0-2条
                    |  • 指令合法性检查   |  RAT查找 + ROB/IQ分配
                    |  • 寄存器重命名     |  Slot间前递检测
                    |  • Fast Path识别   |
                    +-------------------+
                         |           |
                    fast |           | slow (需要等操作数)
                         |           v
                         |    +-------------+
                         |    | Issue Queue |  32项
                         |    |  (IQ)       |  选择ready指令发射
                         |    +-------------+
                         |           |
                         |    issue0, issue1 (每周期0-2条)
                         |           v
                         |    +-----------------+
                         +--->|   Execute       |  2路ALU
                              |   • ALU运算      |  2路load/store
                              |   • 地址计算      |  分支比较
                              |   • 分支判定      |
                              +-----------------+
                                       |
                                       v
                              +-----------------+
                              |   ROB (32项)     |  环形缓冲
                              |   顺序提交0-4条/周期|
                              |   写寄存器堆       |
                              +-----------------+
                                       |
                                       v
                                  寄存器堆
```

## 4. 三大核心数据结构

### 4.1 RAT（Register Alias Table）— 寄存器重命名表

32 项，每项对应一个逻辑寄存器。记录该寄存器的最新写入对应的 ROB tag。

```
rat_valid[r]: 是否有"飞行中"的写入（在 ROB 中但未提交）
rat_tag[r]:   写入该寄存器的指令在 ROB 中的编号
```

`get_src` task（`riscv_cpu.v` line 392-418）实现操作数获取：

```
读 rs 寄存器：
  ├─ rs==x0  →  直接返回 0
  ├─ RAT[rs] valid:
  │   ├─ ROB[tag] 已 done → 从 ROB 取值（旁路）
  │   └─ ROB[tag] 未 done → 记录 tag 依赖，等待
  └─ RAT[rs] invalid → 从寄存器堆直接读
```

### 4.2 ROB（Reorder Buffer）— 重排序缓冲

32 项环形缓冲，维护**程序顺序**。

```
rob_head:  提交指针（最老未提交指令）
rob_tail:  分配指针（下一条新指令位置）
rob_count: 当前飞行中指令数

每项包含：
  valid, done              — 状态
  rd, value                — 目标寄存器和结果值
  pc, inst                 — 调试/恢复信息
  is_store, store_addr,    — store 专用字段
  store_data, store_mask
  terminal                 — halt 标记
```

**关键特性**：
- **顺序分配**（dispatch 时 tail++）
- **乱序完成**（任意指令执行完即 done=1）
- **顺序提交**（只有 head 位置 done 了才能 retire）

### 4.3 IQ（Issue Queue）— 发射队列

32 项，存储已分派但操作数未就绪的指令。

```
每项包含：
  valid, issued          — 状态
  rob_tag                — 关联的 ROB 项
  pc, inst, imm          — 指令信息
  alu_op, funct3          — 执行控制
  src1_tag_valid, src1_tag, src1_value  — 操作数1（tag或值）
  src2_tag_valid, src2_tag, src2_value  — 操作数2
  is_load, is_store,      — 指令类型标记
  is_branch, is_jal, is_jalr,
  is_lui, is_auipc
  predicted, pred_next_pc — 分支预测信息
```

发射条件（`iq_can_issue` function，line 384-389）：

```verilog
iq_can_issue =
  valid && !issued           // 有效且未发射
  && src1 就绪               // 无 tag 依赖 或 依赖项已 done
  && src2 就绪
  && load 不受更老 store 阻塞  // 地址冲突检测
```

## 5. 流水线四阶段

### 5.1 Dispatch — 分派与重命名

每周期最多分派 **2 条指令**（slot0 和 slot1）：

```
dispatch0_valid 条件：
  rst_n && !halted && !branch_wait
  && ROB 有≥1空位 && IQ 有≥1空位 && 指令合法

dispatch1_valid 条件：
  dispatch0_valid && slot0 不是阻塞 slot1 的控制指令
  && ROB 有≥2空位 && IQ 有≥2空位 && 指令合法
```

**Slot 间前递**（line 537-546）：若 slot0 和 slot1 存在 RAW 相关，直接将 slot0 的 ROB tag 传给 slot1：

```verilog
if (slot0 写 rd && rd != x0 && slot1 读同一 rs)
    slot1 的 src tag = dispatch_tag0;  // 直接建立依赖
```

**Fast Path**（line 556-557）：以下指令绕过 IQ，dispatch 时立即完成：
- JAL（无条件，目标已知）
- JALR 且源寄存器立即可用
- 条件分支且两个源寄存器立即可用（可以立即判定）

### 5.2 Issue — 发射

每周期从 IQ 中扫描选择最多 **2 条**就绪指令发射：

```verilog
for (j = 0; j < 32; j++) begin
    if (iq_can_issue(j)) begin
        if (!issue0) → 选中为 issue0（标记是否乱序）
        else if (!issue1) → 选中为 issue1
    end
end
```

- **优先级扫描**：IQ 索引从小到大，先找到的先发射
- **OOO 标记**：若有更老指令未完成，`issue_ooo_r = 1`

### 5.3 Execute — 执行

两个并行执行单元：

| 信号 | slot0 | slot1 |
|------|-------|-------|
| ALU 操作数 A | exec0_src1 (或 PC/0) | exec1_src1 (或 PC/0) |
| ALU 操作数 B | exec0_src2 或立即数 | exec1_src2 或立即数 |
| ALU 操作 | alu_exec(op, a, b) | alu_exec(op, a, b) |
| Load 地址 | exec0_src1 + imm | exec1_src1 + imm |
| Store 地址/数据 | exec0_src1 + imm / exec0_src2 | exec1_src1 + imm / exec1_src2 |
| 分支判定 | branch_taken(funct3, src1, src2) | 同上 |

**Load**：执行时设 `load0_valid_r`，下一周期 BRAM 返回数据后写 ROB。

**Store**：执行时在 ROB 中记录地址、数据、掩码。等到 commit 时执行实际 BRAM 写入。

### 5.4 Commit — 顺序提交

每周期检查 ROB 头部，最多提交 **4 条**连续已完成指令：

```verilog
commit0_retire = rob[head].valid && rob[head].done && !rob[head].terminal;
commit1_retire = commit0_retire && rob[head+1].valid && rob[head+1].done;
commit2_retire = commit1_retire && rob[head+2].valid && rob[head+2].done;
commit3_retire = commit2_retire && rob[head+3].valid && rob[head+3].done;
```

提交时更新寄存器堆、清除 RAT、释放 ROB 项。

## 6. 分支预测与恢复

### 6.1 静态预测策略

```verilog
predict_taken = (is_branch && !imm[31]);  // 前向分支 → taken
```

- JAL 始终在 Fast Path 处理（无条件跳转）。
- JALR 且 src1 立即可用 → Fast Path。
- 条件分支且两个操作数立即可用 → Fast Path（可立即判定实际方向）。
- 条件分支且操作数不可用 → 通过 IQ 发射，使用静态预测方向继续取指。

### 6.2 误预测恢复

```verilog
exec_redirect = 控制指令 && (!predicted || 实际目标 != 预测目标)
```

误预测发生时：
1. 清空 ROB 中错误路径上的所有指令（head 到 tail 之间的已分派但未 committed 的指令）
2. PC 跳转到正确的目标地址
3. `branch_wait_r` 清零，前端恢复取指

### 6.3 branch_wait_r 机制

当分派了需要 IQ 验证的条件分支时：
- 前端暂时停止取指（`branch_wait_r = 1`）
- 等待该分支在 IQ 中发射并执行
- 若预测正确 → 继续从预测方向取指
- 若预测错误 → EX 重定向恢复

## 7. 存储系统

### 7.1 双 BRAM 架构

| BRAM | Port A 用途 | Port B 用途 |
|------|-----------|-----------|
| **inst_bram** | 取指口 0（只读） | 取指口 1（只读） |
| **data_bram** | 数据 load/store 口 0 | 数据 load/store 口 1 |

两个 BRAM 使用相同的 `.coe` 文件初始化（指令和数据在同一镜像中）。

### 7.2 Store-to-Load 阻塞

`older_store_blocks_load` function（line 331-344）实现保守的 store-to-load 转发检测：

```
load 要发射时，扫描 ROB 中所有更老的 store：
  ├─ store 地址未知 → 阻塞 load（保守）
  ├─ store 地址 [31:2] == load 地址 [31:2] → 阻塞 load（同字冲突）
  └─ 无冲突 → 允许 load 发射
```

当前实现**不进行实际的 store-to-load 数据前递**，只做阻塞检测。

### 7.3 MMIO

保留与原版相同的 MMIO 地址：

| 地址 | 功能 |
|------|------|
| `0x80000000` | PA 输入/输出数据 |
| `0x80000001` | PA 三态控制 |
| `0x00000000 - 0x000FFFFF` | 数据 BRAM（低 1MB 映射到 128KB 物理 BRAM） |

## 8. 支持的指令

### RV32I

| 类型 | 指令 |
|------|------|
| R-type | `add sub sll slt sltu xor srl sra or and` |
| I-type ALU | `addi slli slti sltiu xori srli srai ori andi` |
| Load | `lb lh lw lbu lhu` |
| Store | `sb sh sw` |
| Branch | `beq bne blt bge bltu bgeu` |
| Jump | `jal jalr` |
| Upper immediate | `lui auipc` |

### 不支持的指令

- **RV32M** 乘除法（mul/mulh/mulhsu/mulhu/div/divu/rem/remu）
- System/CSR 指令
- FENCE/FENCE.I
- ECALL/EBREAK（译码识别但不触发异常）

## 9. 文件说明

### 9.1 RTL 源码

| 文件 | 作用 |
|------|------|
| `riscv_cpu.v` | **核心**：取指、分派、重命名、IQ、发射、执行、ROB 提交、分支预测与恢复 |
| `riscv_inst_decode.v` | 指令译码（控制信号生成） |
| `riscv_imm_gen.v` | 立即数生成（I/S/B/U/J 五种格式） |
| `riscv_alu.v` | 32 位整数 ALU |
| `riscv_alu_decode.v` | ALU 控制译码 |
| `riscv_reg_file.v` | 32×32 位寄存器堆（支持 load 数据延迟写旁路） |
| `riscv_pc_gen.v` | 历史遗留模块（当前未使用） |
| `riscv_mcu_tdpram_top.v` | FPGA 顶层（Clock Wizard + 双 BRAM + CPU + MMIO） |

### 9.2 仿真与工具

| 文件 | 作用 |
|------|------|
| `riscv_mcu_top_tb.v` | watchdog testbench（自动检测 halt 和超时） |
| `test7_tdp.coe` | test7 指令/数据镜像 |
| `test9.s` | test9 RV32M 汇编源码（当前 CPU 不支持 M 扩展，保留供参考） |

### 9.3 约束与脚本

| 文件 | 作用 |
|------|------|
| `mul_para.xdc` | 时钟约束（100MHz 输入，200MHz CPU） |

## 10. 快速开始

### 10.1 打开 Vivado 工程

使用 Vivado 2019.2 打开：

```text
RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.xpr
```

### 10.2 运行行为仿真

在 Vivado Tcl Console 中执行：

```tcl
close_sim -force
set_property top riscv_mcu_top_tb [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
launch_simulation
run all
```

仿真会自动检测 `jal x30, 0`（`0x00000f6f` @ PC=`0x114`）自循环作为程序结束标志，输出：

```text
TEST7_DONE cycles=... retired=... ipc_x100=... mips_at_100mhz_x100=... pc=... ooo_issues=...
REG x1=... x2=... x3=... x4=... x5=... x30=... x31=...
```

超时阈值：5000 个 CPU 周期。

### 10.3 推荐波形信号

CPU 核心状态：

- `uut/riscv_cpu_inst/pc_r` — 当前 PC
- `uut/riscv_cpu_inst/halted_r` — halt 标志
- `uut/riscv_cpu_inst/cycle_count_r` — CPU 周期计数
- `uut/riscv_cpu_inst/instret_count_r` — 已提交指令数

前端与分派：

- `uut/riscv_cpu_inst/dispatch0_valid` / `dispatch1_valid` — 分派有效
- `uut/riscv_cpu_inst/dispatch_width` — 分派宽度（0/1/2）
- `uut/riscv_cpu_inst/branch_wait_r` — 分支等待标志
- `uut/riscv_cpu_inst/frontend_stall` — 前端阻塞

发射与执行：

- `uut/riscv_cpu_inst/issue0` / `issue1` — 发射有效
- `uut/riscv_cpu_inst/issue0_ooo_r` / `issue1_ooo_r` — 乱序发射标记
- `uut/riscv_cpu_inst/exec0_load` / `exec1_load` — load 执行
- `uut/riscv_cpu_inst/exec0_store` / `exec1_store` — store 执行
- `uut/riscv_cpu_inst/exec0_control` / `exec1_control` — 控制指令执行
- `uut/riscv_cpu_inst/exec0_redirect` / `exec1_redirect` — 重定向

ROB：

- `uut/riscv_cpu_inst/rob_head_r` / `rob_tail_r` — ROB 头尾指针
- `uut/riscv_cpu_inst/rob_count_r` — ROB 占用数
- `uut/riscv_cpu_inst/commit_width` — 提交宽度（0-4）

性能统计：

- `uut/riscv_cpu_inst/ooo_issue_count_r` — 乱序发射总次数
- `uut/riscv_cpu_inst/dispatch_count_r` — 累计分派指令数

## 11. test7 示例

test7 覆盖 RV32I 的核心功能：

- 算术和逻辑运算（add, sub, and, or, xor, sll, srl, sra, slt, sltu）
- 有符号和无符号比较
- byte/halfword/word load/store
- 符号扩展和零扩展
- JAL、JALR 和条件分支
- RAW 前递
- load-use 延迟
- 分支预测

最终检查值（通过仿真波形或 testbench 内的寄存器 dump 验证）：

| 寄存器 | 期望值 | 说明 |
|--------|--------|------|
| x1 | `0x87654321` | LUI 加载 |
| x2 | `0x04040404` | 字节 load 组合 |
| x3 | `0x04000000` | 字节 store/load |
| x30 | `0x00000118` | JAL 返回地址 |
| x31 | `0x00000140` | 程序末尾 |

## 12. 与原版五级流水线的对比

| 特性 | 五级顺序流水线（RISCV_CPU） | 本工程（Superscale） |
|------|:----------:|:-----------:|
| **发射宽度** | 1 条/周期 | 最多 2 条/周期 |
| **指令窗口** | 5 条（每级 1 条） | 64 条（32 ROB + 32 IQ） |
| **执行顺序** | 严格顺序 | 乱序发射，顺序提交 |
| **寄存器重命名** | 无 | RAT（32 项） |
| **假相关处理** | 无（流水线天然避免部分） | RAT 消除 WAW/WAR |
| **指令集** | RV32IM | RV32I（无 M 扩展） |
| **分支预测** | 32 项 BHT（学习型） | 静态前向 taken |
| **BRAM** | 1 个 TDP（指令+数据共享） | 2 个 TDP（1 指令+1 数据） |
| **代码行数** | ~696 行 | ~925 行 |
| **MDU** | 有（32 周期迭代） | 无 |

## 13. 当前限制

- 无 cache。
- 无 MMU。
- 无 CSR 完整实现。
- 无异常和中断系统。
- 无特权级。
- 无 misaligned access trap。
- 无 store-to-load 数据前递（仅阻塞）。
- 静态分支预测（无动态学习）。
- 条件分支预测方向后暂停前端（`branch_wait_r`）直到分支验证完成。
- IQ 发射选择为简单优先级扫描（非最老就绪优先）。
- 无 RV32M 乘除法。
- Store 的实际 BRAM 写入未在 commit 阶段执行（在执行阶段直接发出）。
- 地址空间低 1MB 映射到 128KB BRAM，存在 alias 问题。

## 14. 建议的后续优化

### 14.1 性能优化

1. **Store-to-load forwarding**：消除不必要的 store/load 阻塞。
2. **最老就绪优先（Oldest-First）选择**：减少老指令在 IQ 中的等待时间。
3. **动态分支预测**：BHT 或 Gshare，减少 `branch_wait_r` 的停顿。
4. **RV32M 乘除法**：DSP48 单周期乘法器 + 流水除法器。
5. **Load/Store 队列**：更精确的内存依赖检测。
6. **更大的 ROB/IQ**：探索 64/128 项配置的 IPC 收益。
7. **寄存器堆物理扩展**：支持更多飞行中指令的物理寄存器。

### 14.2 架构实验

1. **issue 优先级策略对比**：Oldest-First vs 优先级扫描 vs 位置轮转。
2. **分支预测对比**：静态 vs BHT vs Gshare vs 锦标赛。
3. **ROB 大小灵敏度**：8/16/32/64 项对 IPC 的影响。
4. **取指宽度扩展**：4 发射需要的 BRAM 架构变化。

## 15. 阅读代码的推荐顺序

第一次接触本工程时建议按以下顺序：

1. 阅读本 README 第 3-5 节（架构全景 + 核心数据结构 + 流水线阶段）。
2. 阅读 `riscv_cpu.v` line 29-55（参数定义、localparam、数据结构定义）。
3. 阅读 `riscv_cpu.v` line 128-250（内联函数：立即数生成、ALU 控制、ALU 执行、分支判定、load 扩展、store 掩码）。
4. 阅读 `riscv_cpu.v` line 392-418（`get_src` task — 理解 RAT 查询）。
5. 阅读 `riscv_cpu.v` line 421-460（`fill_iq` task — 理解 IQ 填充）。
6. 阅读 `riscv_cpu.v` line 484-579（Dispatch 逻辑 — 分派条件、slot 间前递、Fast Path）。
7. 阅读 `riscv_cpu.v` line 607-633（Issue 逻辑 — IQ 扫描和选择）。
8. 阅读 `riscv_cpu.v` line 637-668（Execute 逻辑 — 双路 ALU 和分支判定）。
9. 阅读 `riscv_cpu.v` line 590-605（Commit 逻辑 — 顺序提交）。
10. 阅读 `riscv_cpu.v` line 698-924（主时序 always 块）。
11. 阅读 `riscv_mcu_tdpram_top.v`（顶层 BRAM 连接）。
12. 阅读 `riscv_mcu_top_tb.v`（testbench 和性能统计）。

## 16. 与原版五级流水线版的代码差异关键点

如果要对比学习两个版本，以下是最关键的区别：

### 16.1 `riscv_cpu.v`

| 原版特性 | Superscale 替代 |
|----------|----------------|
| `if_id_valid, id_ex_valid, ex_mem_valid, mem_wb_valid` | `rob_valid, rob_done, iq_valid, iq_issued` |
| 前递 MUX (`FWD_EX_MEM, FWD_MEM_WB`) | `get_src` task + RAT 查询 |
| `load_use_stall` | `!src1_ready \|\| !src2_ready` 自然阻塞 |
| `id_predict_fire` + `ex_flush` | `exec_redirect` + ROB 刷新 |
| `mdu_stall` | 无（无 MDU） |
| `fetch_buf_valid` | 无（分派阶段缓冲替代了 fetch buffer） |

### 16.2 `riscv_mcu_tdpram_top.v`

| 原版 | Superscale |
|------|------------|
| 1 个 TDP BRAM：Port A 取指，Port B 数据 | 2 个 TDP BRAM：inst_bram（双取指口）+ data_bram（双数据口） |
| `inst_bram_addr`（1 个） | `inst_bram_addr0, inst_bram_addr1` |
| `data_bram_*`（1 组） | `data0_bram_*, data1_bram_*`（2 组） |

### 16.3 新增模块

Superscale 版本的 `riscv_cpu.v` 中所有译码/执行逻辑都**内联为 function**，不再依赖独立的 `riscv_inst_decode`、`riscv_imm_gen`、`riscv_alu_decode`、`riscv_mdu` 等子模块（但这些文件仍保留在工程中，部分被顶层例化，部分为历史遗留）。

## 17. 提交问题时请附带的信息

- Vivado 版本。
- 使用的 COE 文件（test7 或其他）。
- 仿真超时时的 PC 值和周期数。
- `dispatch_count_r` 和 `ooo_issue_count_r` 的值。
- 关键信号波形截图（dispatch_width / issue0 / issue1 / commit_width）。
- ROB 头尾指针和计数。
- 是否重新生成过 IP output products。

---

当前主线目标是：在保持 test7 功能正确的前提下，探索超标量乱序架构的 FPGA 实现，并通过 OoO 发射计数和 IPC 等指标评估乱序执行的有效性。
