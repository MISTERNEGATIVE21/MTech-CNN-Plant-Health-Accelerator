#=============================================================================
# CNN Accelerator - Synopsys Formality Equivalence Checking
# Purpose: Verify RTL-to-netlist equivalence after synthesis
#=============================================================================

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
set DESIGN_NAME "cnn_accel_top"
set EDA_FLOW_DIR "[file dirname [file normalize [info script]]]/.."
set RTL_DIR      "$EDA_FLOW_DIR/../rtl"
set WORK_DIR     "$EDA_FLOW_DIR/work"
set REPORTS_DIR  "$EDA_FLOW_DIR/reports"
set LOGS_DIR     "$EDA_FLOW_DIR/logs"

# Technology library paths
set TECH_LIB_DIR $env(TECH_LIB_DIR)
set TARGET_LIBRARY "$TECH_LIB_DIR/tsmc18_typical.db"

echo "============================================"
echo "  CNN Accelerator - Formality Equivalence Check"
echo "  Design: $DESIGN_NAME"
echo "============================================"

# ---------------------------------------------------------------------------
# Step 1: Setup Reference Design (RTL)
# ---------------------------------------------------------------------------

echo ">>> Step 1: Setting up reference design (RTL)..."

# Set search paths
set_app_var search_path [concat $RTL_DIR $WORK_DIR $TECH_LIB_DIR]

# Set link path for reference design
set_app_var link_path [concat "*" $TARGET_LIBRARY]

# Create reference container
create_container ref_design

# Read reference RTL files (same order as synthesis)
read_verilog -container ref_design -libname WORK -01 {
    ${RTL_DIR}/cnn_accel_pkg.v
    ${RTL_DIR}/mac_unit.v
    ${RTL_DIR}/mac_array.v
    ${RTL_DIR}/activation_relu.v
    ${RTL_DIR}/activation_sigmoid.v
    ${RTL_DIR}/pooling_max.v
    ${RTL_DIR}/pooling_avg.v
    ${RTL_DIR}/conv_engine.v
    ${RTL_DIR}/weight_mem.v
    ${RTL_DIR}/data_buffer.v
    ${RTL_DIR}/output_buffer.v
    ${RTL_DIR}/ctrl_unit.v
    ${RTL_DIR}/dma_if.v
    ${RTL_DIR}/config_reg.v
    ${RTL_DIR}/cnn_accel_top.v
}

# Set the top design for reference
set_top ref_design /WORK/$DESIGN_NAME

echo "  Reference design loaded."

# ---------------------------------------------------------------------------
# Step 2: Setup Implemented Design (Netlist)
# ---------------------------------------------------------------------------

echo ">>> Step 2: Setting up implemented design (Netlist)..."

# Create implementation container
create_container impl_design

# Read synthesized gate-level netlist
read_verilog -container impl_design -libname WORK -01 {
    ${WORK_DIR}/${DESIGN_NAME}_synth.v
}

# Set the top design for implementation
set_top impl_design /WORK/$DESIGN_NAME

echo "  Implementation design loaded."

# ---------------------------------------------------------------------------
# Step 3: Configure Matching Strategy
# ---------------------------------------------------------------------------

echo ">>> Step 3: Configuring matching strategy..."

# Use name-based matching as primary strategy
# This works well when names are preserved during synthesis
match

# Report unmatched points
report_unmatched_points -container ref_design > $REPORTS_DIR/formal_unmatched_ref.rpt
report_unmatched_points -container impl_design > $REPORTS_DIR/formal_unmatched_impl.rpt

# If name-based matching has issues, try additional strategies
set_unmatched_points -container ref_design -update
set_unmatched_points -container impl_design -update

# Report matching statistics
report_matching > $REPORTS_DIR/formal_matching.rpt

echo "  Matching configured."

# ---------------------------------------------------------------------------
# Step 4: Run Verification
# ---------------------------------------------------------------------------

echo ">>> Step 4: Running formal verification..."

# Verify equivalence between reference and implementation
verify

# Report verification results
report_verification > $REPORTS_DIR/formal_verification.rpt

# Check verification status
set verify_result [get_verification_result]

echo ""
echo "============================================"
echo "  Formality Verification Result"
echo "============================================"

if {$verify_result == "PASS"} {
    echo "  >>> EQUIVALENCE CHECK: PASSED <<<"
    echo "  RTL and synthesized netlist are functionally equivalent."
} elseif {$verify_result == "FAIL"} {
    echo "  >>> EQUIVALENCE CHECK: FAILED <<<"
    echo "  RTL and synthesized netlist are NOT equivalent!"
    echo "  Review $REPORTS_DIR/formal_verification.rpt for details."

    # Report failing points
    report_failing_points > $REPORTS_DIR/formal_failing_points.rpt
    report_abort_points > $REPORTS_DIR/formal_abort_points.rpt

    # Analyze failing points
    diagnose > $REPORTS_DIR/formal_diagnosis.rpt

} else {
    echo "  >>> EQUIVALENCE CHECK: INCONCLUSIVE <<<"
    echo "  Verification could not complete. Review abort points."
    report_abort_points > $REPORTS_DIR/formal_abort_points.rpt
}

echo "============================================"

# ---------------------------------------------------------------------------
# Step 5: Generate Detailed Reports
# ---------------------------------------------------------------------------

echo ">>> Step 5: Generating detailed reports..."

# Summary report
redirect $REPORTS_DIR/formal_summary.rpt {
    report_verification
    report_matching
}

# Human-readable verification report
set summary_file [open $REPORTS_DIR/formal_result.txt w]
puts $summary_file "====================================================================="
puts $summary_file "CNN Accelerator Formal Equivalence Check Summary"
puts $summary_file "====================================================================="
puts $summary_file "Design Name       : $DESIGN_NAME"
puts $summary_file "Reference Design  : RTL source files"
puts $summary_file "Implementation    : Synthesized netlist (${DESIGN_NAME}_synth.v)"
puts $summary_file "Verification Result: $verify_result"
puts $summary_file "Timestamp         : [exec date]"
puts $summary_file "====================================================================="
close $summary_file

echo "  Reports generated."

# ---------------------------------------------------------------------------
# Exit with appropriate status
# ---------------------------------------------------------------------------
if {$verify_result == "FAIL"} {
    echo "ERROR: Equivalence check failed!"
    exit 1
} elseif {$verify_result != "PASS"} {
    echo "WARNING: Equivalence check inconclusive."
    exit 1
}

echo ""
echo "Formality equivalence check completed successfully."

exit 0
