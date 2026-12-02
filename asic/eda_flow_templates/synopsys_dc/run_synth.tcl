#=============================================================================
# CNN Accelerator - Synopsys Design Compiler Synthesis Script
# Technology: Generic 180nm CMOS
# Purpose: Full synthesis flow from RTL to gate-level netlist
#=============================================================================

# ---------------------------------------------------------------------------
# Source Setup and Configuration
# ---------------------------------------------------------------------------

# Source technology setup
source [file dirname [file normalize [info script]]]/synth_setup.tcl

# Define design name (from setup)
set DESIGN_NAME "cnn_accel_top"

# Timestamp for log identification
set TIMESTAMP [exec date +%Y%m%d_%H%M%S]

echo "============================================"
echo "  CNN Accelerator Synthesis Flow"
echo "  Started: [exec date]"
echo "  Design: $DESIGN_NAME"
echo "============================================"

# ---------------------------------------------------------------------------
# Step 1: Read RTL Files
# ---------------------------------------------------------------------------

echo ">>> Step 1: Reading RTL source files..."

# Define RTL file list (ordered by dependency)
set RTL_FILES [list \
    "${RTL_DIR}/cnn_accel_pkg.v"          \
    "${RTL_DIR}/mac_unit.v"               \
    "${RTL_DIR}/mac_array.v"              \
    "${RTL_DIR}/activation_relu.v"        \
    "${RTL_DIR}/activation_sigmoid.v"     \
    "${RTL_DIR}/pooling_max.v"            \
    "${RTL_DIR}/pooling_avg.v"            \
    "${RTL_DIR}/conv_engine.v"            \
    "${RTL_DIR}/weight_mem.v"             \
    "${RTL_DIR}/data_buffer.v"            \
    "${RTL_DIR}/output_buffer.v"          \
    "${RTL_DIR}/ctrl_unit.v"              \
    "${RTL_DIR}/dma_if.v"                 \
    "${RTL_DIR}/config_reg.v"             \
    "${RTL_DIR}/cnn_accel_top.v"          \
]

# Analyze (parse) all Verilog files
foreach file $RTL_FILES {
    if {[file exists $file]} {
        echo "  Analyzing: [file tail $file]"
        analyze -format verilog $file -library WORK
    } else {
        echo "  WARNING: File not found: $file"
        echo "  Creating placeholder analysis..."
        # Continue with available files
    }
}

# Check for analysis errors
if {[catch {analyze -format verilog ${RTL_DIR}/cnn_accel_top.v -library WORK} err]} {
    echo "ERROR: RTL analysis failed: $err"
    exit 1
}

# ---------------------------------------------------------------------------
# Step 2: Elaborate Design
# ---------------------------------------------------------------------------

echo ">>> Step 2: Elaborating design..."

elaborate $DESIGN_NAME -library WORK

# Check for elaboration errors
if {[catch {current_design $DESIGN_NAME} err]} {
    echo "ERROR: Elaboration failed: $err"
    exit 1
}

echo "  Elaboration successful."

# ---------------------------------------------------------------------------
# Step 3: Link Design
# ---------------------------------------------------------------------------

echo ">>> Step 3: Linking design..."

current_design $DESIGN_NAME
link

# Check for unresolved references
if {[catch {check_design} err]} {
    echo "WARNING: Design check found issues. Review check_design report."
}

echo "  Link successful."

# ---------------------------------------------------------------------------
# Step 4: Apply Constraints
# ---------------------------------------------------------------------------

echo ">>> Step 4: Applying timing constraints..."

# Read SDC constraints
source [file dirname [file normalize [info script]]]/constraints.sdc

# Set design-specific constraints
current_design $DESIGN_NAME

# Dont touch on weight memory arrays (SRAM macros)
set_dont_touch [get_cells -hier -filter "name =~ weight_mem*/*ram*"] true
set_dont_touch [get_cells -hier -filter "name =~ weight_mem*/*sram*"] true

# Keep hierarchy for major blocks (optional - for hierarchical flow)
# set_ungroup [get_cells -hier -filter "is_design_in_library=true"] false

# Preserve registers for pipeline stages
set_dont_touch [get_cells -hier -filter "name =~ *pipe_reg*"] true

echo "  Constraints applied."

# ---------------------------------------------------------------------------
# Step 5: Check Design Before Compilation
# ---------------------------------------------------------------------------

echo ">>> Step 5: Pre-compile design check..."

redirect $REPORTS_DIR/pre_compile_check.rpt { check_design }

# Report unconnected ports and nets
redirect $REPORTS_DIR/unconnected.rpt {
    report_cells -hier
}

echo "  Pre-compile check complete."

# ---------------------------------------------------------------------------
# Step 6: Compile (Synthesize)
# ---------------------------------------------------------------------------

echo ">>> Step 6: Compiling design (medium effort)..."

# First pass: medium effort compile
if {[catch {
    compile -map_effort medium -area_effort medium -power_effort none
} err]} {
    echo "ERROR: Compilation failed: $err"
    exit 1
}

echo "  Initial compilation complete."

# Check if timing is met; if not, try incremental compile
set WNS [get_attr [get_timing_paths -max_paths 1] slack]
echo "  Worst Negative Slack (WNS) after initial compile: $WNS"

if {$WNS < 0} {
    echo "  Timing not met. Running incremental compilation..."
    if {[catch {
        compile -map_effort high -area_effort medium -incremental_mapping
    } err]} {
        echo "WARNING: Incremental compilation had issues: $err"
    }

    set WNS [get_attr [get_timing_paths -max_paths 1] slack]
    echo "  WNS after incremental compile: $WNS"
}

# ---------------------------------------------------------------------------
# Step 7: Post-Compile Optimization
# ---------------------------------------------------------------------------

echo ">>> Step 7: Post-compile optimization..."

# Auto clock gating for power
set_auto_clock_gating_on true

# Critical path optimization
if {$WNS < 0} {
    echo "  Attempting path-based optimization for failing paths..."
    compile -map_effort high -incremental_mapping -only_design_rule \
            -base_name ${DESIGN_NAME}_opt
}

# ---------------------------------------------------------------------------
# Step 8: Generate Reports
# ---------------------------------------------------------------------------

echo ">>> Step 8: Generating reports..."

# --- Timing Report ---
echo "  Generating timing report..."
redirect $REPORTS_DIR/timing_max.rpt {
    report_timing -delay max -max_paths 20 -nworst 5 \
                  -path full -input -net -trans -cap
}
redirect $REPORTS_DIR/timing_min.rpt {
    report_timing -delay min -max_paths 20 -nworst 5 \
                  -path full -input -net -trans -cap
}
redirect $REPORTS_DIR/timing_summary.rpt {
    report_timing -delay max -max_paths 5 -nosplit
}

# --- Area Report ---
echo "  Generating area report..."
redirect $REPORTS_DIR/area.rpt {
    report_area -hierarchy -nosplit
}
redirect $REPORTS_DIR/area_summary.rpt {
    report_area -nosplit
}

# --- Power Report ---
echo "  Generating power report..."
redirect $REPORTS_DIR/power.rpt {
    report_power -hierarchy -analysis_effort medium
}
redirect $REPORTS_DIR/power_summary.rpt {
    report_power -analysis_effort low
}

# --- Resource Usage Report ---
echo "  Generating resource usage report..."
redirect $REPORTS_DIR/resource.rpt {
    report_resources -hierarchy
}

# --- Constraint Report ---
echo "  Generating constraint reports..."
redirect $REPORTS_DIR/constraints.rpt {
    report_constraints -all_violators -max_delay -min_delay
}

# --- Clock Gating Report ---
redirect $REPORTS_DIR/clock_gating.rpt {
    report_clock_gating -nosplit
}

# --- Design Quality Report ---
redirect $REPORTS_DIR/qor.rpt {
    report_qor
}

# ---------------------------------------------------------------------------
# Step 9: Write Out Design
# ---------------------------------------------------------------------------

echo ">>> Step 9: Writing output files..."

# Change naming rules for clean output
set_app_var bus_naming_style "%s[%d]"
set_app_var change_names_update_structure true

# Change names to remove special characters
change_names -rules verilog -hierarchy

# Remove unconnected ports before writing
remove_unconnected_ports [get_cells -hier *]

# --- Synthesized Verilog Netlist ---
echo "  Writing synthesized Verilog netlist..."
write -format verilog \
      -hierarchy \
      -output $WORK_DIR/${DESIGN_NAME}_synth.v

# --- SDC Constraints ---
echo "  Writing SDC constraints..."
write_sdc $WORK_DIR/${DESIGN_NAME}.sdc

# --- DDC Database ---
echo "  Writing DDC database..."
write -format ddc \
      -hierarchy \
      -output $WORK_DIR/${DESIGN_NAME}.ddc

# --- Schematic Verilog (for simulation) ---
echo "  Writing simulation netlist..."
write -format verilog \
      -output $WORK_DIR/${DESIGN_NAME}_sim.v

# --- DEF (for physical design) ---
echo "  Writing DEF file..."
# write_def $WORK_DIR/${DESIGN_NAME}.def

# --- Script for Formality ---
echo "  Writing Formality setup..."
write -format verilog -hierarchy -output $WORK_DIR/${DESIGN_NAME}_fm.v

# ---------------------------------------------------------------------------
# Step 10: Final Summary
# ---------------------------------------------------------------------------

echo "============================================"
echo "  Synthesis Summary"
echo "============================================"

# Get final timing
set WNS_MAX [get_attr [get_timing_paths -max_paths 1 -delay max] slack]
set WNS_MIN [get_attr [get_timing_paths -max_paths 1 -delay min] slack]
set TNS 0
set TNS [get_attr [get_timing_paths -max_paths 1] slack]

# Get final area
set TOTAL_AREA [get_attr [current_design] area]

# Get cell count
set CELL_COUNT [sizeof_collection [get_cells -hier *]]

echo "  Design Name         : $DESIGN_NAME"
echo "  Worst Setup Slack   : $WNS_MAX"
echo "  Worst Hold Slack    : $WNS_MIN"
echo "  Total Negative Slack: $TNS"
echo "  Total Area          : $TOTAL_AREA"
echo "  Total Cells         : $CELL_COUNT"
echo "  Clock Gating Cells  : [sizeof_collection [get_cells -hier -filter "is_clock_gating_cell==true"]]"
echo ""

# Timing status
if {$WNS_MAX >= 0} {
    echo "  >>> SETUP TIMING: MET (WNS = $WNS_MAX)"
} else {
    echo "  >>> SETUP TIMING: VIOLATED (WNS = $WNS_MAX)"
}

if {$WNS_MIN >= 0} {
    echo "  >>> HOLD TIMING: MET (WNS = $WNS_MIN)"
} else {
    echo "  >>> HOLD TIMING: VIOLATED (WNS = $WNS_MIN)"
}

echo "============================================"
echo "  Synthesis completed: [exec date]"
echo "============================================"

# Write summary to file
set SUMMARY_FILE [open $REPORTS_DIR/synth_summary.rpt w]
puts $SUMMARY_FILE "CNN Accelerator Synthesis Summary"
puts $SUMMARY_FILE "================================"
puts $SUMMARY_FILE "Design Name         : $DESIGN_NAME"
puts $SUMMARY_FILE "Timestamp           : $TIMESTAMP"
puts $SUMMARY_FILE "Worst Setup Slack   : $WNS_MAX"
puts $SUMMARY_FILE "Worst Hold Slack    : $WNS_MIN"
puts $SUMMARY_FILE "Total Area          : $TOTAL_AREA"
puts $SUMMARY_FILE "Total Cells         : $CELL_COUNT"
puts $SUMMARY_FILE "Setup Timing        : [expr {$WNS_MAX >= 0 ? "MET" : "VIOLATED"}]"
puts $SUMMARY_FILE "Hold Timing         : [expr {$WNS_MIN >= 0 ? "MET" : "VIOLATED"}]"
close $SUMMARY_FILE

# Exit Design Compiler
exit
