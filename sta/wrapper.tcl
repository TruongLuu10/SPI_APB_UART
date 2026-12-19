# Run from repository root with PDK_ROOT pointing to the parent of sky130A.
set top tt_um_hust_apb_uart
set pvt $::env(PVT)
set rc $::env(RC)
set final layout/final
if {[info exists ::env(FINAL_DIR)]} {set final $::env(FINAL_DIR)}
read_liberty $::env(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__$pvt.lib
read_verilog $final/nl/$top.nl.v
link_design $top
read_spef $final/spef/$rc/$top.$rc.spef
read_sdc sta/constraints/tt_wrapper.sdc
set_propagated_clock [get_clocks clk]
set_power_activity -global -activity 0.1 -duty 0.5
report_checks -path_delay max -digits 5
report_checks -path_delay min -digits 5
report_check_types -max_slew -max_capacitance -max_fanout -violators
report_power -digits 8
puts "WRAPPER $pvt $rc setup_ns=[worst_slack -max] hold_ns=[worst_slack -min]"
exit
