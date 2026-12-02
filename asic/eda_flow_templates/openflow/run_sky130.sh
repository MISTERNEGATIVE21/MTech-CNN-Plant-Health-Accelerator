#!/bin/bash
#=============================================================================
# CNN Accelerator - Open-Source EDA Flow (OpenLane / Sky130)
# Purpose: Complete ASIC flow using open-source tools
# Tools: Yosys, OpenROAD, Magic, Netgen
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
CLOCK_PERIOD="10.0"    # ns (100 MHz)

# Directory paths
RTL_DIR="${PROJECT_DIR}/rtl"
WORK_DIR="${EDA_FLOW_DIR}/work/openlane"
LOGS_DIR="${EDA_FLOW_DIR}/logs"
REPORTS_DIR="${EDA_FLOW_DIR}/reports"

# OpenLane / PDK paths
OPENLANE_HOME="${OPENLANE_HOME:-/tools/openlane}"
PDK_ROOT="${PDK_ROOT:-/tools/sky130_pdk}"
SKY130_PDK="${SKY130_PDK:-$PDK_ROOT/sky130A}"

# Tool paths
YOSYS_CMD="yosys"
OPENROAD_CMD="openroad"
MAGIC_CMD="magic"
NETGEN_CMD="netgen"

# Flow control
RUN_SYNTHESIS="yes"
RUN_FLOORPLAN="yes"
RUN_PLACEMENT="yes"
RUN_CTS="yes"
RUN_ROUTING="yes"
RUN_DRC="yes"
RUN_LVS="yes"
RUN_GDS_EXPORT="yes"

# ---------------------------------------------------------------------------
# Utility Functions
# ---------------------------------------------------------------------------
log_info() {
    echo -e "\033[32m[INFO]\033[0m  $(date '+%H:%M:%S') $1"
}

log_warn() {
    echo -e "\033[33m[WARN]\033[0m  $(date '+%H:%M:%S') $1"
}

log_error() {
    echo -e "\033[31m[ERROR]\033[0m $(date '+%H:%M:%S') $1" >&2
}

log_step() {
    echo ""
    echo -e "\033[36m============================================"
    echo "  $1"
    echo -e "============================================\033[0m"
}

check_tool() {
    if ! command -v "$1" &> /dev/null; then
        log_error "Tool '$1' not found in PATH. Please install it."
        exit 1
    fi
    log_info "Found tool: $1"
}

check_file() {
    if [ ! -f "$1" ]; then
        log_error "Required file not found: $1"
        exit 1
    fi
}

# ---------------------------------------------------------------------------
# Parse Arguments
# ---------------------------------------------------------------------------
while [[ $# -gt 0 ]]; do
    case "$1" in
        --skip-synth)    RUN_SYNTHESIS="no";   shift ;;
        --skip-fp)       RUN_FLOORPLAN="no";   shift ;;
        --skip-place)    RUN_PLACEMENT="no";   shift ;;
        --skip-cts)      RUN_CTS="no";         shift ;;
        --skip-route)    RUN_ROUTING="no";     shift ;;
        --skip-drc)      RUN_DRC="no";         shift ;;
        --skip-lvs)      RUN_LVS="no";         shift ;;
        --skip-gds)      RUN_GDS_EXPORT="no";  shift ;;
        --all)           shift ;;  # Run all steps
        --help)
            echo "Usage: $0 [options]"
            echo "  --skip-synth    Skip synthesis"
            echo "  --skip-fp       Skip floorplanning"
            echo "  --skip-place    Skip placement"
            echo "  --skip-cts      Skip clock tree synthesis"
            echo "  --skip-route    Skip routing"
            echo "  --skip-drc      Skip DRC check"
            echo "  --skip-lvs      Skip LVS check"
            echo "  --skip-gds      Skip GDSII export"
            echo "  --all           Run all steps (default)"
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

# Check essential tools
check_tool "$YOSYS_CMD"
check_tool "$OPENROAD_CMD"
check_tool "$MAGIC_CMD"
check_tool "$NETGEN_CMD"

# Check PDK
if [ ! -d "$SKY130_PDK" ]; then
    log_error "Sky130 PDK not found at: $SKY130_PDK"
    log_error "Set SKY130_PDK environment variable to the correct path."
    exit 1
fi

# Check OpenLane installation
if [ -d "$OPENLANE_HOME" ]; then
    log_info "OpenLane found at: $OPENLANE_HOME"
    USE_OPENLANE="yes"
else
    log_warn "OpenLane not found. Running tools directly."
    USE_OPENLANE="no"
fi

# Create working directories
mkdir -p "$WORK_DIR"
mkdir -p "$WORK_DIR/synthesis"
mkdir -p "$WORK_DIR/floorplan"
mkdir -p "$WORK_DIR/placement"
mkdir -p "$WORK_DIR/cts"
mkdir -p "$WORK_DIR/routing"
mkdir -p "$WORK_DIR/drc"
mkdir -p "$WORK_DIR/lvs"
mkdir -p "$WORK_DIR/gds"
mkdir -p "$LOGS_DIR"
mkdir -p "$REPORTS_DIR"

# Build RTL file list
RTL_FILES=""
for f in cnn_accel_pkg.v mac_unit.v mac_array.v activation_relu.v activation_sigmoid.v \
         pooling_max.v pooling_avg.v conv_engine.v weight_mem.v data_buffer.v \
         output_buffer.v ctrl_unit.v dma_if.v config_reg.v cnn_accel_top.v; do
    if [ -f "${RTL_DIR}/$f" ]; then
        RTL_FILES="$RTL_FILES ${RTL_DIR}/$f"
    else
        log_warn "RTL file not found: ${RTL_DIR}/$f"
    fi
done

if [ -z "$RTL_FILES" ]; then
    log_error "No RTL files found. Check RTL_DIR: $RTL_DIR"
    exit 1
fi

log_info "RTL files: $(echo $RTL_FILES | wc -w) files found"

# ---------------------------------------------------------------------------
# Step 1: Synthesis (Yosys)
# ---------------------------------------------------------------------------
if [ "$RUN_SYNTHESIS" = "yes" ]; then
    log_step "Step 1: Synthesis with Yosys"

    cat > "$WORK_DIR/synthesis/synth.ys" << 'SYNTH_SCRIPT'
# CNN Accelerator - Yosys Synthesis Script
# Target: Sky130HD

# Read Sky130 standard cell library
read_liberty -lib ${SKY130_PDK}/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib

# Read Verilog RTL
read_verilog -sv ${RTL_FILES}

# Elaborate top module
hierarchy -check -top ${DESIGN_NAME}

# High-level synthesis optimizations
proc
flatten
tribuf -logic
deminout
synth -top ${DESIGN_NAME} -flatten

# Memory mapping (map to Sky130 SRAM)
# memory_map

# Optimize
opt -full
memory_collect
opt_clean

# Technology mapping for Sky130
dfflibmap -liberty ${SKY130_PDK}/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
opt

# ABC logic optimization
abc -liberty ${SKY130_PDK}/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib \
    -script +strash;scorr;ifraig;retime,{D};strash;dch,-f;map,-M,1,{D}
opt_clean

# Clean up
clean
opt -full

# Statistics
stat -liberty ${SKY130_PDK}/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib

# Write outputs
write_verilog -noattr -noexpr -nodec ${WORK_DIR}/synthesis/${DESIGN_NAME}_synth.v
write_json ${WORK_DIR}/synthesis/${DESIGN_NAME}_synth.json

# Exit
exit
SYNTH_SCRIPT

    # Substitute variables in synthesis script
    sed -i "s|\${SKY130_PDK}|${SKY130_PDK}|g" "$WORK_DIR/synthesis/synth.ys"
    sed -i "s|\${RTL_FILES}|${RTL_FILES}|g" "$WORK_DIR/synthesis/synth.ys"
    sed -i "s|\${DESIGN_NAME}|${DESIGN_NAME}|g" "$WORK_DIR/synthesis/synth.ys"
    sed -i "s|\${WORK_DIR}|${WORK_DIR}|g" "$WORK_DIR/synthesis/synth.ys"

    log_info "Running Yosys synthesis..."
    $YOSYS_CMD -c "$WORK_DIR/synthesis/synth.ys" \
        > "$LOGS_DIR/yosys_synth.log" 2>&1

    if [ $? -eq 0 ]; then
        log_info "Synthesis completed successfully."
        log_info "  Netlist: $WORK_DIR/synthesis/${DESIGN_NAME}_synth.v"
    else
        log_error "Synthesis failed. Check $LOGS_DIR/yosys_synth.log"
        exit 1
    fi
fi

# ---------------------------------------------------------------------------
# Step 2: Floorplanning (OpenROAD)
# ---------------------------------------------------------------------------
if [ "$RUN_FLOORPLAN" = "yes" ]; then
    log_step "Step 2: Floorplanning with OpenROAD"

    cat > "$WORK_DIR/floorplan/floorplan.tcl" << 'FP_SCRIPT'
# CNN Accelerator - OpenROAD Floorplanning

# Read LEF
read_lef ${SKY130_PDK}/libs.ref/sky130_fd_sc_hd/techlef/sky130_fd_sc_hd__nom.tlef
read_lef ${SKY130_PDK}/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef

# Read synthesized netlist
read_verilog ${WORK_DIR}/synthesis/${DESIGN_NAME}_synth.v
link_design ${DESIGN_NAME}

# Read SDC constraints
read_sdc ${SCRIPT_DIR}/../synopsys_dc/constraints.sdc

# Initialize floorplan
# Die area: 3000um x 2000um, core margin: 100um each side
initialize_floorplan -die_area "0 0 3000 2000" \
                     -core_area "100 100 2900 1900" \
                     -site unithd

# Place IO pins
place_pins -hor_layers met3 -ver_layers met2

# Create power rings
add_global_connection -net VDD -pin_pattern "VPWR" -power
add_global_connection -net VSS -pin_pattern "VGND" -ground

# Voltage domains
define_pdn_grid_real -name "core" \
    -voltage_domains "CORE" \
    -pins "met5" \
    -starts_with "POWER"

# Write floorplan
write_def ${WORK_DIR}/floorplan/${DESIGN_NAME}_fp.def
write_db ${WORK_DIR}/floorplan/${DESIGN_NAME}_fp.odb

exit
FP_SCRIPT

    sed -i "s|\${SKY130_PDK}|${SKY130_PDK}|g" "$WORK_DIR/floorplan/floorplan.tcl"
    sed -i "s|\${WORK_DIR}|${WORK_DIR}|g" "$WORK_DIR/floorplan/floorplan.tcl"
    sed -i "s|\${DESIGN_NAME}|${DESIGN_NAME}|g" "$WORK_DIR/floorplan/floorplan.tcl"
    sed -i "s|\${SCRIPT_DIR}|${SCRIPT_DIR}|g" "$WORK_DIR/floorplan/floorplan.tcl"

    log_info "Running OpenROAD floorplanning..."
    $OPENROAD_CMD "$WORK_DIR/floorplan/floorplan.tcl" \
        > "$LOGS_DIR/openroad_fp.log" 2>&1

    if [ $? -eq 0 ]; then
        log_info "Floorplanning completed successfully."
    else
        log_error "Floorplanning failed. Check $LOGS_DIR/openroad_fp.log"
        exit 1
    fi
fi

# ---------------------------------------------------------------------------
# Step 3: Placement (OpenROAD)
# ---------------------------------------------------------------------------
if [ "$RUN_PLACEMENT" = "yes" ]; then
    log_step "Step 3: Placement with OpenROAD"

    cat > "$WORK_DIR/placement/placement.tcl" << 'PLACE_SCRIPT'
# CNN Accelerator - OpenROAD Placement

# Read LEF
read_lef ${SKY130_PDK}/libs.ref/sky130_fd_sc_hd/techlef/sky130_fd_sc_hd__nom.tlef
read_lef ${SKY130_PDK}/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef

# Read floorplanned design
read_def ${WORK_DIR}/floorplan/${DESIGN_NAME}_fp.def

# Read SDC
read_sdc ${SCRIPT_DIR}/../synopsys_dc/constraints.sdc

# Global placement
global_placement -density 0.7 \
                -init_density_penalty 0.01 \
                -overflow 0.1

# Legalize placement
detailed_placement

# Check placement legality
check_placement

# Write placed design
write_def ${WORK_DIR}/placement/${DESIGN_NAME}_placed.def
write_db ${WORK_DIR}/placement/${DESIGN_NAME}_placed.odb

exit
PLACE_SCRIPT

    sed -i "s|\${SKY130_PDK}|${SKY130_PDK}|g" "$WORK_DIR/placement/placement.tcl"
    sed -i "s|\${WORK_DIR}|${WORK_DIR}|g" "$WORK_DIR/placement/placement.tcl"
    sed -i "s|\${DESIGN_NAME}|${DESIGN_NAME}|g" "$WORK_DIR/placement/placement.tcl"
    sed -i "s|\${SCRIPT_DIR}|${SCRIPT_DIR}|g" "$WORK_DIR/placement/placement.tcl"

    log_info "Running OpenROAD placement..."
    $OPENROAD_CMD "$WORK_DIR/placement/placement.tcl" \
        > "$LOGS_DIR/openroad_place.log" 2>&1

    if [ $? -eq 0 ]; then
        log_info "Placement completed successfully."
    else
        log_error "Placement failed. Check $LOGS_DIR/openroad_place.log"
        exit 1
    fi
fi

# ---------------------------------------------------------------------------
# Step 4: Clock Tree Synthesis (OpenROAD)
# ---------------------------------------------------------------------------
if [ "$RUN_CTS" = "yes" ]; then
    log_step "Step 4: Clock Tree Synthesis with OpenROAD"

    cat > "$WORK_DIR/cts/cts.tcl" << 'CTS_SCRIPT'
# CNN Accelerator - OpenROAD CTS

# Read LEF
read_lef ${SKY130_PDK}/libs.ref/sky130_fd_sc_hd/techlef/sky130_fd_sc_hd__nom.tlef
read_lef ${SKY130_PDK}/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef

# Read placed design
read_def ${WORK_DIR}/placement/${DESIGN_NAME}_placed.def

# Read SDC
read_sdc ${SCRIPT_DIR}/../synopsys_dc/constraints.sdc

# Clock tree synthesis
clock_tree_synthesis -root_buf "sky130_fd_sc_hd__clkbuf_16" \
                    -buf_list "sky130_fd_sc_hd__clkbuf_8 sky130_fd_sc_hd__clkbuf_4 sky130_fd_sc_hd__clkbuf_2" \
                    -max_cap 0.5 \
                    -max_slew 0.2 \
                    -sink_clustering_enable \
                    -sink_clustering_size 30 \
                    -sink_clustering_max_diameter 100

# Legalize after CTS
detailed_placement

# Write CTS result
write_def ${WORK_DIR}/cts/${DESIGN_NAME}_cts.def
write_db ${WORK_DIR}/cts/${DESIGN_NAME}_cts.odb

exit
CTS_SCRIPT

    sed -i "s|\${SKY130_PDK}|${SKY130_PDK}|g" "$WORK_DIR/cts/cts.tcl"
    sed -i "s|\${WORK_DIR}|${WORK_DIR}|g" "$WORK_DIR/cts/cts.tcl"
    sed -i "s|\${DESIGN_NAME}|${DESIGN_NAME}|g" "$WORK_DIR/cts/cts.tcl"
    sed -i "s|\${SCRIPT_DIR}|${SCRIPT_DIR}|g" "$WORK_DIR/cts/cts.tcl"

    log_info "Running OpenROAD CTS..."
    $OPENROAD_CMD "$WORK_DIR/cts/cts.tcl" \
        > "$LOGS_DIR/openroad_cts.log" 2>&1

    if [ $? -eq 0 ]; then
        log_info "CTS completed successfully."
    else
        log_error "CTS failed. Check $LOGS_DIR/openroad_cts.log"
        exit 1
    fi
fi

# ---------------------------------------------------------------------------
# Step 5: Routing (OpenROAD)
# ---------------------------------------------------------------------------
if [ "$RUN_ROUTING" = "yes" ]; then
    log_step "Step 5: Routing with OpenROAD"

    cat > "$WORK_DIR/routing/routing.tcl" << 'ROUTE_SCRIPT'
# CNN Accelerator - OpenROAD Routing

# Read LEF
read_lef ${SKY130_PDK}/libs.ref/sky130_fd_sc_hd/techlef/sky130_fd_sc_hd__nom.tlef
read_lef ${SKY130_PDK}/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef

# Read CTS design
read_def ${WORK_DIR}/cts/${DESIGN_NAME}_cts.def

# Read SDC
read_sdc ${SCRIPT_DIR}/../synopsys_dc/constraints.sdc

# Global routing
global_route -guide_file ${WORK_DIR}/routing/global_route.guide \
             -congestion_iterations 100 \
             -overflow 0.1

# Detailed routing
detailed_route -guide ${WORK_DIR}/routing/global_route.guide \
               -output_drc ${WORK_DIR}/routing/route_drc.rpt \
               -droute_end_iter 64

# Post-route optimization
repair_timing

# Fill cells
filler_placement "sky130_fd_sc_hd__fill_*"

# Write routed design
write_def ${WORK_DIR}/routing/${DESIGN_NAME}_routed.def
write_db ${WORK_DIR}/routing/${DESIGN_NAME}_routed.odb

# Extract parasitics
write_spef ${WORK_DIR}/routing/${DESIGN_NAME}.spef

# Write final netlist
write_verilog ${WORK_DIR}/routing/${DESIGN_NAME}_pnr.v

exit
ROUTE_SCRIPT

    sed -i "s|\${SKY130_PDK}|${SKY130_PDK}|g" "$WORK_DIR/routing/routing.tcl"
    sed -i "s|\${WORK_DIR}|${WORK_DIR}|g" "$WORK_DIR/routing/routing.tcl"
    sed -i "s|\${DESIGN_NAME}|${DESIGN_NAME}|g" "$WORK_DIR/routing/routing.tcl"
    sed -i "s|\${SCRIPT_DIR}|${SCRIPT_DIR}|g" "$WORK_DIR/routing/routing.tcl"

    log_info "Running OpenROAD routing..."
    $OPENROAD_CMD "$WORK_DIR/routing/routing.tcl" \
        > "$LOGS_DIR/openroad_route.log" 2>&1

    if [ $? -eq 0 ]; then
        log_info "Routing completed successfully."
    else
        log_error "Routing failed. Check $LOGS_DIR/openroad_route.log"
        exit 1
    fi
fi

# ---------------------------------------------------------------------------
# Step 6: DRC Check (Magic)
# ---------------------------------------------------------------------------
if [ "$RUN_DRC" = "yes" ]; then
    log_step "Step 6: DRC Check with Magic"

    # Create Magic DRC script
    cat > "$WORK_DIR/drc/drc.tcl" << 'DRC_SCRIPT'
# CNN Accelerator - Magic DRC Check

# Load Sky130 tech file
load ${SKY130_PDK}/libs.ref/sky130_fd_sc_hd/mag/sky130_fd_sc_hd.mag

# Read the routed design
readdef ${WORK_DIR}/routing/${DESIGN_NAME}_routed.def

# Run DRC
drc on
drc check
drc catchup

# Write DRC results
drc listall style drc > ${WORK_DIR}/drc/drc_results.txt
drc count total > ${WORK_DIR}/drc/drc_summary.txt

# Write GDSII
writegds ${WORK_DIR}/gds/${DESIGN_NAME}.gds

exit
DRC_SCRIPT

    sed -i "s|\${SKY130_PDK}|${SKY130_PDK}|g" "$WORK_DIR/drc/drc.tcl"
    sed -i "s|\${WORK_DIR}|${WORK_DIR}|g" "$WORK_DIR/drc/drc.tcl"
    sed -i "s|\${DESIGN_NAME}|${DESIGN_NAME}|g" "$WORK_DIR/drc/drc.tcl"

    log_info "Running Magic DRC..."
    $MAGIC_CMD -dnull -noconsole "$WORK_DIR/drc/drc.tcl" \
        > "$LOGS_DIR/magic_drc.log" 2>&1

    if [ $? -eq 0 ]; then
        log_info "DRC check completed."
        if [ -f "$WORK_DIR/drc/drc_summary.txt" ]; then
            log_info "DRC Summary:"
            cat "$WORK_DIR/drc/drc_summary.txt"
        fi
    else
        log_warn "DRC check had issues. Check $LOGS_DIR/magic_drc.log"
    fi
fi

# ---------------------------------------------------------------------------
# Step 7: LVS Check (Netgen)
# ---------------------------------------------------------------------------
if [ "$RUN_LVS" = "yes" ]; then
    log_step "Step 7: LVS Check with Netgen"

    # Extract SPICE netlist from layout using Magic
    cat > "$WORK_DIR/lvs/extract.tcl" << 'EXTRACT_SCRIPT'
# CNN Accelerator - Magic SPICE Extraction

load ${WORK_DIR}/gds/${DESIGN_NAME}.gds
select top cell
extract all
ext2spice lvs
ext2spice -o ${WORK_DIR}/lvs/${DESIGN_NAME}_layout.spice
exit
EXTRACT_SCRIPT

    sed -i "s|\${WORK_DIR}|${WORK_DIR}|g" "$WORK_DIR/lvs/extract.tcl"
    sed -i "s|\${DESIGN_NAME}|${DESIGN_NAME}|g" "$WORK_DIR/lvs/extract.tcl"

    log_info "Extracting SPICE netlist from layout..."
    $MAGIC_CMD -dnull -noconsole "$WORK_DIR/lvs/extract.tcl" \
        > "$LOGS_DIR/magic_extract.log" 2>&1

    # Run Netgen LVS comparison
    log_info "Running Netgen LVS..."
    $NETGEN_CMD -batch lvs \
        "$WORK_DIR/lvs/${DESIGN_NAME}_layout.spice ${DESIGN_NAME}" \
        "$WORK_DIR/synthesis/${DESIGN_NAME}_synth.v ${DESIGN_NAME}" \
        "$SKY130_PDK/libs.tech/netgen/sky130A_setup.tcl" \
        "$WORK_DIR/lvs/lvs_results.log" \
        > "$LOGS_DIR/netgen_lvs.log" 2>&1

    if [ -f "$WORK_DIR/lvs/lvs_results.log" ]; then
        log_info "LVS Results:"
        tail -20 "$WORK_DIR/lvs/lvs_results.log"
    fi
fi

# ---------------------------------------------------------------------------
# Step 8: GDSII Export
# ---------------------------------------------------------------------------
if [ "$RUN_GDS_EXPORT" = "yes" ]; then
    log_step "Step 8: GDSII Export"

    # GDSII was already generated during DRC step
    if [ -f "$WORK_DIR/gds/${DESIGN_NAME}.gds" ]; then
        log_info "GDSII already generated during DRC step."
        GDS_FILE="$WORK_DIR/gds/${DESIGN_NAME}.gds"
    else
        # Generate GDSII if not already done
        cat > "$WORK_DIR/gds/gds_export.tcl" << 'GDS_SCRIPT'
# CNN Accelerator - GDSII Export with Magic

load ${WORK_DIR}/routing/${DESIGN_NAME}_routed.def
select top cell
writegds ${WORK_DIR}/gds/${DESIGN_NAME}.gds
exit
GDS_SCRIPT

        sed -i "s|\${WORK_DIR}|${WORK_DIR}|g" "$WORK_DIR/gds/gds_export.tcl"
        sed -i "s|\${DESIGN_NAME}|${DESIGN_NAME}|g" "$WORK_DIR/gds/gds_export.tcl"

        log_info "Generating GDSII..."
        $MAGIC_CMD -dnull -noconsole "$WORK_DIR/gds/gds_export.tcl" \
            > "$LOGS_DIR/magic_gds.log" 2>&1

        GDS_FILE="$WORK_DIR/gds/${DESIGN_NAME}.gds"
    fi

    if [ -f "$GDS_FILE" ]; then
        GDS_SIZE=$(du -h "$GDS_FILE" | cut -f1)
        log_info "GDSII exported successfully."
        log_info "  File: $GDS_FILE"
        log_info "  Size: $GDS_SIZE"
    else
        log_error "GDSII export failed."
        exit 1
    fi
fi

# ---------------------------------------------------------------------------
# Final Summary
# ---------------------------------------------------------------------------
log_step "Open-Source Flow Complete"

echo ""
echo "Output Files:"
echo "  Synthesis Netlist  : $WORK_DIR/synthesis/${DESIGN_NAME}_synth.v"
echo "  Floorplan DEF      : $WORK_DIR/floorplan/${DESIGN_NAME}_fp.def"
echo "  Placed DEF         : $WORK_DIR/placement/${DESIGN_NAME}_placed.def"
echo "  CTS DEF            : $WORK_DIR/cts/${DESIGN_NAME}_cts.def"
echo "  Routed DEF         : $WORK_DIR/routing/${DESIGN_NAME}_routed.def"
echo "  SPEF               : $WORK_DIR/routing/${DESIGN_NAME}.spef"
echo "  PnR Netlist        : $WORK_DIR/routing/${DESIGN_NAME}_pnr.v"
echo "  GDSII              : $WORK_DIR/gds/${DESIGN_NAME}.gds"
echo "  DRC Results        : $WORK_DIR/drc/drc_results.txt"
echo "  LVS Results        : $WORK_DIR/lvs/lvs_results.log"
echo ""
echo "Log Files:"
echo "  Synthesis  : $LOGS_DIR/yosys_synth.log"
echo "  Floorplan  : $LOGS_DIR/openroad_fp.log"
echo "  Placement  : $LOGS_DIR/openroad_place.log"
echo "  CTS        : $LOGS_DIR/openroad_cts.log"
echo "  Routing    : $LOGS_DIR/openroad_route.log"
echo "  DRC        : $LOGS_DIR/magic_drc.log"
echo "  LVS        : $LOGS_DIR/netgen_lvs.log"
echo ""

log_info ">>> OPEN-SOURCE FLOW COMPLETE <<<"

exit 0
