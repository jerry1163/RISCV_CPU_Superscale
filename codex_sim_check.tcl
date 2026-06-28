open_project C:/fpga/RISCV_FPGA_TrueDualPort_Superscale/RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.xpr
set_property top riscv_mcu_top_tb [get_filesets sim_1]
update_compile_order -fileset sim_1
launch_simulation -simset sim_1 -mode behavioral
run 2000ns
close_sim
exit 0