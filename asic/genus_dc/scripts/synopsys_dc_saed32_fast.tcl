#============================================================================
# Synopsys Design Compiler (DC) Synthesis Run Script - SAED 32nm Fast Corner
#============================================================================

# 1. Setup search paths and cell libraries
set pdk_lib_dir [expr {[info exists ::env(PDK_LIB_DIR)] ? $::env(PDK_LIB_DIR) : "./tech_libs"}]
set search_path [concat $search_path "." "../../rtl/industrial_rolled" $pdk_lib_dir]
set target_library "saed32rvt_ff1p16v125c.db"
set link_library   [concat "*" $target_library]

# 2. Read design source files
define_design_lib WORK -path ./work
analyze -format verilog { \
    ../../rtl/industrial_rolled/cnn_top_industrial.v \
    ../../rtl/industrial_rolled/cnn_memories.v \
    ../../rtl/industrial_rolled/fc1_weight_rom_industrial.v \
}

# 3. Elaborate design
elaborate cnn_top_industrial
current_design cnn_top_industrial

# 5. Link & check design integrity
link
check_design

# 6. Apply timing constraints (50 MHz clock speed)
create_clock -name clk -period 20.0 [get_ports clk]
set_input_delay 5.0 -clock clk [remove_from_collection [all_inputs] clk]
set_output_delay 5.0 -clock clk [all_outputs]
set_load 0.05 [all_outputs]

# 7. Synthesize design (Compile with optimization)
compile_ultra -no_autoungroup

# 8. Write synthesized netlist and timing views
sh mkdir -p netlist_dc_fast
write -format verilog -hierarchy -output netlist_dc_fast/cnn_top_industrial_netlist.v
write_sdc netlist_dc_fast/cnn_top_industrial.sdc
write_sdf netlist_dc_fast/cnn_top_industrial.sdf

# 9. Generate reports
sh mkdir -p reports_dc_fast
report_area > reports_dc_fast/synthesis_area.rpt
report_timing > reports_dc_fast/synthesis_timing.rpt
report_power > reports_dc_fast/synthesis_power.rpt
report_constraint -all_violators > reports_dc_fast/synthesis_violators.rpt

echo "Design Compiler SAED32 Fast Corner synthesis completed successfully!"
exit
