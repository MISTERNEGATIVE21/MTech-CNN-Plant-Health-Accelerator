# SDC constraints for CNN ASIC accelerator
# Clock: 50 MHz (20ns period)
create_clock [get_ports clk] -name clk -period 20.0

# Reset is asynchronous
set_false_path -from [get_ports rst_n]

# Input delay
set_input_delay 5.0 -clock clk [get_ports start]

# Output delay  
set_output_delay 5.0 -clock clk [get_ports done]
set_output_delay 5.0 -clock clk [get_ports class_out]
set_output_delay 5.0 -clock clk [get_ports score_0]
set_output_delay 5.0 -clock clk [get_ports score_1]

# Load
set_load 0.01 [get_ports done]
set_load 0.01 [get_ports class_out]

# Driving cell
# set_driving_cell -lib_cell sky130_fd_sc_hd__inv_1 [get_ports start]
# set_driving_cell -lib_cell sky130_fd_sc_hd__inv_1 [get_ports rst_n]
