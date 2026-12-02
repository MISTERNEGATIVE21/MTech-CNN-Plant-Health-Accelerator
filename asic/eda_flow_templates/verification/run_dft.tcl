#=============================================================================
# CNN Accelerator - Synopsys DFT Compiler Scan Insertion
# Purpose: Insert scan chains, configure ATPG, generate test patterns
# Target Test Coverage: 95%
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

# DFT configuration
set NUM_SCAN_CHAINS    4            ;# Number of scan chains
set SCAN_CLOCK         "clk"        ;# Scan clock port
set SCAN_ENABLE        "scan_en"    ;# Scan enable port
set SCAN_IN            "scan_in"    ;# Scan input ports (bus)
set SCAN_OUT           "scan_out"   ;# Scan output ports (bus)
set SCAN_RESET         "rst_n"      ;# Scan reset port
set TARGET_COVERAGE    95           ;# Target test coverage (%)
set MAX_CHAIN_LENGTH   200          ;# Max scan chain length

echo "============================================"
echo "  CNN Accelerator - DFT Compiler"
echo "  Design: $DESIGN_NAME"
echo "============================================"

# ---------------------------------------------------------------------------
# Step 1: Setup Environment
# ---------------------------------------------------------------------------

echo ">>> Step 1: Setting up DFT environment..."

# Source technology setup
set_app_var search_path [concat $RTL_DIR $WORK_DIR $TECH_LIB_DIR \
    $SYNOPSYS_HOME/libraries/syn $SYNOPSYS_HOME/dw/sim_ver]

set_app_var target_library "$TECH_LIB_DIR/tsmc18_typical.db"
set_app_var link_library [concat "*" $TECH_LIB_DIR/tsmc18_typical.db \
    $TECH_LIB_DIR/tsmc18_io.db \
    $TECH_LIB_DIR/tsmc18_ram.db]
set_app_var symbol_library "$TECH_LIB_DIR/tsmc18.sdb"
set_app_var synthetic_library "dw_foundation.sldb"

# Read synthesized netlist (post-synthesis, pre-DFT)
read_file -format verilog $WORK_DIR/${DESIGN_NAME}_synth.v
current_design $DESIGN_NAME
link

# Read SDC constraints
read_sdc $WORK_DIR/${DESIGN_NAME}.sdc

echo "  DFT environment setup complete."

# ---------------------------------------------------------------------------
# Step 2: Define DFT Signal Connections
# ---------------------------------------------------------------------------

echo ">>> Step 2: Defining DFT signal connections..."

# Define scan ports (these should exist in RTL or be added)
# If ports don't exist, DFT Compiler will create them
set_dft_signal -type ScanClock -port $SCAN_CLOCK -timing [list 5 10]
set_dft_signal -type ScanEnable -port $SCAN_ENABLE -active_state 1
set_dft_signal -type Reset -port $SCAN_RESET -active_state 0

# Define scan in/out ports for each chain
for {set i 0} {$i < $NUM_SCAN_CHAINS} {incr i} {
    set_dft_signal -type ScanDataIn  -port ${SCAN_IN}[expr {$i}]
    set_dft_signal -type ScanDataOut -port ${SCAN_OUT}[expr {$i}]
}

# Define test mode signal
set_dft_signal -type TestMode -port test_mode -active_state 1

# Define constant signals during test
set_dft_signal -type Constant -port cfg_wen -active_state 0

echo "  DFT signals defined."

# ---------------------------------------------------------------------------
# Step 3: Configure Scan Architecture
# ---------------------------------------------------------------------------

echo ">>> Step 3: Configuring scan architecture..."

# Create test protocol
create_test_protocol

# DFT configuration
set_dft_configuration -scan_compression enable \
                      -scan_enable on \
                      -boundary_scan off

# Scan compression configuration (for high test coverage with fewer patterns)
set_scan_compression_configuration -chain_count $NUM_SCAN_CHAINS \
    -compression_multiplier 4 \
    -max_length $MAX_CHAIN_LENGTH

# Set scan chain configuration
set_scan_configuration -chain_count $NUM_SCAN_CHAINS \
    -max_length $MAX_CHAIN_LENGTH \
    -clock_mixing mix_edges \
    -add_lockup true \
    -replace_clock true

# Define scan chains
for {set i 0} {$i < $NUM_SCAN_CHAINS} {incr i} {
    create_scan_chain -name chain_${i} \
        -scan_data_in ${SCAN_IN}[expr {$i}] \
        -scan_data_out ${SCAN_OUT}[expr {$i}] \
        -scan_enable $SCAN_ENABLE \
        -clock $SCAN_CLOCK
}

echo "  Scan architecture configured."

# ---------------------------------------------------------------------------
# Step 4: DRC Check (Pre-DFT)
# ---------------------------------------------------------------------------

echo ">>> Step 4: Running pre-DFT DRC check..."

dft_drc

# Report DRC violations
redirect $REPORTS_DIR/dft_pre_drc.rpt {
    dft_drc -verbose
}

echo "  Pre-DFT DRC complete."

# ---------------------------------------------------------------------------
# Step 5: Insert Scan Chains
# ---------------------------------------------------------------------------

echo ">>> Step 5: Inserting scan chains..."

# Compile with scan insertion
compile -scan -map_effort medium -area_effort medium

# Preview the scan chains before committing
preview_dft

# Insert DFT
insert_dft

echo "  Scan chains inserted."

# ---------------------------------------------------------------------------
# Step 6: Post-DFT DRC Check
# ---------------------------------------------------------------------------

echo ">>> Step 6: Running post-DFT DRC check..."

dft_drc

# Report DRC violations after DFT insertion
redirect $REPORTS_DIR/dft_post_drc.rpt {
    dft_drc -verbose
}

# Check scan chain connectivity
redirect $REPORTS_DIR/dft_scan_chain.rpt {
    report_scan_chain -all
}

echo "  Post-DFT DRC complete."

# ---------------------------------------------------------------------------
# Step 7: ATPG Pattern Generation
# ---------------------------------------------------------------------------

echo ">>> Step 7: Generating ATPG patterns..."

# Create ATPG patterns
create_test_protocol -infer_asynchronous -infer_clock_gating

# Initialize ATPG
initialize_test_protocol

# Generate ATPG patterns
# Target: 95% test coverage
generate_patterns -internal \
    -coverage $TARGET_COVERAGE \
    -effort high \
    -max_attempts 4

# Report pattern generation results
redirect $REPORTS_DIR/dft_atpg_report.rpt {
    report_patterns -summary
    report_faults -summary
    report_coverage -nonguided
}

# Check test coverage
set test_coverage [get_attribute [current_design] test_coverage]
echo "  Test Coverage: ${test_coverage}%"

if {$test_coverage < $TARGET_COVERAGE} {
    echo "  WARNING: Test coverage (${test_coverage}%) below target (${TARGET_COVERAGE}%)"
    echo "  Attempting additional pattern generation..."

    # Try to improve coverage
    generate_patterns -internal \
        -coverage [expr {$TARGET_COVERAGE + 2}] \
        -effort high \
        -max_attempts 8 \
        -incremental

    set test_coverage [get_attribute [current_design] test_coverage]
    echo "  Updated Test Coverage: ${test_coverage}%"
}

echo "  ATPG pattern generation complete."

# ---------------------------------------------------------------------------
# Step 8: Post-DFT Compilation
# ---------------------------------------------------------------------------

echo ">>> Step 8: Running post-DFT compilation..."

# Compile to optimize scan-inserted design
compile -map_effort medium -area_effort medium -incremental_mapping

# Check timing after DFT insertion
redirect $REPORTS_DIR/dft_timing.rpt {
    report_timing -delay max -max_paths 10
    report_timing -delay min -max_paths 10
}

echo "  Post-DFT compilation complete."

# ---------------------------------------------------------------------------
# Step 9: Write Out DFT Design
# ---------------------------------------------------------------------------

echo ">>> Step 9: Writing out DFT design..."

# Change names for clean output
change_names -rules verilog -hierarchy

# Write scan-inserted netlist
write -format verilog \
      -hierarchy \
      -output $WORK_DIR/${DESIGN_NAME}_dft.v

# Write SDC for DFT
write_sdc $WORK_DIR/${DESIGN_NAME}_dft.sdc

# Write DDC database
write -format ddc \
      -hierarchy \
      -output $WORK_DIR/${DESIGN_NAME}_dft.ddc

# Write ATPG patterns in STIL format
write_test_protocol -output $WORK_DIR/${DESIGN_NAME}_atpg.stil

# Write test patterns in serial format
write_test_patterns -output $WORK_DIR/${DESIGN_NAME}_atpg.pat \
                   -format still

# Write scan chain definition
write_scan_chain -output $WORK_DIR/${DESIGN_NAME}_scan_def.def

echo "  DFT design written out."

# ---------------------------------------------------------------------------
# Step 10: DFT Summary Report
# ---------------------------------------------------------------------------

echo ">>> Step 10: Generating DFT summary report..."

set DFT_REPORT "$REPORTS_DIR/dft_summary.rpt"
set report_fh [open $DFT_REPORT w]

puts $report_fh "====================================================================="
puts $report_fh "CNN Accelerator DFT Summary"
puts $report_fh "====================================================================="
puts $report_fh "Design Name          : $DESIGN_NAME"
puts $report_fh "Number of Scan Chains: $NUM_SCAN_CHAINS"
puts $report_fh "Max Chain Length     : $MAX_CHAIN_LENGTH"
puts $report_fh "Test Coverage        : ${test_coverage}%"
puts $report_fh "Target Coverage      : ${TARGET_COVERAGE}%"
puts $report_fh "Coverage Status      : [expr {$test_coverage >= $TARGET_COVERAGE ? "MET" : "NOT MET"}]"
puts $report_fh "Scan Compression     : Enabled"
puts $report_fh "---------------------------------------------------------------------"

# Count scan registers
set scan_reg_count [sizeof_collection [get_cells -hier -filter "is_scan_register==true"]]
puts $report_fh "Scan Registers       : $scan_reg_count"

# Count total patterns
puts $report_fh "ATPG Patterns        : [get_attribute [current_design] pattern_count]"

puts $report_fh "---------------------------------------------------------------------"
puts $report_fh "Output Files:"
puts $report_fh "  DFT Netlist  : $WORK_DIR/${DESIGN_NAME}_dft.v"
puts $report_fh "  DFT SDC      : $WORK_DIR/${DESIGN_NAME}_dft.sdc"
puts $report_fh "  DFT Database : $WORK_DIR/${DESIGN_NAME}_dft.ddc"
puts $report_fh "  ATPG Patterns: $WORK_DIR/${DESIGN_NAME}_atpg.stil"
puts $report_fh "  Scan Def     : $WORK_DIR/${DESIGN_NAME}_scan_def.def"
puts $report_fh "====================================================================="

close $report_fh

echo ""
echo "============================================"
echo "  DFT Summary"
echo "============================================"
echo "  Scan Chains   : $NUM_SCAN_CHAINS"
echo "  Scan Registers: $scan_reg_count"
echo "  Test Coverage : ${test_coverage}%"
echo "  Target        : ${TARGET_COVERAGE}%"
echo "  Status        : [expr {$test_coverage >= $TARGET_COVERAGE ? "MET" : "NOT MET"}]"
echo "============================================"

if {$test_coverage < $TARGET_COVERAGE} {
    echo "WARNING: Test coverage below target!"
}

exit 0
