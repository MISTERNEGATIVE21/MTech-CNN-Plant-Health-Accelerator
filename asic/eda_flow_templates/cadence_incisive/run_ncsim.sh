#!/bin/bash
#=============================================================================
# CNN Accelerator - Cadence Incisive Simulation Script
# Purpose: Compile, elaborate, and simulate RTL with ncsim
#=============================================================================

set -e  # Exit on error

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EDA_FLOW_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_DIR="$(dirname "$EDA_FLOW_DIR")"

# Design configuration
DESIGN_NAME="cnn_accel_top"
TOP_MODULE="cnn_accel_top"
TB_MODULE="tb_cnn_accel_top"

# Directory paths
RTL_DIR="${PROJECT_DIR}/rtl"
TB_DIR="${PROJECT_DIR}/tb"
WORK_DIR="${EDA_FLOW_DIR}/work"
LOGS_DIR="${EDA_FLOW_DIR}/logs"
REPORTS_DIR="${EDA_FLOW_DIR}/reports"

# Simulation options
SIM_MODE="rtl"              # rtl | gate | timing
COVERAGE="yes"              # yes | no
WAVEFORM="yes"              # yes | no
UVM_MODE="no"               # yes | no
SIM_TIME="10ms"             # Simulation duration
SEED=""                     # Random seed (empty = auto)

# Technology library path
TECH_LIB_DIR="${TECH_LIB_DIR:-/tools/tech_libs/tsmc18}"

# ---------------------------------------------------------------------------
# Utility Functions
# ---------------------------------------------------------------------------
log_info() {
    echo "[INFO]  $(date '+%H:%M:%S') $1"
}

log_error() {
    echo "[ERROR] $(date '+%H:%M:%S') $1" >&2
}

log_step() {
    echo "============================================"
    echo "  $1"
    echo "============================================"
}

check_tool() {
    if ! command -v "$1" &> /dev/null; then
        log_error "Tool not found: $1. Please ensure Cadence Incisive is in PATH."
        exit 1
    fi
}

# ---------------------------------------------------------------------------
# Parse Command Line Arguments
# ---------------------------------------------------------------------------
while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode)
            SIM_MODE="$2"
            shift 2
            ;;
        --coverage)
            COVERAGE="$2"
            shift 2
            ;;
        --wave)
            WAVEFORM="$2"
            shift 2
            ;;
        --uvm)
            UVM_MODE="$2"
            shift 2
            ;;
        --time)
            SIM_TIME="$2"
            shift 2
            ;;
        --seed)
            SEED="$2"
            shift 2
            ;;
        --help)
            echo "Usage: $0 [options]"
            echo "  --mode MODE      Simulation mode: rtl|gate|timing (default: rtl)"
            echo "  --coverage YES   Enable coverage: yes|no (default: yes)"
            echo "  --wave YES       Enable waveform dump: yes|no (default: yes)"
            echo "  --uvm YES        Enable UVM mode: yes|no (default: no)"
            echo "  --time DUR       Simulation duration (default: 10ms)"
            echo "  --seed N         Random seed (default: auto)"
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            exit 1
            ;;
    esac
done

# ---------------------------------------------------------------------------
# Pre-flight Checks
# ---------------------------------------------------------------------------
log_step "Pre-flight Checks"

check_tool "ncvlog"
check_tool "ncelab"
check_tool "ncsim"

# Create working directories
mkdir -p "${WORK_DIR}"
mkdir -p "${LOGS_DIR}"
mkdir -p "${REPORTS_DIR}"
mkdir -p "${WORK_DIR}/cov_work"
mkdir -p "${WORK_DIR}/shm"

# Generate seed if not specified
if [ -z "$SEED" ]; then
    SEED=$RANDOM
fi

log_info "Design Name   : $DESIGN_NAME"
log_info "Simulation Mode: $SIM_MODE"
log_info "Coverage      : $COVERAGE"
log_info "Waveform      : $WAVEFORM"
log_info "UVM Mode      : $UVM_MODE"
log_info "Sim Duration  : $SIM_TIME"
log_info "Random Seed   : $SEED"

# ---------------------------------------------------------------------------
# Step 1: Compile RTL (ncvlog)
# ---------------------------------------------------------------------------
log_step "Step 1: Compiling RTL with ncvlog"

# Build RTL file list
RTL_FILES=(
    "${RTL_DIR}/cnn_accel_pkg.v"
    "${RTL_DIR}/mac_unit.v"
    "${RTL_DIR}/mac_array.v"
    "${RTL_DIR}/activation_relu.v"
    "${RTL_DIR}/activation_sigmoid.v"
    "${RTL_DIR}/pooling_max.v"
    "${RTL_DIR}/pooling_avg.v"
    "${RTL_DIR}/conv_engine.v"
    "${RTL_DIR}/weight_mem.v"
    "${RTL_DIR}/data_buffer.v"
    "${RTL_DIR}/output_buffer.v"
    "${RTL_DIR}/ctrl_unit.v"
    "${RTL_DIR}/dma_if.v"
    "${RTL_DIR}/config_reg.v"
    "${RTL_DIR}/cnn_accel_top.v"
)

# Build testbench file list
TB_FILES=(
    "${TB_DIR}/tb_cnn_accel_pkg.sv"
    "${TB_DIR}/tb_cnn_accel_top.sv"
)

# Common ncvlog options
NCVLOG_OPTS=(
    -nowarn "FUNTSK"
    -nowarn "SV-NFIVD"
    -nowarn "RNGEO"
    -update
    -linedebug
    -nologo
    -messages
    -sv                           # SystemVerilog support
    -work worklib
    -define "SIMULATION"
    -define "GATE_LEVEL=0"
)

# Add coverage compile flags
if [ "$COVERAGE" = "yes" ]; then
    NCVLOG_OPTS+=(
        -covoverwrite
        -coverage all
    )
fi

# Add UVM compile flags
if [ "$UVM_MODE" = "yes" ]; then
    NCVLOG_OPTS+=(
        +incdir+"$CDS_HOME/tools/uvm/uvm_lib/src"
        +define+UVM_OBJECT_MUST_HAVE_CONSTRUCTOR
    )
fi

# Compile RTL files
log_info "Compiling RTL source files..."
for file in "${RTL_FILES[@]}"; do
    if [ -f "$file" ]; then
        log_info "  Compiling: $(basename "$file")"
        ncvlog "${NCVLOG_OPTS[@]}" "$file" \
            >> "${LOGS_DIR}/ncvlog_rtl.log" 2>&1
    else
        log_info "  WARNING: File not found: $file (skipping)"
    fi
done

# Compile testbench files
log_info "Compiling testbench files..."
for file in "${TB_FILES[@]}"; do
    if [ -f "$file" ]; then
        log_info "  Compiling: $(basename "$file")"
        ncvlog "${NCVLOG_OPTS[@]}" "$file" \
            >> "${LOGS_DIR}/ncvlog_tb.log" 2>&1
    else
        log_info "  WARNING: TB file not found: $file (skipping)"
    fi
done

# Check compilation status
if [ $? -ne 0 ]; then
    log_error "RTL compilation failed. Check ${LOGS_DIR}/ncvlog_rtl.log"
    exit 1
fi
log_info "RTL compilation successful."

# ---------------------------------------------------------------------------
# Step 2: Elaborate (ncelab)
# ---------------------------------------------------------------------------
log_step "Step 2: Elaborating design with ncelab"

# Common ncelab options
NCELAB_OPTS=(
    -nowarn "SV-NFIVD"
    -nowarn "FUNTSK"
    -access +rwc           # Read, Write, Connect access
    -messages
    -nologo
    -snapshot worklib.${TB_MODULE}:snap
    -update
)

# Add coverage elaboration flags
if [ "$COVERAGE" = "yes" ]; then
    NCELAB_OPTS+=(
        -covoverwrite
        -coverage all
        -covtest "${DESIGN_NAME}_cov"
    )
fi

# Add gate-level simulation options
if [ "$SIM_MODE" = "gate" ] || [ "$SIM_MODE" = "timing" ]; then
    NCELAB_OPTS+=(
        -v ${TECH_LIB_DIR}/tsmc18.v
        -sdf_cmd_file "${WORK_DIR}/sdf_cmd.txt"
    )
fi

# Elaborate
log_info "Elaborating ${TB_MODULE}..."
ncelab "${NCELAB_OPTS[@]}" worklib.${TB_MODULE}:module \
    >> "${LOGS_DIR}/ncelab.log" 2>&1

if [ $? -ne 0 ]; then
    log_error "Elaboration failed. Check ${LOGS_DIR}/ncelab.log"
    exit 1
fi
log_info "Elaboration successful."

# ---------------------------------------------------------------------------
# Step 3: Simulate (ncsim)
# ---------------------------------------------------------------------------
log_step "Step 3: Running simulation with ncsim"

# Common ncsim options
NCSIM_OPTS=(
    -messages
    -nologo
    -input "${SCRIPT_DIR}/run_ncsim.tcl"
    -run
)

# Add coverage simulation flags
if [ "$COVERAGE" = "yes" ]; then
    NCSIM_OPTS+=(
        -covoverwrite
        -coverage all
        -covworkdir "${WORK_DIR}/cov_work"
    )
fi

# Add SDF annotation for timing simulation
if [ "$SIM_MODE" = "timing" ]; then
    NCSIM_OPTS+=(
        -sdf_cmd_file "${WORK_DIR}/sdf_cmd.txt"
    )
fi

# Run simulation
log_info "Running simulation (duration: ${SIM_TIME})..."
ncsim "${NCSIM_OPTS[@]}" worklib.${TB_MODULE}:snap \
    >> "${LOGS_DIR}/ncsim.log" 2>&1

SIM_EXIT_CODE=$?

if [ $SIM_EXIT_CODE -ne 0 ]; then
    log_error "Simulation failed with exit code $SIM_EXIT_CODE. Check ${LOGS_DIR}/ncsim.log"
    exit 1
fi
log_info "Simulation completed successfully."

# ---------------------------------------------------------------------------
# Step 4: Coverage Analysis
# ---------------------------------------------------------------------------
if [ "$COVERAGE" = "yes" ]; then
    log_step "Step 4: Coverage Analysis"

    log_info "Merging coverage data..."
    covmerge -outdir "${WORK_DIR}/cov_work/merged" \
        "${WORK_DIR}/cov_work/${DESIGN_NAME}_cov/test.vdb" \
        >> "${LOGS_DIR}/covmerge.log" 2>&1

    log_info "Generating coverage reports..."
    covreport -type all \
        -outdir "${REPORTS_DIR}/coverage" \
        -format text \
        -html \
        "${WORK_DIR}/cov_work/merged" \
        >> "${LOGS_DIR}/covreport.log" 2>&1

    log_info "Coverage report generated at: ${REPORTS_DIR}/coverage"

    # Extract coverage summary
    if [ -f "${REPORTS_DIR}/coverage/summary.txt" ]; then
        log_info "Coverage Summary:"
        head -20 "${REPORTS_DIR}/coverage/summary.txt"
    fi
fi

# ---------------------------------------------------------------------------
# Step 5: Generate Simulation Report
# ---------------------------------------------------------------------------
log_step "Step 5: Generating simulation report"

REPORT_FILE="${REPORTS_DIR}/sim_report.txt"

cat > "$REPORT_FILE" << EOF
=====================================================================
CNN Accelerator Simulation Report
=====================================================================
Design Name     : ${DESIGN_NAME}
Simulation Mode : ${SIM_MODE}
Start Time      : $(date)
Random Seed     : ${SEED}
Simulation Time : ${SIM_TIME}
Coverage        : ${COVERAGE}
Waveform        : ${WAVEFORM}
---------------------------------------------------------------------

RTL Files Compiled:
EOF

for file in "${RTL_FILES[@]}"; do
    echo "  [file exists $file && echo 'OK' || echo 'MISSING'] $(basename "$file")" >> "$REPORT_FILE"
done

cat >> "$REPORT_FILE" << EOF
---------------------------------------------------------------------

Testbench Files:
EOF

for file in "${TB_FILES[@]}"; do
    echo "  [ -f "$file" ] && echo '  OK' || echo '  MISSING' $(basename "$file")" >> "$REPORT_FILE"
done

cat >> "$REPORT_FILE" << EOF
---------------------------------------------------------------------

Simulation Status: $([ $SIM_EXIT_CODE -eq 0 ] && echo "PASSED" || echo "FAILED")
Coverage Status  : $([ "$COVERAGE" = "yes" ] && echo "Generated" || echo "Not enabled")

=====================================================================
EOF

log_info "Simulation report written to: ${REPORT_FILE}"

# ---------------------------------------------------------------------------
# Final Summary
# ---------------------------------------------------------------------------
log_step "Simulation Complete"

if [ $SIM_EXIT_CODE -eq 0 ]; then
    log_info ">>> SIMULATION PASSED <<<"
else
    log_error ">>> SIMULATION FAILED <<<"
    exit 1
fi

echo ""
echo "Output Files:"
echo "  Waveform   : ${WORK_DIR}/shm/${DESIGN_NAME}.shm"
echo "  Coverage   : ${REPORTS_DIR}/coverage/"
echo "  Sim Report : ${REPORT_FILE}"
echo "  Logs       : ${LOGS_DIR}/"

exit 0
