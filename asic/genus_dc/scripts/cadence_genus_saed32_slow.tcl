#============================================================================
# Cadence Genus Synthesis Run Script - SAED 32nm Slow Corner
#============================================================================

# 1. Setup cell library search paths
set pdk_lib_dir [expr {[info exists ::env(PDK_LIB_DIR)] ? $::env(PDK_LIB_DIR) : "./tech_libs"}]
set_db init_lib_search_path [list . ../../rtl/industrial_rolled $pdk_lib_dir]
set_db library { saed32rvt_ss0p7vn40c.lib }
set_db hdl_max_memory_address_range 524288

# 2. Read HDL design files
read_hdl -language sv { \
    ../../rtl/industrial_rolled/cnn_top_industrial.v \
    ../../rtl/industrial_rolled/cnn_memories.v \
    ../../rtl/industrial_rolled/fc1_weight_rom_industrial.v \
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
sh mkdir -p netlist_genus_slow
write_hdl > netlist_genus_slow/cnn_top_industrial_netlist.v
write_sdc > netlist_genus_slow/cnn_top_industrial.sdc
write_sdf > netlist_genus_slow/cnn_top_industrial.sdf

# 7. Generate reports
sh mkdir -p reports_genus_slow
report_area > reports_genus_slow/synthesis_area.rpt
report_timing > reports_genus_slow/synthesis_timing.rpt
report_power > reports_genus_slow/synthesis_power.rpt
report_gates > reports_genus_slow/synthesis_gates.rpt

echo "Cadence Genus SAED32 Slow Corner synthesis completed successfully!"
exit
