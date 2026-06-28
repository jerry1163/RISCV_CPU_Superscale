open_project C:/fpga/RISCV_FPGA_TrueDualPort_Superscale/RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.xpr
set_property strategy Flow_RuntimeOptimized [get_runs impl_1]
reset_run impl_1
launch_runs impl_1 -to_step route_design -jobs 2
wait_on_run impl_1
set status [get_property STATUS [get_runs impl_1]]
puts "CODEX_IMPL_STATUS=$status"
if {[string first "Complete" $status] < 0} {
  puts "CODEX_IMPL_FAILED"
  exit 1
}
open_run impl_1
report_timing_summary -file C:/fpga/RISCV_FPGA_TrueDualPort_Superscale/RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.runs/impl_1/codex_route_timing_summary.rpt -delay_type max -max_paths 20 -report_unconstrained
report_utilization -hierarchical -file C:/fpga/RISCV_FPGA_TrueDualPort_Superscale/RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.runs/impl_1/codex_route_util_hier.rpt
report_route_status -file C:/fpga/RISCV_FPGA_TrueDualPort_Superscale/RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.runs/impl_1/codex_route_status.rpt
exit 0
