#============================================================================
# Cadence Genus Synthesis Run Script - Nangate 45nm
#============================================================================

# 1. Setup cell library search paths
set_db init_lib_search_path { . ./rtl }
set_db library { /data/Cadence/FOUNDRY/digital/45nm/NangateOpenCellLibrary_v1.00_20080225/liberty/FreePDK45_lib_v1.0_typical.lib }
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
sh mkdir -p netlist_genus_nangate45
write_hdl > netlist_genus_nangate45/cnn_top_industrial_netlist.v
write_sdc > netlist_genus_nangate45/cnn_top_industrial.sdc
write_sdf > netlist_genus_nangate45/cnn_top_industrial.sdf

# 7. Generate reports
sh mkdir -p reports_genus_nangate45
report_area > reports_genus_nangate45/synthesis_area.rpt
report_timing > reports_genus_nangate45/synthesis_timing.rpt
report_power > reports_genus_nangate45/synthesis_power.rpt
report_gates > reports_genus_nangate45/synthesis_gates.rpt

echo "Cadence Genus Nangate45 synthesis run completed successfully!"
exit
