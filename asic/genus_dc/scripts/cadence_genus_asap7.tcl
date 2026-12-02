#============================================================================
# Cadence Genus Synthesis Run Script - ASAP7 7nm Typical Corner
#============================================================================

# 1. Setup cell library search paths
set pdk_lib_dir [expr {[info exists ::env(PDK_LIB_DIR)] ? $::env(PDK_LIB_DIR) : "./tech_libs"}]
set_db init_lib_search_path [list . ../../rtl/industrial_rolled $pdk_lib_dir]
set_db library { \
    asap7sc7p5t_SEQ_RVT_TT_ccs_201020.lib \
    asap7sc7p5t_AO_RVT_TT_ccs_201020.lib \
    asap7sc7p5t_OA_RVT_TT_ccs_201020.lib \
    asap7sc7p5t_INVBUF_RVT_TT_ccs_201020.lib \
    asap7sc7p5t_SIMPLE_RVT_TT_ccs_201020.lib \
}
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

# 4. Apply timing constraints (50 MHz clock speed = 20000 ps)
create_clock -name clk -period 20000.0 [get_ports clk]
set_input_delay 5000.0 -clock clk [remove_from_collection [all_inputs] clk]
set_output_delay 5000.0 -clock clk [all_outputs]
set_load 0.05 [all_outputs]

# 5. Synthesize design (Genus multi-stage synthesis)
syn_generic
syn_map
syn_opt

# 6. Export synthesized netlist and constraints
sh mkdir -p netlist_genus_asap7
write_hdl > netlist_genus_asap7/cnn_top_industrial_netlist.v
write_sdc > netlist_genus_asap7/cnn_top_industrial.sdc
write_sdf > netlist_genus_asap7/cnn_top_industrial.sdf

# 7. Generate reports
sh mkdir -p reports_genus_asap7
report_area > reports_genus_asap7/synthesis_area.rpt
report_timing > reports_genus_asap7/synthesis_timing.rpt
report_power > reports_genus_asap7/synthesis_power.rpt
report_gates > reports_genus_asap7/synthesis_gates.rpt

echo "Cadence Genus ASAP7 7nm typical corner synthesis completed successfully!"
exit
