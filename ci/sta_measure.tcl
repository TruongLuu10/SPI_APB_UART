# Loaded after the matching Liberty/netlists/SPEF have been read.
# Required variable: out. Units are checked in the log; SKY130 uses ns/pF.
proc apply_period {period} {
    create_clock -name pclk -period $period [get_ports clk]
    set_clock_uncertainty -setup 0.5 [get_clocks pclk]
    set_clock_uncertainty -hold 0.1 [get_clocks pclk]
    set_propagated_clock [get_clocks pclk]
    set din {}
    foreach port [all_inputs] {
        if {[get_full_name $port] ni {clk rst_n}} {lappend din $port}
    }
    set_input_delay -clock pclk -min 0 $din
    set_input_delay -clock pclk -max 4 $din
    set_output_delay -clock pclk -min 0 [all_outputs]
    set_output_delay -clock pclk -max 4 [all_outputs]
}
apply_period 40.0
set_false_path -from [get_ports rst_n]
report_units
check_setup -verbose > $out/check_setup.rpt
report_parasitic_annotation -report_unannotated > $out/parasitics.rpt
set_power_activity -global -activity 0.1 -duty 0.5
report_power -digits 8 > $out/power_25MHz.rpt
report_checks -path_delay max -group_path_count 10 -fields {slew cap input_pins fanout} -digits 6 > $out/setup_25MHz.rpt
report_checks -path_delay min -group_path_count 10 -fields {slew cap input_pins fanout} -digits 6 > $out/hold_25MHz.rpt
report_check_types -max_slew -max_capacitance -max_fanout -digits 6 > $out/drv_25MHz.rpt
report_clock_min_period -include_port_paths > $out/min_period_with_io.rpt
report_clock_min_period > $out/min_period_register_paths.rpt
set f [open $out/summary.txt w]
puts $f "setup_25MHz_ns=[worst_slack -max]"
puts $f "hold_25MHz_ns=[worst_slack -min]"
puts $f "sta_version=[sta::version]"
if {[worst_slack -max] < 0} {error "25 MHz setup failed"}
if {[worst_slack -min] < 0} {error "25 MHz hold failed"}
set lo 0.1
set hi 40.0
set trace [open $out/period_search.tsv w]
puts $trace "period_ns\tsetup_ws_ns\thold_ws_ns"
for {set i 0} {$i < 16} {incr i} {
    set mid [expr {($lo+$hi)/2.0}]
    apply_period $mid
    set slack [worst_slack -max]
    puts $trace "$mid\t$slack\t[worst_slack -min]"
    if {$slack >= 0} {set hi $mid} else {set lo $mid}
}
close $trace
apply_period $hi
puts $f "setup_limit_period_ns=$hi"
puts $f "setup_limit_MHz=[expr {1000.0/$hi}]"
puts $f "setup_limit_ws_ns=[worst_slack -max]"
puts $f "setup_limit_hold_ws_ns=[worst_slack -min]"
report_checks -path_delay max -group_path_count 5 -fields {slew cap input_pins fanout} -digits 6 > $out/setup_limit.rpt
report_checks -path_delay min -group_path_count 5 -fields {slew cap input_pins fanout} -digits 6 > $out/hold_at_setup_limit.rpt
report_check_types -min_pulse_width -min_period -digits 6 > $out/pulse_at_setup_limit.rpt
close $f
puts "PPA_COMPLETE $out"
exit
