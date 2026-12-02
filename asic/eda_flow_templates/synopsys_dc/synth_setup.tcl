#=============================================================================
# CNN Accelerator - Synopsys Design Compiler Setup
# Technology: Generic 180nm CMOS / TSMC18
# Purpose: Define technology libraries, search paths, and DC environment
#=============================================================================

# ---------------------------------------------------------------------------
# Project Variables
# ---------------------------------------------------------------------------
set DESIGN_NAME       "cnn_accel_top"
set TECH_NAME         "tsmc18"          ;# Technology node identifier
set CORNER            "typical"         ;# Process corner: typical|fast|slow

# ---------------------------------------------------------------------------
# Directory Paths
# ---------------------------------------------------------------------------
set EDA_FLOW_DIR      "[file dirname [file normalize [info script]]]/.."
set RTL_DIR           "$EDA_FLOW_DIR/../rtl"
set WORK_DIR          "$EDA_FLOW_DIR/work"
set REPORTS_DIR       "$EDA_FLOW_DIR/reports"
set LOGS_DIR          "$EDA_FLOW_DIR/logs"

# ---------------------------------------------------------------------------
# Technology Library Paths
# Adjust these paths to match your local installation
# ---------------------------------------------------------------------------
set TECH_LIB_DIR      $env(TECH_LIB_DIR)

# Standard cell libraries (DB format for DC)
set TARGET_LIBRARY    "$TECH_LIB_DIR/${TECH_NAME}_fast.db \
                       $TECH_LIB_DIR/${TECH_NAME}_typical.db \
                       $TECH_LIB_DIR/${TECH_NAME}_slow.db"

# Link library includes target + any macro/IP libraries
set LINK_LIBRARY      "$TARGET_LIBRARY \
                       $TECH_LIB_DIR/${TECH_NAME}_io.db \
                       $TECH_LIB_DIR/${TECH_NAME}_ram.db \
                       $TECH_LIB_DIR/${TECH_NAME}_rom.db"

# Symbol library for schematic view
set SYMBOL_LIBRARY    "$TECH_LIB_DIR/${TECH_NAME}.sdb"

# Synthetic library for DW (DesignWare) components
set SYNTHETIC_LIBRARY "standard.sldb \
                       dw_foundation.sldb"

# ---------------------------------------------------------------------------
# Search Paths
# ---------------------------------------------------------------------------
set SEARCH_PATH       "$RTL_DIR \
                       $WORK_DIR \
                       $TECH_LIB_DIR \
                       $SYNOPSYS_HOME/libraries/syn \
                       $SYNOPSYS_HOME/dw/sim_ver"

# ---------------------------------------------------------------------------
# Apply DC Environment Settings
# ---------------------------------------------------------------------------

# Set search path
set_app_var search_path [concat $SEARCH_PATH [get_app_var search_path]]

# Set target library (used for mapping)
set_app_var target_library $TARGET_LIBRARY

# Set link library (used for resolving references)
set_app_var link_library [concat "*" $LINK_LIBRARY $SYNTHETIC_LIBRARY]

# Set symbol library
set_app_var symbol_library $SYMBOL_LIBRARY

# Set synthetic library
set_app_var synthetic_library $SYNTHETIC_LIBRARY

# ---------------------------------------------------------------------------
# Design Compiler Operating Variables
# ---------------------------------------------------------------------------

# Use consolidated lib mode for better QoR
set_app_var use_consolidated_lib_mode true

# Enable HDL compilation of DesignWare components
set_app_var hdlin_translate_off_skip_text true
set_app_var hdlin_enable_viptl true
set_app_var hdlin_auto_save_templates true

# Turn on auto wire load selection
set_app_var auto_wire_load_selection true

# Set wire load mode: enclosed | segmented | top
set_app_var wire_load_mode "enclosed"

# Enable more aggressive optimization
set_app_var compile_enable_constant_propagation_with_no_boundary_opt true

# Ensure proper handling of dont_touch
set_app_var dont_touch_preserves_object_type true

# Turn on compile pipeline design
set_app_var compile_pipeline_design true

# ---------------------------------------------------------------------------
# DesignWare Settings
# ---------------------------------------------------------------------------

# Prefer DesignWare components over generic implementation
set_app_var dw_prefer_mc_inside true

# Use DesignWare foundation library
set_app_var synthetic_library [list "dw_foundation.sldb"]

# ---------------------------------------------------------------------------
# Verilog Reading Options
# ---------------------------------------------------------------------------
set_app_var hdlin_infer_multibit "all"
set_app_var hdlin_mux_no_limit true
set_app_var verilogout_no_tri true
set_app_var verilogout_show_unconnected_pins true
set_app_var verilogout_equation false

# ---------------------------------------------------------------------------
# Output Directories (create if they don't exist)
# ---------------------------------------------------------------------------
file mkdir $WORK_DIR
file mkdir $REPORTS_DIR
file mkdir $LOGS_DIR

# ---------------------------------------------------------------------------
# Print Setup Summary
# ---------------------------------------------------------------------------
echo "============================================"
echo "  Synopsys DC Setup Summary"
echo "============================================"
echo "  Design Name    : $DESIGN_NAME"
echo "  Technology     : $TECH_NAME"
echo "  Process Corner : $CORNER"
echo "  RTL Directory  : $RTL_DIR"
echo "  Work Directory : $WORK_DIR"
echo "  Reports Dir    : $REPORTS_DIR"
echo "  Target Library : $TARGET_LIBRARY"
echo "  Link Library   : $LINK_LIBRARY"
echo "============================================"

# Return design name for use in synthesis script
return $DESIGN_NAME
