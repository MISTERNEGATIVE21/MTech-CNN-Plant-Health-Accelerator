#!/bin/bash
#=============================================================================
# CNN Accelerator - Complete EDA Flow Master Script
# Purpose: Execute the full ASIC design flow from RTL to GDSII
# Flow: Lint → Synthesis → Formality → DFT → Floorplan → PnR → STA → DRC/LVS → GDSII
#=============================================================================

set -e  # Exit on error

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
DESIGN_NAME="cnn_accel_top"

# Directory paths
RTL_DIR="${PROJECT_DIR}/rtl"
WORK_DIR="${SCRIPT_DIR}/work"
LOGS_DIR="${SCRIPT_DIR}/logs"
REPORTS_DIR="${SCRIPT_DIR}/reports"

# Flow selection
FLOW="commercial"      # commercial | opensource
DRY_RUN="no"           # yes | no
STEP="all"             # all | lint | synth | formal | dft | fp | pnr | sta | drc_lvs | gds | report
CONTINUE_ON_ERROR="no" # yes | no

# Technology
TECH_LIB_DIR="${TECH_LIB_DIR:-/tools/tech_libs/tsmc18}"

# ---------------------------------------------------------------------------
# Color Definitions for Output
# ---------------------------------------------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'  # No Color

# ---------------------------------------------------------------------------
# Utility Functions
# ---------------------------------------------------------------------------
log_info() {
    echo -e "${GREEN}[INFO]${NC}  $(date '+%H:%M:%S') $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC}  $(date '+%H:%M:%S') $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $(date '+%H:%M:%S') $1" >&2
}

log_step() {
    echo ""
    echo -e "${CYAN}============================================"
    echo -e "  $1"
    echo -e "============================================${NC}"
}

log_success() {
    echo -e "${GREEN}  >>> $1 <<<${NC}"
}

log_fail() {
    echo -e "${RED}  >>> $1 <<<${NC}"
}

show_progress() {
    local step_num=$1
    local total_steps=$2
    local step_name=$3
    local percent=$((step_num * 100 / total_steps))
    local filled=$((percent / 2))
    local empty=$((50 - filled))

    printf "\r${BLUE}Progress:${NC} ["
    printf "%${filled}s" | tr ' ' '='
    printf "%${empty}s" | tr ' ' ' '
    printf "] %3d%% Step %d/%d: %s" "$percent" "$step_num" "$total_steps" "$step_name"
    echo ""
}

# ---------------------------------------------------------------------------
# Parse Command Line Arguments
# ---------------------------------------------------------------------------
while [[ $# -gt 0 ]]; do
    case "$1" in
        --flow)
            FLOW="$2"
            shift 2
            ;;
        --step)
            STEP="$2"
            shift 2
            ;;
        --dry-run)
            DRY_RUN="yes"
            shift
            ;;
        --continue)
            CONTINUE_ON_ERROR="yes"
            shift
            ;;
        --help|-h)
            echo "CNN Accelerator EDA Flow"
            echo "========================"
            echo ""
            echo "Usage: $0 [options]"
            echo ""
            echo "Options:"
            echo "  --flow FLOW     Flow type: commercial|opensource (default: commercial)"
            echo "  --step STEP     Run specific step (default: all)"
            echo "                  Steps: lint, synth, formal, dft, fp, pnr, sta, drc_lvs, gds, report"
            echo "  --dry-run       Show steps without executing"
            echo "  --continue      Continue on error (don't stop)"
            echo "  --help          Show this help message"
            echo ""
            echo "Examples:"
            echo "  $0 --flow commercial              # Full commercial flow"
            echo "  $0 --flow opensource              # Full open-source flow"
            echo "  $0 --step synth                   # Run synthesis only"
            echo "  $0 --dry-run                      # Preview flow steps"
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            exit 1
            ;;
    esac
done

# ---------------------------------------------------------------------------
# Pre-flight Setup
# ---------------------------------------------------------------------------
TOTAL_STEPS=10

# Create directories
mkdir -p "$WORK_DIR" "$LOGS_DIR" "$REPORTS_DIR"

# Flow tracking
FLOW_STATUS=()
STEP_COUNT=0
ERROR_COUNT=0

# Record start time
FLOW_START_TIME=$(date +%s)

echo ""
echo -e "${BOLD}============================================"
echo "  CNN Accelerator - Full EDA Flow"
echo "  Design: $DESIGN_NAME"
echo "  Flow: $FLOW"
echo -e "============================================${NC}"
echo ""

# ---------------------------------------------------------------------------
# Step 1: RTL Lint Check
# ---------------------------------------------------------------------------
STEP_COUNT=$((STEP_COUNT + 1))
show_progress $STEP_COUNT $TOTAL_STEPS "RTL Lint Check"

if [[ "$STEP" == "all" || "$STEP" == "lint" ]]; then
    log_step "Step 1: RTL Lint Check"

    if [[ "$DRY_RUN" == "yes" ]]; then
        log_info "DRY RUN: Would run lint check"
        FLOW_STATUS+=("lint:DRY_RUN")
    else
        # Check if lint tool is available
        if command -v spyglass &> /dev/null; then
            log_info "Running SpyGlass lint check..."
            spyglass -project cnn_accel -design cnn_accel_top \
                -verilog_filelist "${RTL_DIR}/filelist.f" \
                -goal lint/lint_rtl \
                -batch > "${LOGS_DIR}/lint.log" 2>&1

            if [ $? -eq 0 ]; then
                log_success "Lint check PASSED"
                FLOW_STATUS+=("lint:PASS")
            else
                log_fail "Lint check FAILED"
                FLOW_STATUS+=("lint:FAIL")
                ERROR_COUNT=$((ERROR_COUNT + 1))
                if [[ "$CONTINUE_ON_ERROR" != "yes" ]]; then
                    exit 1
                fi
            fi
        elif command -v verilog_lint &> /dev/null; then
            log_info "Running Verilog lint..."
            verilog_lint -f "${RTL_DIR}/filelist.f" > "${LOGS_DIR}/lint.log" 2>&1

            if [ $? -eq 0 ]; then
                log_success "Lint check PASSED"
                FLOW_STATUS+=("lint:PASS")
            else
                log_warn "Lint check had warnings"
                FLOW_STATUS+=("lint:WARN")
            fi
        else
            log_warn "No lint tool found. Skipping lint check."
            log_info "Install SpyGlass or verilog_lint for RTL linting."
            FLOW_STATUS+=("lint:SKIP")
        fi
    fi
fi

# ---------------------------------------------------------------------------
# Step 2: Synthesis (Design Compiler)
# ---------------------------------------------------------------------------
STEP_COUNT=$((STEP_COUNT + 1))
show_progress $STEP_COUNT $TOTAL_STEPS "Synthesis"

if [[ "$STEP" == "all" || "$STEP" == "synth" ]]; then
    log_step "Step 2: Synthesis (Design Compiler)"

    if [[ "$DRY_RUN" == "yes" ]]; then
        log_info "DRY RUN: Would run DC synthesis"
        FLOW_STATUS+=("synth:DRY_RUN")
    elif [[ "$FLOW" == "commercial" ]]; then
        if command -v dc_shell &> /dev/null; then
            log_info "Running Synopsys Design Compiler synthesis..."
            export TECH_LIB_DIR
            dc_shell -f "${SCRIPT_DIR}/synopsys_dc/run_synth.tcl" \
                > "${LOGS_DIR}/synth.log" 2>&1

            if [ $? -eq 0 ]; then
                log_success "Synthesis PASSED"
                FLOW_STATUS+=("synth:PASS")
            else
                log_fail "Synthesis FAILED"
                FLOW_STATUS+=("synth:FAIL")
                ERROR_COUNT=$((ERROR_COUNT + 1))
                if [[ "$CONTINUE_ON_ERROR" != "yes" ]]; then
                    exit 1
                fi
            fi
        else
            log_warn "Design Compiler not found. Skipping synthesis."
            FLOW_STATUS+=("synth:SKIP")
        fi
    else
        # Open-source: Yosys
        log_info "Running open-source synthesis (Yosys)..."
        bash "${SCRIPT_DIR}/openflow/run_sky130.sh" --skip-fp --skip-place --skip-cts \
             --skip-route --skip-drc --skip-lvs --skip-gds \
             > "${LOGS_DIR}/synth.log" 2>&1

        if [ $? -eq 0 ]; then
            log_success "Synthesis PASSED"
            FLOW_STATUS+=("synth:PASS")
        else
            log_fail "Synthesis FAILED"
            FLOW_STATUS+=("synth:FAIL")
            ERROR_COUNT=$((ERROR_COUNT + 1))
            if [[ "$CONTINUE_ON_ERROR" != "yes" ]]; then
                exit 1
            fi
        fi
    fi
fi

# ---------------------------------------------------------------------------
# Step 3: Equivalence Check (Formality)
# ---------------------------------------------------------------------------
STEP_COUNT=$((STEP_COUNT + 1))
show_progress $STEP_COUNT $TOTAL_STEPS "Equivalence Check"

if [[ "$STEP" == "all" || "$STEP" == "formal" ]]; then
    log_step "Step 3: Equivalence Check (Formality)"

    if [[ "$DRY_RUN" == "yes" ]]; then
        log_info "DRY RUN: Would run Formality"
        FLOW_STATUS+=("formal:DRY_RUN")
    elif [[ "$FLOW" == "commercial" ]]; then
        if command -v fm_shell &> /dev/null; then
            log_info "Running Synopsys Formality..."
            export TECH_LIB_DIR
            fm_shell -f "${SCRIPT_DIR}/verification/run_formal.tcl" \
                > "${LOGS_DIR}/formal.log" 2>&1

            if [ $? -eq 0 ]; then
                log_success "Equivalence check PASSED"
                FLOW_STATUS+=("formal:PASS")
            else
                log_fail "Equivalence check FAILED"
                FLOW_STATUS+=("formal:FAIL")
                ERROR_COUNT=$((ERROR_COUNT + 1))
                if [[ "$CONTINUE_ON_ERROR" != "yes" ]]; then
                    exit 1
                fi
            fi
        else
            log_warn "Formality not found. Skipping equivalence check."
            FLOW_STATUS+=("formal:SKIP")
        fi
    else
        log_warn "No open-source equivalence checker available. Skipping."
        FLOW_STATUS+=("formal:SKIP")
    fi
fi

# ---------------------------------------------------------------------------
# Step 4: DFT Insertion (DFT Compiler)
# ---------------------------------------------------------------------------
STEP_COUNT=$((STEP_COUNT + 1))
show_progress $STEP_COUNT $TOTAL_STEPS "DFT Insertion"

if [[ "$STEP" == "all" || "$STEP" == "dft" ]]; then
    log_step "Step 4: DFT Insertion (DFT Compiler)"

    if [[ "$DRY_RUN" == "yes" ]]; then
        log_info "DRY RUN: Would run DFT insertion"
        FLOW_STATUS+=("dft:DRY_RUN")
    elif [[ "$FLOW" == "commercial" ]]; then
        if command -v dc_shell &> /dev/null; then
            log_info "Running Synopsys DFT Compiler..."
            export TECH_LIB_DIR
            dc_shell -f "${SCRIPT_DIR}/verification/run_dft.tcl" \
                > "${LOGS_DIR}/dft.log" 2>&1

            if [ $? -eq 0 ]; then
                log_success "DFT insertion PASSED"
                FLOW_STATUS+=("dft:PASS")
            else
                log_fail "DFT insertion FAILED"
                FLOW_STATUS+=("dft:FAIL")
                ERROR_COUNT=$((ERROR_COUNT + 1))
                if [[ "$CONTINUE_ON_ERROR" != "yes" ]]; then
                    exit 1
                fi
            fi
        else
            log_warn "DFT Compiler not found. Skipping DFT insertion."
            FLOW_STATUS+=("dft:SKIP")
        fi
    else
        log_warn "DFT not supported in open-source flow. Skipping."
        FLOW_STATUS+=("dft:SKIP")
    fi
fi

# ---------------------------------------------------------------------------
# Step 5: Floorplanning (SoC Encounter)
# ---------------------------------------------------------------------------
STEP_COUNT=$((STEP_COUNT + 1))
show_progress $STEP_COUNT $TOTAL_STEPS "Floorplanning"

if [[ "$STEP" == "all" || "$STEP" == "fp" ]]; then
    log_step "Step 5: Floorplanning (SoC Encounter / OpenROAD)"

    if [[ "$DRY_RUN" == "yes" ]]; then
        log_info "DRY RUN: Would run floorplanning"
        FLOW_STATUS+=("fp:DRY_RUN")
    elif [[ "$FLOW" == "commercial" ]]; then
        if command -v encounter &> /dev/null; then
            log_info "Running Cadence SoC Encounter floorplanning..."
            export TECH_LIB_DIR
            encounter -init "${SCRIPT_DIR}/cadence_soc_encounter/run_floorplan.tcl" \
                > "${LOGS_DIR}/floorplan.log" 2>&1

            if [ $? -eq 0 ]; then
                log_success "Floorplanning PASSED"
                FLOW_STATUS+=("fp:PASS")
            else
                log_fail "Floorplanning FAILED"
                FLOW_STATUS+=("fp:FAIL")
                ERROR_COUNT=$((ERROR_COUNT + 1))
                if [[ "$CONTINUE_ON_ERROR" != "yes" ]]; then
                    exit 1
                fi
            fi
        else
            log_warn "SoC Encounter not found. Skipping floorplanning."
            FLOW_STATUS+=("fp:SKIP")
        fi
    else
        log_info "Running OpenROAD floorplanning..."
        bash "${SCRIPT_DIR}/openflow/run_sky130.sh" \
             --skip-synth --skip-place --skip-cts --skip-route --skip-drc --skip-lvs --skip-gds \
             > "${LOGS_DIR}/floorplan.log" 2>&1

        if [ $? -eq 0 ]; then
            log_success "Floorplanning PASSED"
            FLOW_STATUS+=("fp:PASS")
        else
            log_fail "Floorplanning FAILED"
            FLOW_STATUS+=("fp:FAIL")
            ERROR_COUNT=$((ERROR_COUNT + 1))
        fi
    fi
fi

# ---------------------------------------------------------------------------
# Step 6: Place & Route (SoC Encounter)
# ---------------------------------------------------------------------------
STEP_COUNT=$((STEP_COUNT + 1))
show_progress $STEP_COUNT $TOTAL_STEPS "Place & Route"

if [[ "$STEP" == "all" || "$STEP" == "pnr" ]]; then
    log_step "Step 6: Place & Route (SoC Encounter / OpenROAD)"

    if [[ "$DRY_RUN" == "yes" ]]; then
        log_info "DRY RUN: Would run place & route"
        FLOW_STATUS+=("pnr:DRY_RUN")
    elif [[ "$FLOW" == "commercial" ]]; then
        if command -v encounter &> /dev/null; then
            log_info "Running Cadence SoC Encounter PnR..."
            export TECH_LIB_DIR
            encounter -init "${SCRIPT_DIR}/cadence_soc_encounter/run_place_route.tcl" \
                > "${LOGS_DIR}/pnr.log" 2>&1

            if [ $? -eq 0 ]; then
                log_success "Place & Route PASSED"
                FLOW_STATUS+=("pnr:PASS")
            else
                log_fail "Place & Route FAILED"
                FLOW_STATUS+=("pnr:FAIL")
                ERROR_COUNT=$((ERROR_COUNT + 1))
                if [[ "$CONTINUE_ON_ERROR" != "yes" ]]; then
                    exit 1
                fi
            fi
        else
            log_warn "SoC Encounter not found. Skipping PnR."
            FLOW_STATUS+=("pnr:SKIP")
        fi
    else
        log_info "Running OpenROAD PnR..."
        bash "${SCRIPT_DIR}/openflow/run_sky130.sh" \
             --skip-synth --skip-drc --skip-lvs --skip-gds \
             > "${LOGS_DIR}/pnr.log" 2>&1

        if [ $? -eq 0 ]; then
            log_success "Place & Route PASSED"
            FLOW_STATUS+=("pnr:PASS")
        else
            log_fail "Place & Route FAILED"
            FLOW_STATUS+=("pnr:FAIL")
            ERROR_COUNT=$((ERROR_COUNT + 1))
        fi
    fi
fi

# ---------------------------------------------------------------------------
# Step 7: Static Timing Analysis (PrimeTime)
# ---------------------------------------------------------------------------
STEP_COUNT=$((STEP_COUNT + 1))
show_progress $STEP_COUNT $TOTAL_STEPS "Static Timing Analysis"

if [[ "$STEP" == "all" || "$STEP" == "sta" ]]; then
    log_step "Step 7: Static Timing Analysis (PrimeTime / OpenSTA)"

    if [[ "$DRY_RUN" == "yes" ]]; then
        log_info "DRY RUN: Would run STA"
        FLOW_STATUS+=("sta:DRY_RUN")
    elif [[ "$FLOW" == "commercial" ]]; then
        if command -v pt_shell &> /dev/null; then
            log_info "Running Synopsys PrimeTime STA..."
            export TECH_LIB_DIR
            pt_shell -f "${SCRIPT_DIR}/verification/run_pt.tcl" \
                > "${LOGS_DIR}/sta.log" 2>&1

            if [ $? -eq 0 ]; then
                log_success "STA PASSED"
                FLOW_STATUS+=("sta:PASS")
            else
                log_fail "STA FAILED (timing violations)"
                FLOW_STATUS+=("sta:FAIL")
                ERROR_COUNT=$((ERROR_COUNT + 1))
                if [[ "$CONTINUE_ON_ERROR" != "yes" ]]; then
                    exit 1
                fi
            fi
        else
            log_warn "PrimeTime not found. Skipping STA."
            FLOW_STATUS+=("sta:SKIP")
        fi
    else
        if command -v sta &> /dev/null; then
            log_info "Running OpenSTA..."
            sta "${SCRIPT_DIR}/verification/run_pt.tcl" \
                > "${LOGS_DIR}/sta.log" 2>&1

            if [ $? -eq 0 ]; then
                log_success "STA PASSED"
                FLOW_STATUS+=("sta:PASS")
            else
                log_fail "STA FAILED"
                FLOW_STATUS+=("sta:FAIL")
                ERROR_COUNT=$((ERROR_COUNT + 1))
            fi
        else
            log_warn "OpenSTA not found. Skipping STA."
            FLOW_STATUS+=("sta:SKIP")
        fi
    fi
fi

# ---------------------------------------------------------------------------
# Step 8: DRC/LVS Verification
# ---------------------------------------------------------------------------
STEP_COUNT=$((STEP_COUNT + 1))
show_progress $STEP_COUNT $TOTAL_STEPS "DRC/LVS Verification"

if [[ "$STEP" == "all" || "$STEP" == "drc_lvs" ]]; then
    log_step "Step 8: DRC/LVS Verification"

    if [[ "$DRY_RUN" == "yes" ]]; then
        log_info "DRY RUN: Would run DRC/LVS"
        FLOW_STATUS+=("drc_lvs:DRY_RUN")
    elif [[ "$FLOW" == "commercial" ]]; then
        if command -v calibre &> /dev/null; then
            log_info "Running Calibre DRC..."
            calibre -drc -hier -turbo \
                "${SCRIPT_DIR}/calibre/drc_rules.svrf" \
                > "${LOGS_DIR}/drc.log" 2>&1

            log_info "Running Calibre LVS..."
            calibre -lvs -hier \
                "${SCRIPT_DIR}/calibre/lvs_rules.svrf" \
                > "${LOGS_DIR}/lvs.log" 2>&1

            # Check results
            DRC_RESULT="UNKNOWN"
            LVS_RESULT="UNKNOWN"

            if [ -f "${REPORTS_DIR}/drc_summary.rpt" ]; then
                DRC_VIOLATIONS=$(rg -c "VIOLATION" "${REPORTS_DIR}/drc_summary.rpt" || echo "0")
                if [ "$DRC_VIOLATIONS" -eq 0 ]; then
                    log_success "DRC PASSED (0 violations)"
                    DRC_RESULT="PASS"
                else
                    log_fail "DRC FAILED ($DRC_VIOLATIONS violations)"
                    DRC_RESULT="FAIL"
                fi
            fi

            if [ -f "${REPORTS_DIR}/lvs_summary.rpt" ]; then
                if rg -q "LVS PASSED" "${REPORTS_DIR}/lvs_summary.rpt"; then
                    log_success "LVS PASSED"
                    LVS_RESULT="PASS"
                else
                    log_fail "LVS FAILED"
                    LVS_RESULT="FAIL"
                fi
            fi

            FLOW_STATUS+=("drc_lvs:${DRC_RESULT}_${LVS_RESULT}")
        else
            log_warn "Calibre not found. Skipping DRC/LVS."
            FLOW_STATUS+=("drc_lvs:SKIP")
        fi
    else
        # Open-source: Magic DRC + Netgen LVS
        log_info "Running Magic DRC + Netgen LVS..."
        bash "${SCRIPT_DIR}/openflow/run_sky130.sh" \
             --skip-synth --skip-fp --skip-place --skip-cts --skip-route --skip-gds \
             > "${LOGS_DIR}/drc_lvs.log" 2>&1

        if [ $? -eq 0 ]; then
            log_success "DRC/LVS completed"
            FLOW_STATUS+=("drc_lvs:PASS")
        else
            log_fail "DRC/LVS had issues"
            FLOW_STATUS+=("drc_lvs:FAIL")
            ERROR_COUNT=$((ERROR_COUNT + 1))
        fi
    fi
fi

# ---------------------------------------------------------------------------
# Step 9: GDSII Export
# ---------------------------------------------------------------------------
STEP_COUNT=$((STEP_COUNT + 1))
show_progress $STEP_COUNT $TOTAL_STEPS "GDSII Export"

if [[ "$STEP" == "all" || "$STEP" == "gds" ]]; then
    log_step "Step 9: GDSII Export"

    if [[ "$DRY_RUN" == "yes" ]]; then
        log_info "DRY RUN: Would export GDSII"
        FLOW_STATUS+=("gds:DRY_RUN")
    elif [[ "$FLOW" == "commercial" ]]; then
        if command -v encounter &> /dev/null; then
            log_info "Running GDSII export via SoC Encounter..."
            export TECH_LIB_DIR
            encounter -init "${SCRIPT_DIR}/cadence_soc_encounter/run_gds_export.tcl" \
                > "${LOGS_DIR}/gds_export.log" 2>&1

            if [ $? -eq 0 ]; then
                log_success "GDSII export PASSED"
                FLOW_STATUS+=("gds:PASS")
            else
                log_fail "GDSII export FAILED"
                FLOW_STATUS+=("gds:FAIL")
                ERROR_COUNT=$((ERROR_COUNT + 1))
                if [[ "$CONTINUE_ON_ERROR" != "yes" ]]; then
                    exit 1
                fi
            fi
        else
            log_warn "SoC Encounter not found. Skipping GDSII export."
            FLOW_STATUS+=("gds:SKIP")
        fi
    else
        log_info "Running GDSII export via Magic..."
        bash "${SCRIPT_DIR}/openflow/run_sky130.sh" \
             --skip-synth --skip-fp --skip-place --skip-cts --skip-route --skip-drc --skip-lvs \
             > "${LOGS_DIR}/gds_export.log" 2>&1

        if [ $? -eq 0 ]; then
            log_success "GDSII export PASSED"
            FLOW_STATUS+=("gds:PASS")
        else
            log_fail "GDSII export FAILED"
            FLOW_STATUS+=("gds:FAIL")
            ERROR_COUNT=$((ERROR_COUNT + 1))
        fi
    fi
fi

# ---------------------------------------------------------------------------
# Step 10: Generate Final Report
# ---------------------------------------------------------------------------
STEP_COUNT=$((STEP_COUNT + 1))
show_progress $STEP_COUNT $TOTAL_STEPS "Generate Final Report"

if [[ "$STEP" == "all" || "$STEP" == "report" ]]; then
    log_step "Step 10: Generating Final Report"

    FLOW_END_TIME=$(date +%s)
    FLOW_DURATION=$((FLOW_END_TIME - FLOW_START_TIME))
    FLOW_DURATION_MIN=$((FLOW_DURATION / 60))
    FLOW_DURATION_SEC=$((FLOW_DURATION % 60))

    # Generate comprehensive final report
    FINAL_REPORT="${REPORTS_DIR}/final_flow_report.txt"
    cat > "$FINAL_REPORT" << EOF
=====================================================================
CNN Accelerator EDA Flow - Final Report
=====================================================================
Design Name       : $DESIGN_NAME
Flow Type         : $FLOW
Start Time        : $(date -d @${FLOW_START_TIME} '+%Y-%m-%d %H:%M:%S')
End Time          : $(date '+%Y-%m-%d %H:%M:%S')
Total Duration    : ${FLOW_DURATION_MIN}m ${FLOW_DURATION_SEC}s
---------------------------------------------------------------------

STEP RESULTS
---------------------------------------------------------------------
EOF

    step_num=1
    for status in "${FLOW_STATUS[@]}"; do
        step_name=$(echo "$status" | cut -d: -f1)
        step_result=$(echo "$status" | cut -d: -f2)
        printf "  Step %2d %-15s : %s\n" "$step_num" "$step_name" "$step_result" >> "$FINAL_REPORT"
        step_num=$((step_num + 1))
    done

    cat >> "$FINAL_REPORT" << EOF
---------------------------------------------------------------------

DETAILED REPORTS
---------------------------------------------------------------------
EOF

    # List all report files
    if [ -d "$REPORTS_DIR" ]; then
        for rpt in "$REPORTS_DIR"/*.rpt "$REPORTS_DIR"/*.txt; do
            if [ -f "$rpt" ]; then
                echo "  [file tail $rpt]" >> "$FINAL_REPORT"
            fi
        done
    fi

    cat >> "$FINAL_REPORT" << EOF
---------------------------------------------------------------------

OUTPUT FILES
---------------------------------------------------------------------
EOF

    # List all output files
    if [ -d "$WORK_DIR" ]; then
        for f in "$WORK_DIR"/*.v "$WORK_DIR"/*.sdc "$WORK_DIR"/*.ddc "$WORK_DIR"/*.gds \
                 "$WORK_DIR"/*.spef "$WORK_DIR"/*.def "$WORK_DIR"/*.enc "$WORK_DIR"/*.stil \
                 "$WORK_DIR"/*.pat; do
            if [ -f "$f" ]; then
                fsize=$(du -h "$f" | cut -f1)
                echo "  $(basename "$f") ($fsize)" >> "$FINAL_REPORT"
            fi
        done
    fi

    # Determine overall status
    OVERALL_STATUS="PASS"
    for status in "${FLOW_STATUS[@]}"; do
        step_result=$(echo "$status" | cut -d: -f2)
        if [[ "$step_result" == "FAIL" ]]; then
            OVERALL_STATUS="FAIL"
            break
        fi
    done

    cat >> "$FINAL_REPORT" << EOF
---------------------------------------------------------------------

OVERALL FLOW STATUS: $OVERALL_STATUS
Total Errors: $ERROR_COUNT
=====================================================================
EOF

    # Display final summary
    echo ""
    echo -e "${BOLD}============================================"
    echo "  CNN Accelerator EDA Flow - Final Summary"
    echo -e "============================================${NC}"
    echo ""
    echo "  Flow Type   : $FLOW"
    echo "  Duration    : ${FLOW_DURATION_MIN}m ${FLOW_DURATION_SEC}s"
    echo "  Errors      : $ERROR_COUNT"
    echo ""
    echo -e "  Step Results:"
    step_num=1
    for status in "${FLOW_STATUS[@]}"; do
        step_name=$(echo "$status" | cut -d: -f1)
        step_result=$(echo "$status" | cut -d: -f2)

        case "$step_result" in
            PASS)     color=$GREEN ;;
            FAIL)     color=$RED ;;
            WARN)     color=$YELLOW ;;
            SKIP)     color=$BLUE ;;
            DRY_RUN)  color=$CYAN ;;
            *)        color=$NC ;;
        esac

        printf "    Step %2d %-15s : ${color}%s${NC}\n" "$step_num" "$step_name" "$step_result"
        step_num=$((step_num + 1))
    done

    echo ""
    if [[ "$OVERALL_STATUS" == "PASS" ]]; then
        echo -e "  ${GREEN}${BOLD}>>> OVERALL FLOW STATUS: PASS <<<${NC}"
    else
        echo -e "  ${RED}${BOLD}>>> OVERALL FLOW STATUS: FAIL <<<${NC}"
    fi

    echo ""
    echo "  Final Report : $FINAL_REPORT"
    echo "  Reports Dir  : $REPORTS_DIR"
    echo "  Logs Dir     : $LOGS_DIR"
    echo "  Work Dir     : $WORK_DIR"
    echo ""

    # Save flow status for downstream tools
    echo "$OVERALL_STATUS" > "$WORK_DIR/flow_status.txt"

    if [[ "$OVERALL_STATUS" == "FAIL" ]]; then
        exit 1
    fi
fi

exit 0
