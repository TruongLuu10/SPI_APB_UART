# ============================================================
# APB_UART - LibreLane timing constraints
# Top module : tt_um_hust_apb_uart
# Clock port : clk
# Target     : 25 MHz (40 ns)
# ============================================================

# Main system clock
create_clock -name pclk -period 40.000 [get_ports clk]

# Basic clock margin for STA
set_clock_uncertainty -setup 0.500 [get_clocks pclk]
set_clock_uncertainty -hold  0.100 [get_clocks pclk]

# All synchronous inputs except clock and asynchronous reset
set data_inputs {}
foreach port [all_inputs] {
    if {[get_full_name $port] ni {clk rst_n}} {
        lappend data_inputs $port
    }
}

# External input timing budget
set_input_delay -clock pclk -max 4.000 $data_inputs
set_input_delay -clock pclk -min 0.000 $data_inputs

# External output timing budget
set_output_delay -clock pclk -max 4.000 [all_outputs]
set_output_delay -clock pclk -min 0.000 [all_outputs]

# rst_n is an asynchronous reset, not a normal synchronous data input
set_false_path -from [get_ports rst_n]
