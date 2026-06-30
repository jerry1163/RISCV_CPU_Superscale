open_project C:/fpga/RISCV_FPGA_TrueDualPort_Superscale/RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.xpr
open_run synth_1
file mkdir C:/fpga/RISCV_FPGA_TrueDualPort_Superscale/RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.runs/impl_1
set clk [get_clocks clk_cpu_clk_wiz_sys]
if {[llength $clk] == 0} {
  puts "CODEX_69NS_PERF_NO_CLOCK"
  exit 1
}
set_clock_uncertainty -setup 3.100 $clk
puts "CODEX_69NS_PERF_SETUP_UNCERTAINTY=3.100"
opt_design -directive Explore
place_design -directive Explore
phys_opt_design -directive Explore
route_design -directive Explore
phys_opt_design -directive Explore
report_timing_summary -file C:/fpga/RISCV_FPGA_TrueDualPort_Superscale/RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.runs/impl_1/codex_route_timing_69ns_perf.rpt -delay_type max -max_paths 20 -report_unconstrained
report_utilization -hierarchical -file C:/fpga/RISCV_FPGA_TrueDualPort_Superscale/RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.runs/impl_1/codex_route_util_69ns_perf.rpt
exit 0