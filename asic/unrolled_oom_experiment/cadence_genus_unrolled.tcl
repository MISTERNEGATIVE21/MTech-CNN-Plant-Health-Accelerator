#============================================================================
# Cadence Genus Synthesis Run Script - Unrolled Behavioral CNN Model
#============================================================================

# 1. Setup cell library search paths
set pdk_lib_dir [expr {[info exists ::env(PDK_LIB_DIR)] ? $::env(PDK_LIB_DIR) : "./tech_libs"}]
set_db init_lib_search_path [list . ../../rtl/behavioral_unrolled $pdk_lib_dir]
set_db library { SAED_32rvt_tt0p78vn40c.lib }
set_db hdl_max_memory_address_range 524288
set_db hdl_max_loop_limit 65536

# Optimize for compile speed on massive design
set_db syn_generic_effort low
set_db syn_map_effort low
set_db syn_opt_effort low

# 2. Read HDL design files
read_hdl -language sv { \
    ../../rtl/behavioral_unrolled/cnn_top_vl.v \
}

# 3. Elaborate design hierarchy
elaborate cnn_top_vl
init_design

# 4. Apply timing constraints (50 MHz clock speed)
create_clock -name clk -period 20.0 [get_ports clk]
set_input_delay 5.0 -clock clk [remove_from_collection [all_inputs] clk]
set_output_delay 5.0 -clock clk [all_outputs]
set_load 0.05 [all_outputs]

# 5. Synthesize design (Genus multi-stage synthesis - low effort)
syn_generic
syn_map
syn_opt

# 6. Export synthesized netlist and constraints
sh mkdir -p netlist_genus_unrolled
write_hdl > netlist_genus_unrolled/cnn_top_unrolled_netlist.v
write_sdc > netlist_genus_unrolled/cnn_top_unrolled.sdc
write_sdf > netlist_genus_unrolled/cnn_top_unrolled.sdf

# 7. Generate reports
sh mkdir -p reports_genus_unrolled
report_area > reports_genus_unrolled/synthesis_area.rpt
report_timing > reports_genus_unrolled/synthesis_timing.rpt
report_power > reports_genus_unrolled/synthesis_power.rpt
report_gates > reports_genus_unrolled/synthesis_gates.rpt

echo "Cadence Genus Unrolled CNN synthesis completed successfully!"
exit
