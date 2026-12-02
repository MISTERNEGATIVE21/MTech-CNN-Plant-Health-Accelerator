#=============================================================================
# Auto-Generated Vivado TCL Script for CNN Plant Health Detector
# Board: Zybo Z10 (xc7z010-1clg400c)
# Generated: 2026-04-17T20:50:35.691553
#=============================================================================

# Project settings
set project_name    "cnn_plant_health"
set part_name       "xc7z010-1clg400c"
set top_module      "cnn_zybo_z10_top"
set script_dir      [file dirname [file normalize [info script]]]
set fpga_dir        [file normalize [file join $script_dir ".."]]
set repo_root       [file normalize [file join $fpga_dir ".."]]
set build_dir       [file join $fpga_dir "build"]

# Create project
create_project $project_name $build_dir/vivado_project -part $part_name -force

# Set project properties
set_property target_language Verilog [current_project]
set_property simulator_language Verilog [current_project]
set_property default_lib work [current_project]

# Add RTL source files
add_files [list \
    [file join $fpga_dir rtl cnn_zybo_z10_top.v] \
    [file join $fpga_dir rtl cnn_fpga_top.v] \
    [file join $repo_root rtl behavioral_unrolled cnn_top_vl.v] \
] -force

# Add constraint files
add_files -fileset constrs_1 [list \
    [file join $fpga_dir constraints zybo_z10.xdc] \
] -force

# Add memory initialization files
set mem_dir [file join $repo_root sim weights mem]
add_files [list \
    [file join $mem_dir conv1_weights.mem] \
    [file join $mem_dir conv1_biases.mem] \
    [file join $mem_dir conv2_weights.mem] \
    [file join $mem_dir conv2_biases.mem] \
    [file join $mem_dir fc1_weights.mem] \
    [file join $mem_dir fc1_biases.mem] \
    [file join $mem_dir fc2_weights.mem] \
    [file join $mem_dir fc2_biases.mem] \
    [file join $mem_dir sigmoid_lut.mem] \
] -force

# Set top module
set_property top $top_module [current_fileset]

# Update compile order
update_compile_order -fileset sources_1

# Set synthesis strategy
set_property strategy "Vivado Synthesis Defaults" [get_runs synth_1]
set_property steps.synth_design.args.directive "Default" [get_runs synth_1]
set_property steps.synth_design.args.fanout_limit 400 [get_runs synth_1]
set_property steps.synth_design.args.keep_equivalent_registers "1" [get_runs synth_1]

# Set implementation strategy
set_property strategy "Performance_Explore" [get_runs impl_1]

# Run synthesis
puts "\n===================================================================="
puts "  RUNNING SYNTHESIS..."
puts "===================================================================="
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1

if {[get_property STATUS [get_runs synth_1]] != "synth_design Complete!"} {
    puts "ERROR: Synthesis failed!"
    exit 1
}
puts "Synthesis complete."

# Run implementation
puts "\n===================================================================="
puts "  RUNNING IMPLEMENTATION..."
puts "===================================================================="
launch_runs impl_1 -jobs 4
wait_on_run impl_1

if {[get_property STATUS [get_runs impl_1]] != "route_design Complete!"} {
    puts "ERROR: Implementation failed!"
    exit 1
}
puts "Implementation complete."

# Generate bitstream
puts "\n===================================================================="
puts "  GENERATING BITSTREAM..."
puts "===================================================================="
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1

if {[get_property STATUS [get_runs impl_1]] != "write_bitstream Complete!"} {
    puts "ERROR: Bitstream generation failed!"
    exit 1
}
puts "Bitstream generated successfully!"

# Copy bitstream to build directory
set bit_file [get_property DIRECTORY [current_run]]/[get_property BITSTREAM.GENERAL.COMPRESS [current_run]]
set final_bit "$build_dir/$top_module.bit"
file copy -force [glob -nocomplain $build_dir/vivado_project/$project_name.runs/impl_1/*.bit] $final_bit

# Generate utilization report
puts "\n===================================================================="
puts "  UTILIZATION REPORT"
puts "===================================================================="
report_utilization -hierarchical -hierarchical_depth 3 -file $build_dir/utilization_report.txt

# Generate timing report
report_timing_summary -file $build_dir/timing_report.txt

puts "\n===================================================================="
puts "  BUILD COMPLETE!"
puts "  Bitstream: $final_bit"
puts "===================================================================="

# Open implemented design for review (optional)
# open_impl_design

exit 0
