set proj "C:/fpga/RISCV_FPGA_TrueDualPort_Superscale/RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.xpr"
set new_part "xc7k325tffg900-2"

open_project $proj
set_property part $new_part [current_project]

set ips [get_ips]
puts "CODEX_IP_COUNT=[llength $ips]"
report_ip_status -file C:/fpga/RISCV_FPGA_TrueDualPort_Superscale/RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.runs/codex_ip_status_before_kc705.rpt

if {[llength $ips] > 0} {
    if {[catch {upgrade_ip $ips} msg]} {
        puts "CODEX_UPGRADE_IP_WARN=$msg"
    }

    foreach ip $ips {
        puts "CODEX_REGEN_IP=$ip"
        if {[catch {reset_target all $ip} msg]} {
            puts "CODEX_RESET_TARGET_WARN=$ip $msg"
        }
        if {[catch {generate_target all $ip} msg]} {
            puts "CODEX_GENERATE_TARGET_WARN=$ip $msg"
        }
    }

    if {[catch {export_ip_user_files -of_objects $ips -no_script -sync -force -quiet} msg]} {
        puts "CODEX_EXPORT_IP_WARN=$msg"
    }
}

report_ip_status -file C:/fpga/RISCV_FPGA_TrueDualPort_Superscale/RISCV_FPGA_TrueDualPort_Example/RISCV_FPGA.runs/codex_ip_status_after_kc705.rpt
puts "CODEX_PROJECT_PART=[get_property part [current_project]]"
close_project
exit 0
