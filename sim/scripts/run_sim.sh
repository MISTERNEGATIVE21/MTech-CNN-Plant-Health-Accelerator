#!/bin/bash
#
# run_sim.sh — Complete Verilog CNN Simulation Runner
# Uses locally-installed Icarus Verilog (no system PATH changes)
#
# Usage:
#   ./run_sim.sh              # Full pipeline: generate pixels + compile + simulate
#   ./run_sim.sh sim          # Just compile + simulate (pixels already generated)
#   ./run_sim.sh pyref        # Run Python reference simulation only
#   ./run_sim.sh compare      # Compare Python vs Verilog results
#   ./run_sim.sh clean        # Clean build artifacts
#

set -e

# ── Paths (all relative to this script's directory) ───────────
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SIM_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SIM_DIR/.." && pwd)"
BASE_DIR="$SIM_DIR"

IVERILOG="iverilog"
VVP="vvp"

VERILOG_DIR="$REPO_ROOT/rtl/behavioral_unrolled"
TB_DIR="$SIM_DIR/verilog_tb"
MEM_DIR="$SIM_DIR/weights/mem"
BUILD_DIR="$SIM_DIR/build"
SIM_DATA_DIR="$SIM_DIR/test_data/sim_data"
RESULTS_DIR="$SIM_DIR/results"

# ── Testbench selection ────────────────────────────────────────
# Use the PyTorch-style fixed testbench (feeds ALL 12288 pixels)
TESTBENCH="$TB_DIR/tb_cnn_top_pytorch_style.v"

# ── Colors ─────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

# ── Step 1: Generate test pixel files ──────────────────────────
generate_pixels() {
    echo -e "${CYAN}${BOLD}[1/4] Generating test pixel files from plant images...${NC}"
    python3 "$SIM_DIR/python_ref/generate_test_pixels.py" 3
    echo -e "${GREEN}  Pixel files generated in $SIM_DATA_DIR/${NC}"
}

# ── Step 2: Compile Verilog with Icarus Verilog ────────────────
compile() {
    echo -e "${CYAN}${BOLD}[2/4] Compiling Verilog with Icarus Verilog...${NC}"
    mkdir -p "$BUILD_DIR"

    # Copy .mem files to build directory (iverilog reads from cwd)
    cp "$MEM_DIR/"*.mem "$BUILD_DIR/"

    # Compile: only cnn_top.v + fixed testbench (sub-module stubs not needed)
    echo -e "  Compiling: cnn_top.v + tb_cnn_top_pytorch_style.v"
    "$IVERILOG" \
        -o "$BUILD_DIR/cnn_sim" \
        -g2012 \
        -I"$VERILOG_DIR" \
        "$VERILOG_DIR/cnn_top.v" \
        "$TESTBENCH" \
        2>&1 || {
        echo -e "${RED}  COMPILATION FAILED!${NC}"
        exit 1
    }

    echo -e "${GREEN}  Compilation successful: $BUILD_DIR/cnn_sim${NC}"
}

# ── Step 3: Run simulation ────────────────────────────────────
simulate() {
    echo -e "${CYAN}${BOLD}[3/4] Running simulation...${NC}"
    mkdir -p "$RESULTS_DIR"

    # Run from build dir (so $readmemh can find .mem files)
    cd "$BUILD_DIR"

    # Copy sim_data so testbench can find pixel files (uses ../sim_data/ paths)
    mkdir -p sim_data
    cp "$SIM_DATA_DIR"/*.txt sim_data/ 2>/dev/null || true
    cp "$SIM_DATA_DIR"/*.json sim_data/ 2>/dev/null || true

    echo -e "  Running VVP simulation (this may take a while for FC1 4096x64)..."
    "$VVP" cnn_sim 2>&1 | tee "$RESULTS_DIR/simulation_output.log" || {
        echo -e "${RED}  SIMULATION FAILED!${NC}"
        cd "$BASE_DIR"
        exit 1
    }

    cd "$BASE_DIR"
    echo -e "${GREEN}  Simulation complete. Log: $RESULTS_DIR/simulation_output.log${NC}"
}

# ── Step 4: Parse results ─────────────────────────────────────
parse_results() {
    echo -e "${CYAN}${BOLD}[4/4] Parsing results...${NC}"

    LOG="$RESULTS_DIR/simulation_output.log"
    if [ ! -f "$LOG" ]; then
        echo -e "${YELLOW}  No simulation log found${NC}"
        return
    fi

    echo ""
    echo -e "${BOLD}  ═══════════════════════════════════════════════════${NC}"
    echo -e "${BOLD}  VERILOG SIMULATION RESULTS:${NC}"
    echo -e "${BOLD}  ═══════════════════════════════════════════════════${NC}"

    # Extract PASS/FAIL lines
    PASS_COUNT=$(rg -c "PASS" "$LOG" 2>/dev/null || echo "0")
    FAIL_COUNT=$(rg -c "FAIL" "$LOG" 2>/dev/null || echo "0")
    TOTAL=$((PASS_COUNT + FAIL_COUNT))

    echo -e "  Passed: ${GREEN}${PASS_COUNT}${NC} / ${TOTAL}"
    echo -e "  Failed: ${RED}${FAIL_COUNT}${NC} / ${TOTAL}"

    # Show score details
    echo ""
    echo -e "  ${BOLD}Score Details:${NC}"
    rg "Score\[0\]|Score\[1\]|Predicted Class" "$LOG" 2>/dev/null | while read line; do
        echo "    $line"
    done || true

    echo -e "${BOLD}  ═══════════════════════════════════════════════════${NC}"
}

# ── Python reference simulation ───────────────────────────────
pyref() {
    echo -e "${CYAN}${BOLD}Running Python Reference Simulation...${NC}"
    python3 "$SIM_DIR/python_ref/python_reference_sim.py" --all
}

# ── Compare Python vs Verilog ─────────────────────────────────
compare() {
    echo -e "${CYAN}${BOLD}Comparing Python Reference vs Verilog Results...${NC}"

    PY_RESULTS="$RESULTS_DIR/python_reference_results.json"
    VLOG_LOG="$RESULTS_DIR/simulation_output.log"

    if [ ! -f "$PY_RESULTS" ]; then
        echo -e "${YELLOW}  Python results not found. Run './run_sim.sh pyref' first.${NC}"
        return
    fi

    if [ ! -f "$VLOG_LOG" ]; then
        echo -e "${YELLOW}  Verilog log not found. Run './run_sim.sh sim' first.${NC}"
        return
    fi

    echo ""
    echo -e "${BOLD}  Python Reference Results:${NC}"
    python3 -c "
import json
with open('$PY_RESULTS') as f:
    results = json.load(f)
for r in results:
    status = 'PASS' if r['correct'] else 'FAIL'
    print(f\"  {r['file']}: expected={r['class_name']:10s} got={r['predicted_name']:10s} conf={r['confidence']*100:.1f}% [{status}]\")
total = len(results)
correct = sum(1 for r in results if r['correct'])
print(f'  Accuracy: {correct}/{total} ({100.0*correct/total:.1f}%)')
"

    echo ""
    echo -e "${BOLD}  Verilog Simulation Results:${NC}"
    rg "Test.*PASS|Test.*FAIL|FINAL TEST SUMMARY" "$VLOG_LOG" 2>/dev/null | while read line; do
        echo "  $line"
    done || true
}

# ── Clean ──────────────────────────────────────────────────────
clean() {
    echo -e "${YELLOW}Cleaning build artifacts...${NC}"
    rm -rf "$BUILD_DIR"
    mkdir -p "$BUILD_DIR"
    echo -e "${GREEN}  Clean complete.${NC}"
}

# ── Main ───────────────────────────────────────────────────────
case "${1:-full}" in
    full)
        generate_pixels
        compile
        simulate
        parse_results
        ;;
    sim)
        compile
        simulate
        parse_results
        ;;
    pyref)
        pyref
        ;;
    compare)
        compare
        ;;
    clean)
        clean
        ;;
    *)
        echo "Usage: $0 {full|sim|pyref|compare|clean}"
        echo "  full    - Generate pixels + compile + simulate (default)"
        echo "  sim     - Just compile + simulate"
        echo "  pyref   - Run Python reference simulation only"
        echo "  compare - Compare Python vs Verilog results"
        echo "  clean   - Remove build artifacts"
        exit 1
        ;;
esac
