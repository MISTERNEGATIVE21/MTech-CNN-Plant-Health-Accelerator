#=============================================================================
# CNN Accelerator - Cadence SoC Encounter Place & Route Script
# Technology: Generic 180nm CMOS
# Purpose: Timing-driven placement, CTS, routing, optimization, DRC, export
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

# Netlist and constraints
set NETLIST_FILE "$WORK_DIR/${DESIGN_NAME}_synth.v"
set SDC_FILE     "$WORK_DIR/${DESIGN_NAME}.sdc"
set FPLAN_FILE   "$WORK_DIR/${DESIGN_NAME}.fp"
set PWR_NET      "VDD"
set GND_NET      "VSS"

echo "============================================"
echo "  CNN Accelerator Place & Route"
echo "  Design: $DESIGN_NAME"
echo "============================================"

# ---------------------------------------------------------------------------
# Step 0: Load Design and Floorplan
# ---------------------------------------------------------------------------

echo ">>> Step 0: Loading design and floorplan..."

# Load technology libraries
readLef "$TECH_LIB_DIR/tsmc18.lef"
readLef "$TECH_LIB_DIR/tsmc18_stdcell.lef"
readLef "$TECH_LIB_DIR/tsmc18_io.lef"

# Load synthesized netlist
readNetlist $NETLIST_FILE

# Load SDC constraints
readSdc $SDC_FILE

# Read capacitance table
readCapTable "$TECH_LIB_DIR/tsmc18.capTable"

# Initialize design
initDesign

# Load saved floorplan
loadFplan $FPLAN_FILE

# Connect power nets
globalNetConnect $PWR_NET -type pgpin -pin VDD -inst * -module {}
globalNetConnect $GND_NET -type pgpin -pin VSS -inst * -module {}

echo "  Design and floorplan loaded."

# ---------------------------------------------------------------------------
# Step 1: Placement (Timing-Driven)
# ---------------------------------------------------------------------------

echo ">>> Step 1: Running timing-driven placement..."

# Set placement mode
setPlaceMode -reset
setPlaceMode -congEffort medium
setPlaceMode -timingDriven true
setPlaceMode -modulePlan true
setPlaceMode -reorderScan true
setPlaceMode -placeIOPins true
setPlaceMode -checkRoute true

# Run placement
place_opt -effort medium \
          -cong_effort medium \
          -dst_wts_by_area \
          -no_legalize

# Legalize placement
legalize -effort high

# Check placement quality
checkPlace $REPORTS_DIR/check_place.rpt

# Report post-placement timing
reportTiming -outFile $REPORTS_DIR/place_timing.rpt

echo "  Placement complete."

# ---------------------------------------------------------------------------
# Step 2: Pre-CTS Optimization
# ---------------------------------------------------------------------------

echo ">>> Step 2: Running pre-CTS optimization..."

# Optimize setup timing before clock tree synthesis
optDesign -preCTS -outDir $REPORTS_DIR/pre_cts_opt \
          -setup -hold -drv -outDirReport $REPORTS_DIR

# Report timing after pre-CTS optimization
reportTiming -outFile $REPORTS_DIR/pre_cts_timing.rpt

echo "  Pre-CTS optimization complete."

# ---------------------------------------------------------------------------
# Step 3: Clock Tree Synthesis (CTS)
# ---------------------------------------------------------------------------

echo ">>> Step 3: Running clock tree synthesis..."

# Set CTS configuration
setCTSMode -engine ck \
           -maxDelay 1.5ns \
           -maxSkew 0.15ns \
           -targetSkew 0.10ns \
           -bufList {CKBD1 CKBD2 CKBD4 CKBD8 CKBD16} \
           -maxFanout 16 \
           -maxBufs 256 \
           -noOfCollapsedLevels 2 \
           -leafBufList {CKBD1 CKBD2} \
           -routingSide bottom \
           -clampDelayHShift 0.0

# Create clock tree specification
createClockTreeSpec -output $WORK_DIR/${DESIGN_NAME}.cts \
                    -bufList {CKBD1 CKBD2 CKBD4 CKBD8 CKBD16} \
                    -invList {CKINVD1 CKINVD2 CKINVD4 CKINVD8}

# Run CTS
clockDesign -specFile $WORK_DIR/${DESIGN_NAME}.cts \
            -outDir $WORK_DIR/cts_results \
            -fixedSkew

# Post-CTS optimization
optDesign -postCTS -outDir $REPORTS_DIR/post_cts_opt \
          -setup -hold -drv -outDirReport $REPORTS_DIR

# Report post-CTS timing
reportClockTree -outFile $REPORTS_DIR/cts_report.rpt
reportTiming -outFile $REPORTS_DIR/post_cts_timing.rpt

echo "  CTS complete."

# ---------------------------------------------------------------------------
# Step 4: Signal Routing
# ---------------------------------------------------------------------------

echo ">>> Step 4: Running signal routing..."

# Set routing mode
setRouteMode -reset
setRouteMode -earlyGlobalHonorGuide true
setRouteMode -earlyGlobalRouteLenConvergence 0.1
setRouteMode -globalRouteLenConvergence 0.1
setRouteMode -detailMinLength 0.5
setRouteMode -viaConnectToShape {ring stripe}
setRouteMode -drouteFixAntenna true
setRouteMode -drouteStartIteration default

# Run global routing
globalRoute -allowOverflow

# Check congestion after global routing
reportCongestion -outFile $REPORTS_DIR/gr_congestion.rpt

# Run detail routing
detailRoute

# Check routing quality
verify_drc -limit $REPORTS_DIR/drc.rpt -report $REPORTS_DIR/drc_detail.rpt

# Fix DRC violations if any
editDeleteViolatingRoute
detailRoute -incremental

echo "  Signal routing complete."

# ---------------------------------------------------------------------------
# Step 5: Power Routing
# ---------------------------------------------------------------------------

echo ">>> Step 5: Running power routing..."

# Route special nets (power/ground)
sroute -connect {corePin padPin padRing} \
       -nets "$PWR_NET $GND_NET" \
       -layerChangeRange {Metal1 Metal6} \
       -blockPinRouteWithPinWidth \
       -corePinTarget first_last_row \
       -padPinTarget first_last_row \
       -allowJogging 1 \
       -crossoverViaLayerRange {Metal1 Metal6}

# Add filler cells
addFiller -cell {FILL1 FILL2 FILL4 FILL8 FILL16 FILL32} \
          -prefix FILL \
          -markFixed

echo "  Power routing complete."

# ---------------------------------------------------------------------------
# Step 6: Post-Route Optimization
# ---------------------------------------------------------------------------

echo ">>> Step 6: Running post-route optimization..."

# Post-route optimization for setup and hold
optDesign -postRoute -outDir $REPORTS_DIR/post_route_opt \
          -setup -hold -drv -outDirReport $REPORTS_DIR \
          -reorderScan

# If timing still not met, try more aggressive optimization
set setup_slack [get_db [get_timing_paths -max_paths 1 -delay max] .slack]
if {$setup_slack < 0} {
    echo "  Setup still violated. Running aggressive optimization..."
    optDesign -postRoute -outDir $REPORTS_DIR/post_route_opt_aggr \
              -setup -hold -drv -effort high \
              -outDirReport $REPORTS_DIR \
              -utilizeGap -reorderScan
}

echo "  Post-route optimization complete."

# ---------------------------------------------------------------------------
# Step 7: DRC Check
# ---------------------------------------------------------------------------

echo ">>> Step 7: Running DRC check..."

# Verify design rules
verify_drc -limit $REPORTS_DIR/drc_final.rpt \
           -report $REPORTS_DIR/drc_final_detail.rpt

# Verify connectivity
verifyConnectivity -type regular -error 0 -report $REPORTS_DIR/connectivity.rpt

# Verify geometry
verifyGeometry -report $REPORTS_DIR/geometry.rpt

# Verify power grid
verifyPowerVia -report $REPORTS_DIR/power_via.rpt

# Antenna check
verifyProcessAntenna -report $REPORTS_DIR/antenna.rpt \
                     -antennaRatio 400

echo "  DRC checks complete."

# ---------------------------------------------------------------------------
# Step 8: Extraction
# ---------------------------------------------------------------------------

echo ">>> Step 8: Running parasitic extraction..."

# Extract parasitics
setExtractMode -reset
setExtractMode -engine postRoute \
               -effortLevel medium \
               -maxRes 50 \
               -minRes 0.1 \
               -minCapToGround 0.01 \
               -couplingThreshold 0.1

# Run RC extraction
extractRC -outfile $WORK_DIR/${DESIGN_NAME}.spef \
          -rc_corner typical

# Also extract for min/max corners
extractRC -outfile $WORK_DIR/${DESIGN_NAME}_min.spef \
          -rc_corner min
extractRC -outfile $WORK_DIR/${DESIGN_NAME}_max.spef \
          -rc_corner max

echo "  Extraction complete."

# ---------------------------------------------------------------------------
# Step 9: Post-Route Timing Analysis
# ---------------------------------------------------------------------------

echo ">>> Step 9: Running post-route timing analysis..."

# Update timing with extracted parasitics
updateTiming -rc_corner typical

# Report final timing
reportTiming -outFile $REPORTS_DIR/postroute_timing_setup.rpt -early
reportTiming -outFile $REPORTS_DIR/postroute_timing_hold.rpt -late

# Report area
reportArea -outFile $REPORTS_DIR/postroute_area.rpt

# Report power
reportPower -outFile $REPORTS_DIR/postroute_power.rpt

# Report congestion
reportCongestion -outFile $REPORTS_DIR/postroute_congestion.rpt

echo "  Timing analysis complete."

# ---------------------------------------------------------------------------
# Step 10: Save Design
# ---------------------------------------------------------------------------

echo ">>> Step 10: Saving final design..."

# Save the placed-and-routed design
saveDesign $WORK_DIR/${DESIGN_NAME}_pnr.enc

# Save netlist
saveNetlist $WORK_DIR/${DESIGN_NAME}_pnr.v

# Save SDC (post-route)
writeSdc $WORK_DIR/${DESIGN_NAME}_pnr.sdc

# Save DEF
defOut $WORK_DIR/${DESIGN_NAME}_pnr.def

# Save SPEF (already extracted in step 8)

echo "  Design saved."

# ---------------------------------------------------------------------------
# Final Summary
# ---------------------------------------------------------------------------

echo ""
echo "============================================"
echo "  Place & Route Summary"
echo "============================================"
echo "  Design: $DESIGN_NAME"
echo "  Setup WNS : [get_db [get_timing_paths -max_paths 1 -delay max] .slack]"
echo "  Hold WNS  : [get_db [get_timing_paths -max_paths 1 -delay min] .slack]"
echo ""
echo "  Output Files:"
echo "    PnR Design : $WORK_DIR/${DESIGN_NAME}_pnr.enc"
echo "    Netlist    : $WORK_DIR/${DESIGN_NAME}_pnr.v"
echo "    DEF        : $WORK_DIR/${DESIGN_NAME}_pnr.def"
echo "    SDC        : $WORK_DIR/${DESIGN_NAME}_pnr.sdc"
echo "    SPEF       : $WORK_DIR/${DESIGN_NAME}.spef"
echo "============================================"

exit
