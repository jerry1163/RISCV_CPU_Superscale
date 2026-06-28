open_project C:/fpga/RISCV_FPGA_TrueDualPort_Superscale/RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.xpr
set_property strategy Flow_RuntimeOptimized [get_runs synth_1]
set_property STEPS.SYNTH_DESIGN.ARGS.RESOURCE_SHARING off [get_runs synth_1]
set_property STEPS.SYNTH_DESIGN.ARGS.FLATTEN_HIERARCHY none [get_runs synth_1]
reset_run synth_1
launch_runs synth_1 -jobs 2
wait_on_run synth_1
set status [get_property STATUS [get_runs synth_1]]
puts "CODEX_SYNTH_STATUS=$status"
if {[string first "Complete" $status] < 0} { exit 1 }
exit 0
