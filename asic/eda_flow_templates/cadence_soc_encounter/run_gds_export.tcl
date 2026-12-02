#=============================================================================
# CNN Accelerator - Cadence SoC Encounter GDSII Export Script
# Technology: Generic 180nm CMOS
# Purpose: Export final layout to GDSII format with proper layer mapping
#=============================================================================

# ---------------------------------------------------------------------------
# Design Setup
# ---------------------------------------------------------------------------
set DESIGN_NAME "cnn_accel_top"
set EDA_FLOW_DIR "[file dirname [file dirname [file normalize [info script]]]]"
set WORK_DIR     "$EDA_FLOW_DIR/work"
set REPORTS_DIR  "$EDA_FLOW_DIR/reports"
set LAYER_MAP_DIR "$EDA_FLOW_DIR/layer_map"

# Technology library paths
set TECH_LIB_DIR $env(TECH_LIB_DIR)

echo "============================================"
echo "  CNN Accelerator GDSII Export"
echo "  Design: $DESIGN_NAME"
echo "============================================"

# ---------------------------------------------------------------------------
# Step 1: Load PnR Design
# ---------------------------------------------------------------------------

echo ">>> Step 1: Loading placed-and-routed design..."

# Load the saved PnR design
loadDesign $WORK_DIR/${DESIGN_NAME}_pnr.enc

# Verify design is loaded
if {[catch {current_design} err]} {
    echo "ERROR: Failed to load PnR design: $err"
    exit 1
}

echo "  PnR design loaded successfully."

# ---------------------------------------------------------------------------
# Step 2: Define GDSII Layer Mapping
# ---------------------------------------------------------------------------

echo ">>> Step 2: Setting up GDSII layer mapping..."

# Stream map file defines the correspondence between internal layers and GDSII layers
set STREAM_MAP_FILE "$LAYER_MAP_DIR/gds_layer_map"

# Verify stream map file exists
if {![file exists $STREAM_MAP_FILE]} {
    echo "WARNING: Stream map file not found: $STREAM_MAP_FILE"
    echo "  Using default layer mapping."
    set STREAM_MAP_FILE ""
}

# ---------------------------------------------------------------------------
# Step 3: Configure GDSII Output Parameters
# ---------------------------------------------------------------------------

echo ">>> Step 3: Configuring GDSII output parameters..."

# Set stream output options
setStreamMode -reset

# GDSII units: typically 1 micron = 1000 database units
# This maps to the standard GDSII unit resolution
setStreamMode -mapFile $STREAM_MAP_FILE \
              -outputMacros true \
              -mergeWithGdsII true \
              -outputText false \
              -caseSensitive false \
              -viaConnectOnlyInRow true \
              -dumpHierSeparate false \
              -snapToMgrid true \
              -fillCell "FILL*" \
              -diaFillCell "FILL*"

# Set GDSII database units
# 1 micron = 1000 DBU (database units) for 180nm process
setStreamMode -unit 1000

# ---------------------------------------------------------------------------
# Step 4: Merge with Standard Cell GDSII
# ---------------------------------------------------------------------------

echo ">>> Step 4: Merging with standard cell GDSII..."

# Reference cell GDSII files for merging
# This includes all standard cells, IO cells, and macro cells
set CELL_GDS_LIST [list \
    "$TECH_LIB_DIR/gds/tsmc18_stdcell.gds" \
    "$TECH_LIB_DIR/gds/tsmc18_io.gds" \
    "$TECH_LIB_DIR/gds/tsmc18_ram.gds" \
    "$TECH_LIB_DIR/gds/tsmc18_rom.gds" \
]

# Add cell GDSII references
foreach gds_file $CELL_GDS_LIST {
    if {[file exists $gds_file]} {
        echo "  Adding reference GDSII: [file tail $gds_file]"
        setStreamMode -merge $gds_file
    } else {
        echo "  WARNING: Cell GDSII not found: $gds_file"
    }
}

# ---------------------------------------------------------------------------
# Step 5: Export GDSII
# ---------------------------------------------------------------------------

echo ">>> Step 5: Exporting GDSII..."

# Output GDSII file path
set GDS_OUTPUT "$WORK_DIR/${DESIGN_NAME}.gds"

# Export GDSII stream
streamOut $GDS_OUTPUT \
          -mapFile $STREAM_MAP_FILE \
          -libName ${DESIGN_NAME}_lib \
          -structureName $DESIGN_NAME \
          -merge $CELL_GDS_LIST \
          -units 1000 \
          -mode ALL

# Verify GDSII file was created
if {[file exists $GDS_OUTPUT]} {
    set gds_size [file size $GDS_OUTPUT]
    echo "  GDSII exported successfully."
    echo "  File: $GDS_OUTPUT"
    echo "  Size: [expr {$gds_size / 1024}] KB"
} else {
    echo "ERROR: GDSII export failed. File not created."
    exit 1
}

# ---------------------------------------------------------------------------
# Step 6: Generate Stream Map File (if not exists)
# ---------------------------------------------------------------------------

echo ">>> Step 6: Verifying stream map file..."

if {![file exists "$LAYER_MAP_DIR/gds_layer_map"]} {
    echo "  Generating default stream map file..."

    set map_file [open "$LAYER_MAP_DIR/gds_layer_map" w]

    # Write layer mapping entries
    puts $map_file "# GDSII Layer Map File for CNN Accelerator (TSMC 180nm)"
    puts $map_file "# Generated automatically by GDSII export flow"
    puts $map_file "#"
    puts $map_file "# Format: <internal_layer_name> <gds_layer_number> <gds_datatype>"
    puts $map_file ""
    puts $map_file "# Active Area / Diffusion"
    puts $map_file "DIFF     1   0"
    puts $map_file "DIFFU    1   1"
    puts $map_file "DIFFP    1   2"
    puts $map_file ""
    puts $map_file "# Polysilicon"
    puts $map_file "POLY     2   0"
    puts $map_file "POLY2    2   1"
    puts $map_file ""
    puts $map_file "# N-Well / P-Well"
    puts $map_file "NWELL    3   0"
    puts $map_file "PWELL    3   1"
    puts $map_file ""
    puts $map_file "# Implant Layers"
    puts $map_file "NIMP     4   0"
    puts $map_file "PIMP     5   0"
    puts $map_file ""
    puts $map_file "# Contact"
    puts $map_file "CONT     6   0"
    puts $map_file ""
    puts $map_file "# Metal 1"
    puts $map_file "MET1     7   0"
    puts $map_file "MET1T    7   1"
    puts $map_file ""
    puts $map_file "# Via 1"
    puts $map_file "VIA1     8   0"
    puts $map_file ""
    puts $map_file "# Metal 2"
    puts $map_file "MET2     9   0"
    puts $map_file "MET2T    9   1"
    puts $map_file ""
    puts $map_file "# Via 2"
    puts $map_file "VIA2    10   0"
    puts $map_file ""
    puts $map_file "# Metal 3"
    puts $map_file "MET3    11   0"
    puts $map_file "MET3T   11   1"
    puts $map_file ""
    puts $map_file "# Via 3"
    puts $map_file "VIA3    12   0"
    puts $map_file ""
    puts $map_file "# Metal 4"
    puts $map_file "MET4    13   0"
    puts $map_file "MET4T   13   1"
    puts $map_file ""
    puts $map_file "# Via 4"
    puts $map_file "VIA4    14   0"
    puts $map_file ""
    puts $map_file "# Metal 5"
    puts $map_file "MET5    15   0"
    puts $map_file "MET5T   15   1"
    puts $map_file ""
    puts $map_file "# Via 5"
    puts $map_file "VIA5    16   0"
    puts $map_file ""
    puts $map_file "# Metal 6"
    puts $map_file "MET6    17   0"
    puts $map_file "MET6T   17   1"
    puts $map_file ""
    puts $map_file "# Passivation / Pad Opening"
    puts $map_file "PAD     20   0"
    puts $map_file ""
    puts $map_file "# Bond Pad"
    puts $map_file "BOND    21   0"
    puts $map_file ""
    puts $map_file "# Text / Label Layer"
    puts $map_file "TEXT    99   0"

    close $map_file

    echo "  Stream map file generated: $LAYER_MAP_DIR/gds_layer_map"
}

# ---------------------------------------------------------------------------
# Step 7: Generate GDSII Report
# ---------------------------------------------------------------------------

echo ">>> Step 7: Generating GDSII export report..."

set GDS_REPORT "$REPORTS_DIR/gds_export_report.txt"
set report_fh [open $GDS_REPORT w]

puts $report_fh "====================================================================="
puts $report_fh "CNN Accelerator GDSII Export Report"
puts $report_fh "====================================================================="
puts $report_fh "Design Name      : $DESIGN_NAME"
puts $report_fh "Timestamp        : [exec date]"
puts $report_fh "GDSII File       : $GDS_OUTPUT"
puts $report_fh "File Size        : [expr {[file size $GDS_OUTPUT] / 1024}] KB"
puts $report_fh "Stream Map       : $STREAM_MAP_FILE"
puts $report_fh "Database Units   : 1000 per micron"
puts $report_fh "---------------------------------------------------------------------"
puts $report_fh "Merged GDSII Files:"
foreach gds_file $CELL_GDS_LIST {
    if {[file exists $gds_file]} {
        puts $report_fh "  [file tail $gds_file] - [expr {[file size $gds_file] / 1024}] KB"
    } else {
        puts $report_fh "  [file tail $gds_file] - NOT FOUND"
    }
}
puts $report_fh "---------------------------------------------------------------------"
puts $report_fh "Layer Mapping Summary:"
puts $report_fh "  N-Well / P-Well : Layer 3"
puts $report_fh "  Diffusion       : Layer 1"
puts $report_fh "  Poly            : Layer 2"
puts $report_fh "  Metal 1-6       : Layers 7,9,11,13,15,17"
puts $report_fh "  Via 1-5         : Layers 8,10,12,14,16"
puts $report_fh "  Contact         : Layer 6"
puts $report_fh "  Pad Opening     : Layer 20"
puts $report_fh "====================================================================="

close $report_fh

echo "  GDSII report saved: $GDS_REPORT"

# ---------------------------------------------------------------------------
# Step 8: Verify GDSII Integrity
# ---------------------------------------------------------------------------

echo ">>> Step 8: Verifying GDSII integrity..."

# Stream in the GDSII to verify it's valid
if {[catch {
    streamIn $GDS_OUTPUT -mapFile $STREAM_MAP_FILE -library ${DESIGN_NAME}_verify_lib
} err]} {
    echo "WARNING: GDSII verification stream-in had issues: $err"
    echo "  This may be normal if some cell GDSII files are missing."
} else {
    echo "  GDSII integrity check passed."
}

# ---------------------------------------------------------------------------
# Final Summary
# ---------------------------------------------------------------------------

echo ""
echo "============================================"
echo "  GDSII Export Complete"
echo "============================================"
echo "  Design: $DESIGN_NAME"
echo "  GDSII File: $GDS_OUTPUT"
echo "  File Size: [expr {[file size $GDS_OUTPUT] / 1024}] KB"
echo "  Stream Map: $STREAM_MAP_FILE"
echo ""
echo "  Next Steps:"
echo "    1. Run DRC/LVS verification on the GDSII"
echo "    2. Run final timing signoff with extracted parasitics"
echo "    3. Submit GDSII to foundry for tape-out"
echo "============================================"

exit
