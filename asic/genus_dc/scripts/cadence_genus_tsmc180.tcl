#============================================================================
# Cadence Genus Synthesis Run Script - TSMC 180nm Typical Corner
#============================================================================

# 1. Setup cell library search paths
set_db init_lib_search_path { . ./rtl /home/mt24mvd18/cnn_synthesis_rolled/tsmc180_lib/TSMCHOME/digital/Front_End/timing_power_noise/NLDM/tcb018gbwp7t_270a }
set_db library { tcb018gbwp7ttc.lib }
set_db hdl_max_memory_address_range 524288

# 2. Read HDL design files
read_hdl -language sv { \
    rtl/cnn_top_industrial.v \
    rtl/cnn_memories.v \
    rtl/fc1_weight_rom_industrial.v \
}

# 3. Elaborate design hierarchy
elaborate cnn_top_industrial
init_design

# 4. Apply timing constraints (50 MHz clock speed)
create_clock -name clk -period 20.0 [get_ports clk]
set_input_delay 5.0 -clock clk [remove_from_collection [all_inputs] clk]
set_output_delay 5.0 -clock clk [all_outputs]
set_load 0.05 [all_outputs]

# 5. Synthesize design (Genus multi-stage synthesis)
syn_generic
syn_map
syn_opt

# 6. Export synthesized netlist and constraints
sh mkdir -p netlist_genus_tsmc180
write_hdl > netlist_genus_tsmc180/cnn_top_industrial_netlist.v
write_sdc > netlist_genus_tsmc180/cnn_top_industrial.sdc
write_sdf > netlist_genus_tsmc180/cnn_top_industrial.sdf

# 7. Generate reports
sh mkdir -p reports_genus_tsmc180
report_area > reports_genus_tsmc180/synthesis_area.rpt
report_timing > reports_genus_tsmc180/synthesis_timing.rpt
report_power > reports_genus_tsmc180/synthesis_power.rpt
report_gates > reports_genus_tsmc180/synthesis_gates.rpt

echo "Cadence Genus TSMC 180nm typical corner synthesis completed successfully!"
exit
