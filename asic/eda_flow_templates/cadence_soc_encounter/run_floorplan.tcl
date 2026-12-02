#=============================================================================
# CNN Accelerator - Cadence SoC Encounter Floorplanning Script
# Technology: Generic 180nm CMOS
# Purpose: Define die area, core area, IO pins, power rings, blockages
#=============================================================================

# ---------------------------------------------------------------------------
# Design Setup
# ---------------------------------------------------------------------------
set DESIGN_NAME "cnn_accel_top"
set EDA_FLOW_DIR "[file dirname [file dirname [file normalize [info script]]]]"
set WORK_DIR     "$EDA_FLOW_DIR/work"
set REPORTS_DIR  "$EDA_FLOW_DIR/reports"
set LOGS_DIR     "$EDA_FLOW_DIR/logs"

# Technology library paths
set TECH_LIB_DIR $env(TECH_LIB_DIR)
set TECH_LEF     "$TECH_LIB_DIR/tsmc18.lef"
set CELL_LEF     "$TECH_LIB_DIR/tsmc18_stdcell.lef"
set IO_LEF       "$TECH_LIB_DIR/tsmc18_io.lef"
set CAP_TABLE    "$TECH_LIB_DIR/tsmc18.capTable"

# Netlist from synthesis
set NETLIST_FILE "$WORK_DIR/${DESIGN_NAME}_synth.v"
set SDC_FILE     "$WORK_DIR/${DESIGN_NAME}.sdc"
set PWR_NET      "VDD"
set GND_NET      "VSS"

echo "============================================"
echo "  CNN Accelerator Floorplanning"
echo "  Design: $DESIGN_NAME"
echo "============================================"

# ---------------------------------------------------------------------------
# Step 1: Import Design
# ---------------------------------------------------------------------------

# Set up design
setDesignMode -process 180

# Read technology LEF
readLef $TECH_LEF
readLef $CELL_LEF
readLef $IO_LEF

# Read synthesized netlist
readNetlist $NETLIST_FILE

# Read SDC constraints
readSdc $SDC_FILE

# Read capacitance table
readCapTable $CAP_TABLE

# Initialize floorplan
initDesign

# ---------------------------------------------------------------------------
# Step 2: Define Floorplan Dimensions
# ---------------------------------------------------------------------------

# Target die size: approximately 3mm x 2mm for 180nm
# Using microns for dimensions
set DIE_WIDTH   3000.0    ;# 3.0 mm
set DIE_HEIGHT  2000.0    ;# 2.0 mm

# Core margins (distance from die boundary to core area)
set CORE_MARGIN_LEFT   100.0   ;# 100 um
set CORE_MARGIN_RIGHT  100.0   ;# 100 um
set CORE_MARGIN_TOP    100.0   ;# 100 um
set CORE_MARGIN_BOTTOM 100.0   ;# 100 um

# Create floorplan
# Format: floorPlan -site <site_name> -d <width> <height> <left> <bottom> <right> <top>
floorPlan -site core -d $DIE_WIDTH $DIE_HEIGHT \
          $CORE_MARGIN_LEFT $CORE_MARGIN_BOTTOM \
          $CORE_MARGIN_RIGHT $CORE_MARGIN_TOP

echo "  Die area  : ${DIE_WIDTH}um x ${DIE_HEIGHT}um"
echo "  Core area : [expr {$DIE_WIDTH - $CORE_MARGIN_LEFT - $CORE_MARGIN_RIGHT}]um x [expr {$DIE_HEIGHT - $CORE_MARGIN_TOP - $CORE_MARGIN_BOTTOM}]um"

# Set core utilization target (around 70% for 180nm)
setUtilization -target 0.70

# ---------------------------------------------------------------------------
# Step 3: Create Module Groups (Hierarchical Floorplanning)
# ---------------------------------------------------------------------------

# Define physical groups for major blocks
# This helps guide placement for better timing and congestion

# Convolution engine group (largest block)
addInstGroup -name conv_engine_group \
    -instList {conv_engine_inst/*} \
    -region {200 200 1800 1400} \
    -type hard

# Weight memory group (SRAM macro region)
addInstGroup -name weight_mem_group \
    -instList {weight_mem_inst/*} \
    -region {1900 200 2800 800} \
    -type hard

# Data buffer group
addInstGroup -name data_buf_group \
    -instList {data_buffer_inst/*} \
    -region {1900 900 2800 1400} \
    -type hard

# Output buffer group
addInstGroup -name out_buf_group \
    -instList {output_buffer_inst/*} \
    -region {1900 1400 2800 1800} \
    -type hard

# Control unit (small, place near center)
addInstGroup -name ctrl_group \
    -instList {ctrl_unit_inst/*} \
    -region {200 1500 1200 1800} \
    -type soft

# ---------------------------------------------------------------------------
# Step 4: Place IO Pins
# ---------------------------------------------------------------------------

# Create IO pins with specified locations
# Clock pin - top center
setPinConstraint -cell $DESIGN_NAME -pin clk -edge 2 -layer Metal5 -width 0.4 -depth 0.4

# Reset pin - top left
setPinConstraint -cell $DESIGN_NAME -pin rst_n -edge 2 -layer Metal5 -width 0.4 -depth 0.4

# Data input bus - left side
setPinConstraint -cell $DESIGN_NAME -pin data_in* -edge 0 -layer Metal4 -width 0.2 -depth 0.4 -spread

# Data output bus - right side
setPinConstraint -cell $DESIGN_NAME -pin data_out* -edge 1 -layer Metal4 -width 0.2 -depth 0.4 -spread

# DMA interface - bottom
setPinConstraint -cell $DESIGN_NAME -pin dma_* -edge 3 -layer Metal4 -width 0.2 -depth 0.4 -spread

# Configuration interface - top
setPinConstraint -cell $DESIGN_NAME -pin cfg_* -edge 2 -layer Metal4 -width 0.2 -depth 0.4 -spread

# Status and interrupt pins - top right
setPinConstraint -cell $DESIGN_NAME -pin status_* -edge 2 -layer Metal4 -width 0.2 -depth 0.4 -spread
setPinConstraint -cell $DESIGN_NAME -pin irq* -edge 2 -layer Metal4 -width 0.2 -depth 0.4 -spread

# JTAG pins - bottom right
setPinConstraint -cell $DESIGN_NAME -pin tck -edge 3 -layer Metal5 -width 0.4 -depth 0.4
setPinConstraint -cell $DESIGN_NAME -pin tms -edge 3 -layer Metal5 -width 0.4 -depth 0.4
setPinConstraint -cell $DESIGN_NAME -pin tdi -edge 3 -layer Metal5 -width 0.4 -depth 0.4
setPinConstraint -cell $DESIGN_NAME -pin tdo -edge 3 -layer Metal5 -width 0.4 -depth 0.4

# Place IO pins
placePin -assign

# ---------------------------------------------------------------------------
# Step 5: Create Power Rings
# ---------------------------------------------------------------------------

# Define power nets
globalNetConnect $PWR_NET -type pgpin -pin VDD -inst * -module {}
globalNetConnect $GND_NET -type pgpin -pin VSS -inst * -module {}

# Create VDD power ring
addRing -type core_ring \
        -nets $PWR_NET \
        -layer {top Metal6 bottom Metal6 left Metal5 right Metal5} \
        -width {top 5.0 bottom 5.0 left 5.0 right 5.0} \
        -spacing {top 1.0 bottom 1.0 left 1.0 right 1.0} \
        -offset {top 2.0 bottom 2.0 left 2.0 right 2.0} \
        -center 0 \
        -threshold 0.1 \
        -jog_distance 0.1

# Create VSS power ring
addRing -type core_ring \
        -nets $GND_NET \
        -layer {top Metal6 bottom Metal6 left Metal5 right Metal5} \
        -width {top 5.0 bottom 5.0 left 5.0 right 5.0} \
        -spacing {top 1.0 bottom 1.0 left 1.0 right 1.0} \
        -offset {top 2.0 bottom 2.0 left 2.0 right 2.0} \
        -center 0 \
        -threshold 0.1 \
        -jog_distance 0.1

# Create power stripes (horizontal)
addStripe -nets "$PWR_NET $GND_NET" \
          -layer Metal6 \
          -direction horizontal \
          -width 3.0 \
          -spacing 1.0 \
          -start 500.0 \
          -stop 1500.0 \
          -number_of_sets 3

# Create power stripes (vertical)
addStripe -nets "$PWR_NET $GND_NET" \
          -layer Metal5 \
          -direction vertical \
          -width 3.0 \
          -spacing 1.0 \
          -start 500.0 \
          -stop 2500.0 \
          -number_of_sets 4

# Connect standard cells to power grid
sroute -connect {corePin} \
       -nets $PWR_NET $GND_NET \
       -layerChangeRange {Metal1 Metal6} \
       -blockPinRouteWithPinWidth \
       -corePinTarget first_last_row

# ---------------------------------------------------------------------------
# Step 6: Place Blockages
# ---------------------------------------------------------------------------

# Placement blockage around SRAM macros
setPlaceMode -reset
setPlaceMode -congEffort medium

# Hard blockage for SRAM macro regions
createPlaceBlockage -type hard \
    -box {1900 200 2800 800} \
    -name sram_weight_blockage

createPlaceBlockage -type hard \
    -box {1900 900 2800 1400} \
    -name sram_data_buf_blockage

# Partial blockage near IO to reduce congestion
createPlaceBlockage -type partial -density 0.5 \
    -box {50 50 200 1950} \
    -name left_io_blockage

createPlaceBlockage -type partial -density 0.5 \
    -box {2800 50 2950 1950} \
    -name right_io_blockage

# Routing blockage over SRAM regions on lower metal layers
createRouteBlk -layer {Metal1 Metal2 Metal3} \
    -box {1900 200 2800 800} \
    -name sram_route_blk1

createRouteBlk -layer {Metal1 Metal2 Metal3} \
    -box {1900 900 2800 1400} \
    -name sram_route_blk2

# ---------------------------------------------------------------------------
# Step 7: Save Floorplan
# ---------------------------------------------------------------------------

# Save floorplan to file
saveFplan $WORK_DIR/${DESIGN_NAME}.fp

# Save design in SoC Encounter format
saveDesign $WORK_DIR/${DESIGN_NAME}_floorplan.enc

# Generate floorplan report
reportFloorplan -outFile $REPORTS_DIR/floorplan.rpt

# Summary
echo ""
echo "============================================"
echo "  Floorplan Summary"
echo "============================================"
echo "  Die Size       : ${DIE_WIDTH}um x ${DIE_HEIGHT}um"
echo "  Core Utilization: [getUtilization]"
echo "  IO Pins        : [expr {[llength [getPinConstraint -cell $DESIGN_NAME -pin *]]}]"
echo "  Power Rings    : VDD, VSS"
echo "  Power Stripes  : Metal5 (V), Metal6 (H)"
echo "  Blockages      : SRAM, IO regions"
echo ""
echo "  Output Files:"
echo "    Floorplan   : $WORK_DIR/${DESIGN_NAME}.fp"
echo "    Enc Design  : $WORK_DIR/${DESIGN_NAME}_floorplan.enc"
echo "    Report      : $REPORTS_DIR/floorplan.rpt"
echo "============================================"

# Exit
exit
