#=============================================================================
# CNN Accelerator - Synopsys PrimeTime Static Timing Analysis
# Purpose: Post-layout timing signoff (setup, hold, power analysis)
#=============================================================================

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
set DESIGN_NAME "cnn_accel_top"
set EDA_FLOW_DIR "[file dirname [file normalize [info script]]]/.."
set WORK_DIR     "$EDA_FLOW_DIR/work"
set REPORTS_DIR  "$EDA_FLOW_DIR/reports"
set LOGS_DIR     "$EDA_FLOW_DIR/logs"

# Technology library paths
set TECH_LIB_DIR $env(TECH_LIB_DIR)

# Analysis mode: single (typical) | bc_wc (best-case/worst-case) | on_chip_variation
set ANALYSIS_MODE "bc_wc"

echo "============================================"
echo "  CNN Accelerator - PrimeTime STA"
echo "  Design: $DESIGN_NAME"
echo "  Analysis Mode: $ANALYSIS_MODE"
echo "============================================"

# ---------------------------------------------------------------------------
# Step 1: Setup PrimeTime Environment
# ---------------------------------------------------------------------------

echo ">>> Step 1: Setting up PrimeTime environment..."

# Set search paths
set_app_var search_path [concat $WORK_DIR $TECH_LIB_DIR \
    $SYNOPSYS_HOME/libraries/syn]

# Set link libraries for all process corners
set_app_var link_path [concat "*" \
    "$TECH_LIB_DIR/tsmc18_slow.db \
     $TECH_LIB_DIR/tsmc18_typical.db \
     $TECH_LIB_DIR/tsmc18_fast.db \
     $TECH_LIB_DIR/tsmc18_io_slow.db \
     $TECH_LIB_DIR/tsmc18_io_fast.db"]

# Configure analysis mode
if {$ANALYSIS_MODE == "bc_wc"} {
    set_app_var operating_conditions "slow"
    set_app_var link_path "* $TECH_LIB_DIR/tsmc18_slow.db $TECH_LIB_DIR/tsmc18_io_slow.db"
} elseif {$ANALYSIS_MODE == "on_chip_variation"} {
    set_app_var operating_conditions "typical"
    set_app_var link_path "* $TECH_LIB_DIR/tsmc18_typical.db $TECH_LIB_DIR/tsmc18_io_typical.db"
} else {
    set_app_var operating_conditions "typical"
    set_app_var link_path "* $TECH_LIB_DIR/tsmc18_typical.db $TECH_LIB_DIR/tsmc18_io_typical.db"
}

# PrimeTime settings
set_app_var report_default_significant_digits 4
set_app_var timing_save_pin_arrival_and_slack true
set_app_var timing_report_annotated_clock_tree_skew true
set_app_var timing_input_transtion_default 0.1
set_app_var timing_driving_cell_default "INVX1"
set_app_var timing_load_of_default 0.05

echo "  PrimeTime environment setup complete."

# ---------------------------------------------------------------------------
# Step 2: Read Design
# ---------------------------------------------------------------------------

echo ">>> Step 2: Reading design..."

# Read the post-place-and-route netlist (if available) or synthesized netlist
if {[file exists $WORK_DIR/${DESIGN_NAME}_pnr.v]} {
    read_verilog $WORK_DIR/${DESIGN_NAME}_pnr.v
    echo "  Read PnR netlist."
} elseif {[file exists $WORK_DIR/${DESIGN_NAME}_dft.v]} {
    read_verilog $WORK_DIR/${DESIGN_NAME}_dft.v
    echo "  Read DFT netlist."
} else {
    read_verilog $WORK_DIR/${DESIGN_NAME}_synth.v
    echo "  Read synthesized netlist."
}

# Link design
current_design $DESIGN_NAME
link

# Check for unresolved references
check_design > $REPORTS_DIR/pt_check_design.rpt

echo "  Design read and linked."

# ---------------------------------------------------------------------------
# Step 3: Read Constraints
# ---------------------------------------------------------------------------

echo ">>> Step 3: Reading timing constraints..."

# Read SDC constraints
if {[file exists $WORK_DIR/${DESIGN_NAME}_pnr.sdc]} {
    read_sdc $WORK_DIR/${DESIGN_NAME}_pnr.sdc
    echo "  Read PnR SDC."
} else {
    read_sdc $WORK_DIR/${DESIGN_NAME}.sdc
    echo "  Read synthesis SDC."
}

# Update timing with constraints
update_timing

echo "  Constraints loaded."

# ---------------------------------------------------------------------------
# Step 4: Read Parasitics (SPEF)
# ---------------------------------------------------------------------------

echo ">>> Step 4: Reading parasitic extraction data..."

# Read SPEF for different corners
if {$ANALYSIS_MODE == "bc_wc"} {
    # Worst-case (slow corner)
    if {[file exists $WORK_DIR/${DESIGN_NAME}_max.spef]} {
        read_parasitics $WORK_DIR/${DESIGN_NAME}_max.spef \
            -path "/" -corner wc_max
        echo "  Read max SPEF (worst-case corner)."
    }

    # Best-case (fast corner)
    if {[file exists $WORK_DIR/${DESIGN_NAME}_min.spef]} {
        read_parasitics $WORK_DIR/${DESIGN_NAME}_min.spef \
            -path "/" -corner bc_min
        echo "  Read min SPEF (best-case corner)."
    }
} else {
    # Typical corner
    if {[file exists $WORK_DIR/${DESIGN_NAME}.spef]} {
        read_parasitics $WORK_DIR/${DESIGN_NAME}.spef
        echo "  Read typical SPEF."
    } else {
        echo "  WARNING: No SPEF file found. Using wire load models."
    }
}

# Update timing with parasitics
update_timing

echo "  Parasitics loaded."

# ---------------------------------------------------------------------------
# Step 5: Report Setup Timing
# ---------------------------------------------------------------------------

echo ">>> Step 5: Reporting setup timing..."

# Setup timing reports
redirect $REPORTS_DIR/pt_setup_timing.rpt {
    report_timing -delay max \
        -max_paths 50 \
        -nworst 10 \
        -path full \
        -input \
        -net \
        -trans \
        -cap \
        -nosplit
}

# Setup timing summary
redirect $REPORTS_DIR/pt_setup_summary.rpt {
    report_timing -delay max -max_paths 10 -nosplit
}

# Per-clock-group setup timing
redirect $REPORTS_DIR/pt_setup_by_group.rpt {
    report_timing -delay max -max_paths 5 -group
}

# Setup slack histogram
redirect $REPORTS_DIR/pt_setup_histogram.rpt {
    report_timing -delay max -max_paths 1000 -slack_lesser_than 0.0 -nosplit
}

# Get worst setup slack
set wns_setup [get_attr [get_timing_paths -delay max -max_paths 1] slack]
echo "  Worst Setup Slack: $wns_setup"

echo "  Setup timing reports generated."

# ---------------------------------------------------------------------------
# Step 6: Report Hold Timing
# ---------------------------------------------------------------------------

echo ">>> Step 6: Reporting hold timing..."

# Hold timing reports
redirect $REPORTS_DIR/pt_hold_timing.rpt {
    report_timing -delay min \
        -max_paths 50 \
        -nworst 10 \
        -path full \
        -input \
        -net \
        -trans \
        -cap \
        -nosplit
}

# Hold timing summary
redirect $REPORTS_DIR/pt_hold_summary.rpt {
    report_timing -delay min -max_paths 10 -nosplit
}

# Per-clock-group hold timing
redirect $REPORTS_DIR/pt_hold_by_group.rpt {
    report_timing -delay min -max_paths 5 -group
}

# Hold slack histogram
redirect $REPORTS_DIR/pt_hold_histogram.rpt {
    report_timing -delay min -max_paths 1000 -slack_lesser_than 0.0 -nosplit
}

# Get worst hold slack
set wns_hold [get_attr [get_timing_paths -delay min -max_paths 1] slack]
echo "  Worst Hold Slack: $wns_hold"

echo "  Hold timing reports generated."

# ---------------------------------------------------------------------------
# Step 7: Report Clock Timing
# ---------------------------------------------------------------------------

echo ">>> Step 7: Reporting clock timing..."

# Clock timing summary
redirect $REPORTS_DIR/pt_clock_timing.rpt {
    report_clock_timing -type summary
}

# Clock skew report
redirect $REPORTS_DIR/pt_clock_skew.rpt {
    report_clock_timing -type skew
}

# Clock latency report
redirect $REPORTS_DIR/pt_clock_latency.rpt {
    report_clock_timing -type latency
}

# Clock transition report
redirect $REPORTS_DIR/pt_clock_transition.rpt {
    report_clock_timing -type transition
}

echo "  Clock timing reports generated."

# ---------------------------------------------------------------------------
# Step 8: Report Power
# ---------------------------------------------------------------------------

echo ">>> Step 8: Reporting power..."

# Power analysis
set_app_var power_analysis_mode averaged

# Switching activity from simulation (if available)
if {[file exists $WORK_DIR/${DESIGN_NAME}.vcd]} {
    read_vcd $WORK_DIR/${DESIGN_NAME}.vcd -strip_path ${DESIGN_NAME}_tb/dut
    echo "  Read VCD for power analysis."
} elseif {[file exists $WORK_DIR/${DESIGN_NAME}.fsdb]} {
    read_fsdb $WORK_DIR/${DESIGN_NAME}.fsdb -strip_path ${DESIGN_NAME}_tb/dut
    echo "  Read FSDB for power analysis."
}

# Update power
update_power

# Power reports
redirect $REPORTS_DIR/pt_power.rpt {
    report_power -hierarchy -nosplit
}

redirect $REPORTS_DIR/pt_power_summary.rpt {
    report_power -nosplit
}

# Power by clock domain
redirect $REPORTS_DIR/pt_power_by_domain.rpt {
    report_power -clock_hierarchy
}

# Leakage power breakdown
redirect $REPORTS_DIR/pt_power_leakage.rpt {
    report_power -leakage -nosplit
}

# Dynamic power breakdown
redirect $REPORTS_DIR/pt_power_dynamic.rpt {
    report_power -dynamic -nosplit
}

echo "  Power reports generated."

# ---------------------------------------------------------------------------
# Step 9: Report Constraint Violations
# ---------------------------------------------------------------------------

echo ">>> Step 9: Reporting constraint violations..."

# All violations
redirect $REPORTS_DIR/pt_violations.rpt {
    report_constraint -all_violators -max_delay -min_delay -nosplit
}

# Setup violations only
redirect $REPORTS_DIR/pt_setup_violations.rpt {
    report_constraint -all_violators -max_delay -nosplit
}

# Hold violations only
redirect $REPORTS_DIR/pt_hold_violations.rpt {
    report_constraint -all_violators -min_delay -nosplit
}

# Max capacitance violations
redirect $REPORTS_DIR/pt_cap_violations.rpt {
    report_constraint -all_violators -max_capacitance -nosplit
}

# Max transition violations
redirect $REPORTS_DIR/pt_trans_violations.rpt {
    report_constraint -all_violators -max_transition -nosplit
}

echo "  Constraint violation reports generated."

# ---------------------------------------------------------------------------
# Step 10: Generate Final STA Report
# ---------------------------------------------------------------------------

echo ">>> Step 10: Generating final STA report..."

# Calculate total negative slack
set tns_setup 0
set tns_hold 0

catch {
    set tns_setup [get_attr [get_timing_paths -delay max -max_paths 10000 -slack_lesser_than 0.0] slack]
}
catch {
    set tns_hold [get_attr [get_timing_paths -delay min -max_paths 10000 -slack_lesser_than 0.0] slack]
}

# Write comprehensive summary
set STA_REPORT "$REPORTS_DIR/pt_summary.rpt"
set report_fh [open $STA_REPORT w]

puts $report_fh "====================================================================="
puts $report_fh "CNN Accelerator PrimeTime STA Summary"
puts $report_fh "====================================================================="
puts $report_fh "Design Name           : $DESIGN_NAME"
puts $report_fh "Analysis Mode         : $ANALYSIS_MODE"
puts $report_fh "Timestamp             : [exec date]"
puts $report_fh "---------------------------------------------------------------------"
puts $report_fh "TIMING RESULTS"
puts $report_fh "---------------------------------------------------------------------"
puts $report_fh "Worst Setup Slack (WNS): $wns_setup"
puts $report_fh "Worst Hold Slack (WNS) : $wns_hold"
puts $report_fh "Setup Timing Status    : [expr {$wns_setup >= 0 ? "MET" : "VIOLATED"}]"
puts $report_fh "Hold Timing Status     : [expr {$wns_hold >= 0 ? "MET" : "VIOLATED"}]"
puts $report_fh "---------------------------------------------------------------------"

# Power summary
catch {
    set total_power [get_attr [current_design] total_power]
    set dynamic_power [get_attr [current_design] dynamic_power]
    set leakage_power [get_attr [current_design] leakage_power]
    puts $report_fh "POWER RESULTS"
    puts $report_fh "---------------------------------------------------------------------"
    puts $report_fh "Total Power            : $total_power"
    puts $report_fh "Dynamic Power          : $dynamic_power"
    puts $report_fh "Leakage Power          : $leakage_power"
}

puts $report_fh "---------------------------------------------------------------------"
puts $report_fh "OVERALL SIGNOFF STATUS"
puts $report_fh "---------------------------------------------------------------------"

set signoff_status "PASS"
if {$wns_setup < 0} {
    set signoff_status "FAIL"
    puts $report_fh "  SETUP: FAIL (WNS = $wns_setup)"
} else {
    puts $report_fh "  SETUP: PASS (WNS = $wns_setup)"
}

if {$wns_hold < 0} {
    set signoff_status "FAIL"
    puts $report_fh "  HOLD : FAIL (WNS = $wns_hold)"
} else {
    puts $report_fh "  HOLD : PASS (WNS = $wns_hold)"
}

puts $report_fh ""
puts $report_fh "  >>> STA SIGNOFF: $signoff_status <<<"
puts $report_fh "====================================================================="

close $report_fh

# ---------------------------------------------------------------------------
# Console Summary
# ---------------------------------------------------------------------------
echo ""
echo "============================================"
echo "  PrimeTime STA Summary"
echo "============================================"
echo "  Setup WNS: $wns_setup"
echo "  Hold WNS : $wns_hold"
echo ""
echo "  Setup Status: [expr {$wns_setup >= 0 ? "MET" : "VIOLATED"}]"
echo "  Hold Status : [expr {$wns_hold >= 0 ? "MET" : "VIOLATED"}]"
echo ""
echo "  Overall STA Signoff: $signoff_status"
echo "============================================"

if {$signoff_status == "FAIL"} {
    echo "ERROR: STA signoff failed! Review violation reports."
    exit 1
}

echo ""
echo "All reports saved to: $REPORTS_DIR"

exit 0
