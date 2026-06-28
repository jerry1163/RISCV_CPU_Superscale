set proj "C:/fpga/RISCV_FPGA_TrueDualPort_Superscale/RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.xpr"
set new_part "xc7k325tffg900-2"

open_project $proj

set_property part $new_part [current_project]

set kc705_boards [get_board_parts -quiet xilinx.com:kc705:*]
if {[llength $kc705_boards] > 0} {
    set_property board_part [lindex $kc705_boards 0] [current_project]
    puts "CODEX_BOARD_PART=[get_property board_part [current_project]]"
} else {
    puts "CODEX_BOARD_PART=not_found_using_device_only"
}

foreach r [get_runs] {
    if {[catch {set_property PART $new_part $r} msg]} {
        puts "CODEX_RUN_PART_SKIP=[get_property NAME $r] $msg"
    }
}

puts "CODEX_PROJECT_PART=[get_property part [current_project]]"
close_project
exit 0

