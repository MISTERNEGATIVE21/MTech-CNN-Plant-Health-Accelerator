#=============================================================================
# CNN Accelerator - SDC Timing Constraints
# Technology: Generic 180nm CMOS
# Purpose: Define clocks, I/O delays, loads, and timing exceptions
#=============================================================================

# ---------------------------------------------------------------------------
# Clock Definitions
# ---------------------------------------------------------------------------

# Main system clock - 100 MHz (10 ns period)
# Waveform: rising at 0ns, falling at 5ns (50% duty cycle)
create_clock -name "clk" \
             -period 10.000 \
             -waveform {0.000 5.000} \
             [get_ports clk]

# Generated clock from PLL (if applicable) - 2x frequency
create_generated_clock -name "clk_2x" \
                       -source [get_ports clk] \
                       -multiply_by 2 \
                       -master_clock clk \
                       [get_pins pll_inst/clk_out]

# ---------------------------------------------------------------------------
# Clock Uncertainty (accounts for jitter, skew, and margin)
# ---------------------------------------------------------------------------

# Setup uncertainty: clock skew + jitter + setup margin
set_clock_uncertainty -setup 0.300 [get_clocks clk]
set_clock_uncertainty -hold  0.100 [get_clocks clk]

# Generated clock uncertainty
set_clock_uncertainty -setup 0.200 [get_clocks clk_2x]
set_clock_uncertainty -hold  0.080 [get_clocks clk_2x]

# ---------------------------------------------------------------------------
# Clock Latency
# ---------------------------------------------------------------------------

# Source latency (from PLL to clock port)
set_clock_latency -source -max 0.500 [get_clocks clk]
set_clock_latency -source -min 0.300 [get_clocks clk]

# Network latency (from clock port to flip-flops, pre-CTS estimate)
set_clock_latency -max 1.000 [get_clocks clk]
set_clock_latency -min 0.800 [get_clocks clk]

# ---------------------------------------------------------------------------
# Clock Transition (slew)
# ---------------------------------------------------------------------------

set_clock_transition -max 0.200 [get_clocks clk]
set_clock_transition -min 0.050 [get_clocks clk]

# ---------------------------------------------------------------------------
# Input Delays
# ---------------------------------------------------------------------------

# Primary data inputs - 20% of clock period
set_input_delay -max 2.000 -clock clk [get_ports data_in*]
set_input_delay -min 0.500 -clock clk [get_ports data_in*]

# Configuration inputs - more relaxed
set_input_delay -max 3.000 -clock clk [get_ports cfg_*]
set_input_delay -min 0.500 -clock clk [get_ports cfg_*]

# DMA interface inputs
set_input_delay -max 2.000 -clock clk [get_ports dma_*]
set_input_delay -min 0.500 -clock clk [get_ports dma_*]

# Address inputs
set_input_delay -max 2.000 -clock clk [get_ports addr_*]
set_input_delay -min 0.500 -clock clk [get_ports addr_*]

# ---------------------------------------------------------------------------
# Output Delays
# ---------------------------------------------------------------------------

# Primary data outputs - 20% of clock period
set_output_delay -max 2.000 -clock clk [get_ports data_out*]
set_output_delay -min 0.500 -clock clk [get_ports data_out*]

# DMA interface outputs
set_output_delay -max 2.000 -clock clk [get_ports dma_*_o*]
set_output_delay -min 0.500 -clock clk [get_ports dma_*_o*]

# Status/interrupt outputs - more relaxed
set_output_delay -max 3.000 -clock clk [get_ports status_*]
set_output_delay -min 0.500 -clock clk [get_ports status_*]

set_output_delay -max 3.000 -clock clk [get_ports irq*]
set_output_delay -min 0.500 -clock clk [get_ports irq*]

# ---------------------------------------------------------------------------
# Load Capacitance
# ---------------------------------------------------------------------------

# Typical output load for 180nm process
set_load 0.050 [get_ports data_out*]
set_load 0.050 [get_ports dma_*_o*]
set_load 0.030 [get_ports status_*]
set_load 0.030 [get_ports irq*]

# Internal net load estimation
set_load 0.020 [all_inputs]

# ---------------------------------------------------------------------------
# Driving Cell
# ---------------------------------------------------------------------------

# Typical input driving cell for 180nm
set_driving_cell -lib_cell INVX1 [get_ports data_in*]
set_driving_cell -lib_cell INVX1 [get_ports cfg_*]
set_driving_cell -lib_cell INVX2 [get_ports dma_*]
set_driving_cell -lib_cell INVX1 [get_ports addr_*]

# Reset driven by stronger buffer
set_driving_cell -lib_cell BUFX4 [get_ports rst_n]

# ---------------------------------------------------------------------------
# Wire Load Model
# ---------------------------------------------------------------------------

# Use enclosed wire load model for 180nm
# Adjust model name based on actual library
set_wire_load_model -name "tsmc18_wl10" -library tsmc18_typical [current_design]
set_wire_load_mode enclosed

# ---------------------------------------------------------------------------
# False Paths
# ---------------------------------------------------------------------------

# Reset is asynchronous - no timing check needed
set_false_path -from [get_ports rst_n]

# JTAG test access port - not in functional path
set_false_path -from [get_ports tck]
set_false_path -from [get_ports tms]
set_false_path -from [get_ports tdi]
set_false_path -to   [get_ports tdo]

# Test mode select
set_false_path -from [get_ports test_mode]

# Configuration register writes (static, not timed)
set_false_path -from [get_ports cfg_wen]
set_false_path -from [get_ports cfg_wdata*]

# ---------------------------------------------------------------------------
# Multicycle Paths
# ---------------------------------------------------------------------------

# Weight memory access takes 2 cycles
set_multicycle_path -setup 2 -from [get_cells weight_mem_*] -to [get_cells conv_engine_*]
set_multicycle_path -hold  1 -from [get_cells weight_mem_*] -to [get_cells conv_engine_*]

# Output buffer write-back can take 3 cycles
set_multicycle_path -setup 3 -from [get_cells output_buffer_*] -to [get_cells dma_if_*]
set_multicycle_path -hold  1 -from [get_cells output_buffer_*] -to [get_cells dma_if_*]

# Pooling accumulator path - 2 cycle accumulation
set_multicycle_path -setup 2 -from [get_cells pooling_*/*acc_reg*] -to [get_cells pooling_*/*out_reg*]
set_multicycle_path -hold  1 -from [get_cells pooling_*/*acc_reg*] -to [get_cells pooling_*/*out_reg*]

# ---------------------------------------------------------------------------
# Path Groups (for better optimization focus)
# ---------------------------------------------------------------------------

# Separate critical paths into groups for targeted optimization
group_path -name "clk_data_path"    -from [get_ports data_in*]  -to [get_ports data_out*]
group_path -name "clk_mac_path"     -from [get_cells mac_array_*] -to [get_cells mac_array_*]
group_path -name "clk_ctrl_path"    -from [get_cells ctrl_unit_*] -to [get_cells ctrl_unit_*]
group_path -name "clk_mem_path"     -from [get_cells weight_mem_*] -to [get_cells conv_engine_*]

# ---------------------------------------------------------------------------
# Area Constraints
# ---------------------------------------------------------------------------

# Target maximum area (0 = no limit, but we set a target)
set_max_area 500000

# ---------------------------------------------------------------------------
# Power Optimization Constraints
# ---------------------------------------------------------------------------

# Enable clock gating for power reduction
set_auto_clock_gating_on true

# ---------------------------------------------------------------------------
# Design Rule Constraints
# ---------------------------------------------------------------------------

# Maximum fanout
set_max_fanout 16 [current_design]

# Maximum transition time
set_max_transition 0.500 [current_design]

# Maximum capacitance
set_max_capacitance 0.150 [current_design]

# ---------------------------------------------------------------------------
# Optimization Directives
# ---------------------------------------------------------------------------

# Critical range for timing optimization
set_critical_range 0.500 [current_design]

# ---------------------------------------------------------------------------
# End of SDC Constraints
# ---------------------------------------------------------------------------
