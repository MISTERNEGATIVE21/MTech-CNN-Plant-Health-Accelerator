#!/usr/bin/env python3
"""
===============================================================================
  CNN FPGA Bitstream Builder for Plant Health Detection
===============================================================================

  Interactive script that:
    1. Asks user for Vivado installation path
    2. Asks user to select target board (Zybo Z10 or Zedboard)
    3. Organizes RTL and testbench into separate folders
    4. Generates Vivado TCL project script
    5. Runs Vivado to synthesize, implement, and generate bitstream
    6. Uses onboard LEDs to show classification result:
         Healthy   = 2 LEDs (led_result = 0010)
         Unhealthy = 1 LED  (led_result = 0001)
    7. Produces detailed log output

  Usage:
    python3 fpga_build.py                     # Interactive mode
    python3 fpga_build.py --vivado /path/to   # Skip Vivado path prompt
    python3 fpga_build.py --board zybo_z10    # Skip board prompt
    python3 fpga_build.py --sim-only          # Run simulation only (no bitstream)

  Requirements:
    - Xilinx Vivado 2018.1+ installed
    - Iverilog (for simulation testbench)
===============================================================================
"""

import os
import sys
import json
import glob
import shutil
import subprocess
import argparse
import time
from datetime import datetime
from pathlib import Path

# ============================================================
# Constants
# ============================================================
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
FPGA_DIR = os.path.dirname(SCRIPT_DIR)
REPO_ROOT = os.path.dirname(FPGA_DIR)
BASE_DIR = FPGA_DIR
RTL_DIR = os.path.join(FPGA_DIR, "rtl")
TB_DIR = os.path.join(FPGA_DIR, "tb")
CONSTRAINTS_DIR = os.path.join(FPGA_DIR, "constraints")
BOARDS_DIR = os.path.join(FPGA_DIR, "boards")
VERILOG_DIR = os.path.join(REPO_ROOT, "rtl", "behavioral_unrolled")
MEM_DIR = os.path.join(REPO_ROOT, "sim", "weights", "mem")
SIM_DATA_DIR = os.path.join(REPO_ROOT, "sim", "test_data", "sim_data")
VL_BUILD_DIR = os.path.join(REPO_ROOT, "sim", "vl_build")
BUILD_DIR = os.path.join(FPGA_DIR, "build")
LOG_DIR = os.path.join(FPGA_DIR, "logs")

# Supported boards
BOARD_CONFIGS = {
    "zybo_z10": {
        "name": "Zybo Z10",
        "part": "xc7z010-1clg400c",
        "top_module": "cnn_zybo_z10_top",
        "xdc": "constraints/zybo_z10.xdc",
        "rtl": ["rtl/cnn_zybo_z10_top.v", "rtl/cnn_fpga_top.v"],
        "clk_mhz": 125,
    },
    "zedboard": {
        "name": "Zedboard",
        "part": "xc7z020-1clg484",
        "top_module": "cnn_zedboard_top",
        "xdc": "constraints/zedboard.xdc",
        "rtl": ["rtl/cnn_zedboard_top.v", "rtl/cnn_fpga_top.v"],
        "clk_mhz": 100,
    },
}


# ============================================================
# Colors
# ============================================================
class C:
    RST = '\033[0m'
    BLD = '\033[1m'
    DIM = '\033[2m'
    RED = '\033[91m'
    GRN = '\033[92m'
    YEL = '\033[93m'
    BLU = '\033[94m'
    MAG = '\033[95m'
    CYN = '\033[96m'
    WHT = '\033[97m'


# ============================================================
# Logging
# ============================================================
class Logger:
    def __init__(self, log_dir):
        os.makedirs(log_dir, exist_ok=True)
        timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")
        self.log_file = os.path.join(log_dir, f"fpga_build_{timestamp}.log")
        self.tee_file = open(self.log_file, 'w')

    def log(self, msg, color=C.RST, prefix=""):
        line = f"{prefix}{msg}"
        print(f"{color}{line}{C.RST}")
        # Strip ANSI for log file
        import re
        clean = re.sub(r'\033\[[0-9;]*m', '', line)
        self.tee_file.write(clean + '\n')
        self.tee_file.flush()

    def header(self, msg):
        self.log(f"\n{'='*70}", C.MAG + C.BLD)
        self.log(f"  {msg}", C.MAG + C.BLD)
        self.log(f"{'='*70}", C.MAG + C.BLD)

    def step(self, msg):
        self.log(f"\n  >> {msg}", C.CYN + C.BLD)

    def info(self, msg):
        self.log(f"     {msg}", C.WHT)

    def ok(self, msg):
        self.log(f"     {C.GRN}[OK]{C.RST} {msg}", C.GRN)

    def warn(self, msg):
        self.log(f"     {C.YEL}[WARN]{C.RST} {msg}", C.YEL)

    def error(self, msg):
        self.log(f"     {C.RED}[ERROR]{C.RST} {msg}", C.RED)

    def close(self):
        self.tee_file.close()
        return self.log_file


# ============================================================
# Step 1: Ask user for Vivado path
# ============================================================
def ask_vivado_path(logger, cmd_path=None):
    """Ask user for Vivado installation path, validate it, return path."""
    logger.header("STEP 1: Vivado Path Configuration")

    if cmd_path:
        vivado_path = cmd_path
        logger.info(f"Using command-line path: {vivado_path}")
    else:
        # Try common locations
        common_paths = [
            "/tools/Xilinx/Vivado",
            "/opt/Xilinx/Vivado",
            "/usr/local/Xilinx/Vivado",
            "C:\\Xilinx\\Vivado",
        ]
        found = []
        for p in common_paths:
            if os.path.isdir(p):
                versions = [d for d in os.listdir(p) if os.path.isdir(os.path.join(p, d))]
                for v in sorted(versions, reverse=True):
                    found.append(os.path.join(p, v))

        if found:
            logger.info("Found Vivado installations:")
            for i, p in enumerate(found):
                logger.info(f"  [{i+1}] {p}")

        print(f"\n  {C.CYN}Enter the path to your Vivado installation directory.{C.RST}")
        print(f"  {C.DIM}This is the directory containing the versioned folder{C.RST}")
        print(f"  {C.DIM}e.g., /tools/Xilinx/Vivado/2023.2{C.RST}")
        if found:
            print(f"  {C.DIM}Or enter a number [1-{len(found)}] to select from above{C.RST}")

        while True:
            try:
                user_input = input(f"\n  {C.BLD}Vivado path > {C.RST}").strip()
            except (EOFError, KeyboardInterrupt):
                logger.error("User cancelled.")
                sys.exit(1)

            # Number selection
            if found and user_input.isdigit():
                idx = int(user_input) - 1
                if 0 <= idx < len(found):
                    vivado_path = found[idx]
                    break

            # Direct path
            if os.path.isdir(user_input):
                vivado_path = user_input
                break
            else:
                logger.error(f"Directory not found: {user_input}")

    # Validate: find vivado binary
    vivado_bin = os.path.join(vivado_path, "bin", "vivado")
    vivado_bat = os.path.join(vivado_path, "bin", "vivado.bat")

    if os.path.isfile(vivado_bin) or os.path.isfile(vivado_bat):
        logger.ok(f"Vivado found: {vivado_path}")
        return vivado_path
    else:
        logger.warn(f"Vivado binary not found at {vivado_path}/bin/vivado")
        logger.info("Continuing anyway - you may need to fix the path later.")
        return vivado_path


# ============================================================
# Step 2: Ask user for target board
# ============================================================
def ask_board(logger, cmd_board=None):
    """Ask user to select target board."""
    logger.header("STEP 2: Target Board Selection")

    boards = list(BOARD_CONFIGS.keys())

    if cmd_board and cmd_board in boards:
        logger.info(f"Using command-line board: {BOARD_CONFIGS[cmd_board]['name']}")
        return cmd_board

    print(f"\n  {C.CYN}Select your target FPGA board:{C.RST}")
    for i, key in enumerate(boards):
        cfg = BOARD_CONFIGS[key]
        print(f"  {C.BLD}[{i+1}]{C.RST} {cfg['name']:15}  Part: {cfg['part']}  Clock: {cfg['clk_mhz']} MHz")

    print(f"\n  {C.DIM}LED Encoding on both boards:{C.RST}")
    print(f"  {C.GRN}  Healthy   = 2 LEDs (led_result = 0010){C.RST}")
    print(f"  {C.RED}  Unhealthy = 1 LED  (led_result = 0001){C.RST}")
    print(f"  {C.YEL}  Error     = 4 LEDs (led_result = 1111){C.RST}")

    while True:
        try:
            user_input = input(f"\n  {C.BLD}Board selection [1-{len(boards)}] > {C.RST}").strip()
        except (EOFError, KeyboardInterrupt):
            logger.error("User cancelled.")
            sys.exit(1)

        if user_input.isdigit() and 1 <= int(user_input) <= len(boards):
            selected = boards[int(user_input) - 1]
            cfg = BOARD_CONFIGS[selected]
            logger.ok(f"Selected: {cfg['name']} ({cfg['part']})")
            return selected

        # Also allow name input
        if user_input.lower() in boards:
            selected = user_input.lower()
            cfg = BOARD_CONFIGS[selected]
            logger.ok(f"Selected: {cfg['name']} ({cfg['part']})")
            return selected

        logger.error(f"Invalid selection. Enter 1-{len(boards)}")


# ============================================================
# Step 3: Verify and organize project files
# ============================================================
def verify_project_files(logger, board_key):
    """Verify all required files exist and organize them."""
    logger.header("STEP 3: Verify Project Files")
    cfg = BOARD_CONFIGS[board_key]

    all_ok = True

    # Check RTL files
    logger.step("RTL Source Files")
    rtl_files = []
    for rtl_rel in cfg['rtl']:
        rtl_path = os.path.join(FPGA_DIR, rtl_rel)
        if os.path.isfile(rtl_path):
            rtl_files.append(rtl_path)
            logger.ok(f"{rtl_rel}")
        else:
            logger.error(f"MISSING: {rtl_rel}")
            all_ok = False

    # Check CNN core RTL
    cnn_core = os.path.join(VERILOG_DIR, "cnn_top_vl.v")
    if os.path.isfile(cnn_core):
        rtl_files.append(cnn_core)
        logger.ok("verilog/cnn_top_vl.v (CNN core)")
    else:
        logger.error("MISSING: verilog/cnn_top_vl.v")
        all_ok = False

    # Check constraint file
    logger.step("Constraint Files")
    xdc_path = os.path.join(FPGA_DIR, cfg['xdc'])
    if os.path.isfile(xdc_path):
        logger.ok(f"{cfg['xdc']}")
    else:
        logger.error(f"MISSING: {cfg['xdc']}")
        all_ok = False

    # Check weight .mem files (search in multiple directories)
    logger.step("Weight Files (.mem)")
    required_mems = ["conv1_weights.mem", "conv1_biases.mem",
                     "conv2_weights.mem", "conv2_biases.mem",
                     "fc1_weights.mem", "fc1_biases.mem",
                     "fc2_weights.mem", "fc2_biases.mem",
                     "sigmoid_lut.mem"]
    mem_search_dirs = [MEM_DIR, VL_BUILD_DIR, VERILOG_DIR]
    mem_files = []
    for mem in required_mems:
        found = False
        for src_dir in mem_search_dirs:
            mem_path = os.path.join(src_dir, mem)
            if os.path.isfile(mem_path):
                mem_files.append(mem_path)
                logger.ok(f"{mem} (from {os.path.relpath(src_dir, BASE_DIR)})")
                found = True
                break
        if not found:
            logger.error(f"MISSING: {mem}")
            all_ok = False

    # Check testbench files
    logger.step("Testbench Files")
    tb_files = glob.glob(os.path.join(TB_DIR, "*.v"))
    for tb in sorted(tb_files):
        logger.ok(f"tb/{os.path.basename(tb)}")
    if not tb_files:
        logger.warn("No testbench files found in fpga/tb/")

    # Check test data
    logger.step("Test Pixel Data")
    test_files = glob.glob(os.path.join(SIM_DATA_DIR, "test_*.txt"))
    logger.info(f"Found {len(test_files)} test pixel files")
    if not test_files:
        logger.warn("No test pixel files. Run interface.py first.")

    if not all_ok:
        logger.error("Some required files are missing. Cannot continue.")
        sys.exit(1)

    return rtl_files, xdc_path, mem_files


# ============================================================
# Step 4: Generate Vivado TCL project script
# ============================================================
def generate_vivado_tcl(logger, board_key, vivado_path, rtl_files, xdc_path, mem_files):
    """Generate a complete Vivado TCL script to build the project."""
    logger.header("STEP 4: Generate Vivado TCL Script")
    cfg = BOARD_CONFIGS[board_key]

    os.makedirs(BUILD_DIR, exist_ok=True)

    # Copy .mem files to build directory (Vivado needs them accessible)
    for mem in mem_files:
        dst = os.path.join(BUILD_DIR, os.path.basename(mem))
        if not os.path.exists(dst) or os.path.getmtime(mem) > os.path.getmtime(dst):
            shutil.copy2(mem, dst)
    logger.ok(f"Copied {len(mem_files)} .mem files to build directory")

    tcl_path = os.path.join(BUILD_DIR, "build_cnn.tcl")

    # Build RTL file list with absolute paths
    rtl_list = []
    for f in rtl_files:
        rtl_list.append(os.path.abspath(f))
    mem_list = [os.path.join(os.path.abspath(BUILD_DIR), os.path.basename(f)) for f in mem_files]

    tcl_content = f"""\
#=============================================================================
# Auto-Generated Vivado TCL Script for CNN Plant Health Detector
# Board: {cfg['name']} ({cfg['part']})
# Generated: {datetime.now().isoformat()}
#=============================================================================

# Project settings
set project_name    "cnn_plant_health"
set part_name       "{cfg['part']}"
set top_module      "{cfg['top_module']}"
set build_dir       "{os.path.abspath(BUILD_DIR)}"
set fpga_dir        "{os.path.abspath(FPGA_DIR)}"

# Create project
create_project $project_name $build_dir/vivado_project -part $part_name -force

# Set project properties
set_property target_language Verilog [current_project]
set_property simulator_language Verilog [current_project]
set_property default_lib work [current_project]

# Add RTL source files
add_files {{
    {' '.join(rtl_list)}
}} -force

# Add constraint files
add_files -fileset constrs_1 {{
    {os.path.abspath(xdc_path)}
}} -force

# Add memory initialization files
add_files {{
    {' '.join(mem_list)}
}} -force

# Set top module
set_property top $top_module [current_fileset]

# Update compile order
update_compile_order -fileset sources_1

# Set synthesis strategy
set_property strategy "Vivado Synthesis Defaults" [get_runs synth_1]
set_property steps.synth_design.args.directive "Default" [get_runs synth_1]
set_property steps.synth_design.args.fanout_limit 400 [get_runs synth_1]
set_property steps.synth_design.args.keep_equivalent_registers "1" [get_runs synth_1]

# Set implementation strategy
set_property strategy "Performance_Explore" [get_runs impl_1]

# Run synthesis
puts "\\n===================================================================="
puts "  RUNNING SYNTHESIS..."
puts "===================================================================="
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1

if {{[get_property STATUS [get_runs synth_1]] != "synth_design Complete!"}} {{
    puts "ERROR: Synthesis failed!"
    exit 1
}}
puts "Synthesis complete."

# Run implementation
puts "\\n===================================================================="
puts "  RUNNING IMPLEMENTATION..."
puts "===================================================================="
launch_runs impl_1 -jobs 4
wait_on_run impl_1

if {{[get_property STATUS [get_runs impl_1]] != "route_design Complete!"}} {{
    puts "ERROR: Implementation failed!"
    exit 1
}}
puts "Implementation complete."

# Generate bitstream
puts "\\n===================================================================="
puts "  GENERATING BITSTREAM..."
puts "===================================================================="
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1

if {{[get_property STATUS [get_runs impl_1]] != "write_bitstream Complete!"}} {{
    puts "ERROR: Bitstream generation failed!"
    exit 1
}}
puts "Bitstream generated successfully!"

# Copy bitstream to build directory
set bit_file [get_property DIRECTORY [current_run]]/[get_property BITSTREAM.GENERAL.COMPRESS [current_run]]
set final_bit "$build_dir/$top_module.bit"
file copy -force [glob -nocomplain $build_dir/vivado_project/$project_name.runs/impl_1/*.bit] $final_bit

# Generate utilization report
puts "\\n===================================================================="
puts "  UTILIZATION REPORT"
puts "===================================================================="
report_utilization -hierarchical -hierarchical_depth 3 -file $build_dir/utilization_report.txt

# Generate timing report
report_timing_summary -file $build_dir/timing_report.txt

puts "\\n===================================================================="
puts "  BUILD COMPLETE!"
puts "  Bitstream: $final_bit"
puts "===================================================================="

# Open implemented design for review (optional)
# open_impl_design

exit 0
"""

    with open(tcl_path, 'w') as f:
        f.write(tcl_content)

    logger.ok(f"TCL script generated: {tcl_path}")
    logger.info(f"  Project:  {cfg['name']}")
    logger.info(f"  Part:     {cfg['part']}")
    logger.info(f"  Top:      {cfg['top_module']}")
    logger.info(f"  RTL:      {len(rtl_files)} files")
    logger.info(f"  Mem:      {len(mem_files)} files")

    return tcl_path


# ============================================================
# Step 5: Run Vivado to generate bitstream
# ============================================================
def run_vivado_build(logger, vivado_path, tcl_path):
    """Execute Vivado in batch mode to build the bitstream."""
    logger.header("STEP 5: Run Vivado Bitstream Build")

    vivado_bin = os.path.join(vivado_path, "bin", "vivado")

    # Check for Windows
    if os.path.isfile(vivado_bin + ".bat"):
        vivado_bin = vivado_bin + ".bat"

    if not os.path.isfile(vivado_bin):
        # Try just 'vivado' in PATH
        logger.warn("Vivado binary not found at expected location.")
        logger.info("Trying 'vivado' from system PATH...")
        vivado_bin = "vivado"

    cmd = [vivado_bin, "-mode", "batch", "-source", tcl_path,
           "-log", os.path.join(BUILD_DIR, "vivado_build.log"),
           "-journal", os.path.join(BUILD_DIR, "vivado_build.jou")]

    logger.info(f"Command: {' '.join(cmd)}")
    logger.info("")
    logger.info("  This will take 10-45 minutes depending on your machine.")
    logger.info("  Vivado output will be logged to:")
    logger.info(f"    {os.path.join(BUILD_DIR, 'vivado_build.log')}")
    logger.info("")

    start_time = time.time()

    try:
        result = subprocess.run(
            cmd,
            cwd=BUILD_DIR,
            capture_output=False,  # Vivado outputs directly to console
            text=True,
            timeout=7200  # 2 hour max
        )
        elapsed = time.time() - start_time

        if result.returncode == 0:
            logger.ok(f"Vivado build completed successfully ({elapsed:.0f}s)")
        else:
            logger.error(f"Vivado build failed with exit code {result.returncode} ({elapsed:.0f}s)")
            return False

    except subprocess.TimeoutExpired:
        logger.error("Vivado build timed out after 2 hours!")
        return False
    except FileNotFoundError:
        logger.error(f"Cannot find Vivado binary: {vivado_bin}")
        logger.info("Please verify your Vivado installation path.")
        return False

    return True


# ============================================================
# Step 6: Run simulation testbench with Iverilog
# ============================================================
def run_simulation(logger, board_key):
    """Run the FPGA testbench simulation using Iverilog."""
    logger.header("STEP 6: Run Simulation Testbench")
    cfg = BOARD_CONFIGS[board_key]

    # Find iverilog
    iverilog_bin = shutil.which("iverilog")
    if not iverilog_bin:
        # Check local installation
        local_ivl = os.path.join(BASE_DIR, "iverilog", "bin", "iverilog")
        if os.path.isfile(local_ivl):
            iverilog_bin = local_ivl

    if not iverilog_bin:
        logger.warn("Iverilog not found. Skipping simulation.")
        logger.info("Install iverilog or run: interface.py for Verilator simulation.")
        return True

    sim_dir = os.path.join(BUILD_DIR, "sim")
    os.makedirs(sim_dir, exist_ok=True)

    # Copy/symlink .mem files into sim directory so $readmemh can find them
    mem_src_dirs = [MEM_DIR, VL_BUILD_DIR]
    for mem_name in ["conv1_weights.mem", "conv1_biases.mem",
                     "conv2_weights.mem", "conv2_biases.mem",
                     "fc1_weights.mem", "fc1_biases.mem",
                     "fc2_weights.mem", "fc2_biases.mem",
                     "sigmoid_lut.mem"]:
        dst = os.path.join(sim_dir, mem_name)
        if not os.path.exists(dst):
            for src_dir in mem_src_dirs:
                src = os.path.join(src_dir, mem_name)
                if os.path.isfile(src):
                    shutil.copy2(src, dst)
                    break

    # Create symlink to sim_data for testbench pixel files
    sim_data_link = os.path.join(sim_dir, "sim_data")
    if os.path.islink(sim_data_link):
        pass  # already a symlink
    elif not os.path.exists(sim_data_link):
        try:
            os.symlink(SIM_DATA_DIR, sim_data_link)
        except OSError:
            shutil.copytree(SIM_DATA_DIR, sim_data_link)

    # Determine which testbench to use
    if board_key == "zybo_z10":
        tb_file = os.path.join(TB_DIR, "tb_cnn_zybo.v")
    else:
        tb_file = os.path.join(TB_DIR, "tb_cnn_zedboard.v")

    # Also run the generic FPGA testbench
    generic_tb = os.path.join(TB_DIR, "tb_cnn_fpga.v")

    # RTL files for compilation
    board_rtl = os.path.join(RTL_DIR, f"cnn_{board_key}_top.v")
    fpga_rtl = os.path.join(RTL_DIR, "cnn_fpga_top.v")
    cnn_core = os.path.join(VERILOG_DIR, "cnn_top_vl.v")

    # Build the simulation command
    # Board-specific test
    sim_output = os.path.join(sim_dir, f"tb_{board_key}")
    cmd = [
        iverilog_bin,
        "-o", sim_output,
        "-DSIMULATION",
        tb_file, board_rtl, fpga_rtl, cnn_core
    ]

    logger.info(f"Compiling board-specific testbench...")
    logger.info(f"  {' '.join(cmd)}")

    result = subprocess.run(cmd, capture_output=True, text=True, cwd=sim_dir, timeout=60)
    if result.returncode != 0:
        logger.warn(f"Iverilog compilation failed for board testbench:")
        logger.info(result.stderr[:500])
    else:
        logger.ok("Board testbench compiled")

        # Run simulation
        vvp_bin = shutil.which("vvp") or os.path.join(BASE_DIR, "iverilog", "bin", "vvp")
        logger.info(f"Running simulation...")
        sim_result = subprocess.run(
            [vvp_bin, sim_output],
            capture_output=True, text=True, cwd=sim_dir,
            timeout=600
        )
        logger.info("Board Testbench Output:")
        for line in (sim_result.stdout + sim_result.stderr).split('\n'):
            if line.strip():
                logger.info(f"  {line}")

    # Generic FPGA testbench
    if os.path.isfile(generic_tb):
        sim_output2 = os.path.join(sim_dir, "tb_fpga")
        cmd2 = [
            iverilog_bin,
            "-o", sim_output2,
            "-DSIMULATION",
            generic_tb, fpga_rtl, cnn_core
        ]

        logger.info(f"\nCompiling generic FPGA testbench...")
        result2 = subprocess.run(cmd2, capture_output=True, text=True, cwd=sim_dir, timeout=60)
        if result2.returncode != 0:
            logger.warn(f"Generic testbench compilation failed:")
            logger.info(result2.stderr[:500])
        else:
            logger.ok("Generic testbench compiled")
            logger.info("Running full inference simulation (6 images)...")

            sim_result2 = subprocess.run(
                [vvp_bin, sim_output2],
                capture_output=True, text=True, cwd=sim_dir,
                timeout=600
            )

            logger.info("Generic FPGA Testbench Output:")
            for line in (sim_result2.stdout + sim_result2.stderr).split('\n'):
                if line.strip():
                    logger.info(f"  {line}")

    return True


# ============================================================
# Step 7: Report results
# ============================================================
def report_results(logger, board_key):
    """Report build results and bitstream location."""
    logger.header("BUILD RESULTS")

    cfg = BOARD_CONFIGS[board_key]
    bit_file = os.path.join(BUILD_DIR, f"{cfg['top_module']}.bit")

    if os.path.isfile(bit_file):
        size_kb = os.path.getsize(bit_file) / 1024
        logger.ok(f"Bitstream generated: {bit_file}")
        logger.info(f"  Size: {size_kb:.1f} KB")
    else:
        # Check in vivado project directory
        bit_files = glob.glob(os.path.join(BUILD_DIR, "vivado_project", "**", "*.bit"), recursive=True)
        if bit_files:
            logger.ok(f"Bitstream found: {bit_files[0]}")
            size_kb = os.path.getsize(bit_files[0]) / 1024
            logger.info(f"  Size: {size_kb:.1f} KB")
        else:
            logger.warn("No bitstream file found.")

    # Report utilization
    util_report = os.path.join(BUILD_DIR, "utilization_report.txt")
    if os.path.isfile(util_report):
        logger.info("")
        logger.step("Utilization Summary")
        with open(util_report) as f:
            for line in f:
                if any(k in line for k in ["Slice LUTs", "Slice Registers", "Block RAM", "DSP", "Site"]):
                    logger.info(f"  {line.strip()}")

    # Timing report
    timing_report = os.path.join(BUILD_DIR, "timing_report.txt")
    if os.path.isfile(timing_report):
        logger.info("")
        logger.step("Timing Summary")
        with open(timing_report) as f:
            for line in f:
                if any(k in line for k in ["WNS", "TNS", "WHS", "Max Delay", "Min Delay"]):
                    logger.info(f"  {line.strip()}")

    # LED reference
    logger.info("")
    logger.step("LED Output Reference")
    logger.info(f"  Board: {cfg['name']}")
    logger.info(f"  Healthy   = 2 LEDs lit  (led_result = 4'b0010)")
    logger.info(f"  Unhealthy = 1 LED lit   (led_result = 4'b0001)")
    logger.info(f"  Error     = 4 LEDs lit  (led_result = 4'b1111)")
    logger.info(f"  Idle      = All LEDs off (led_result = 4'b0000)")
    logger.info(f"  Status LED blinks at ~4 Hz when idle, solid when running")

    # Programming instructions
    logger.info("")
    logger.step("How to Program the FPGA")
    logger.info(f"  1. Connect {cfg['name']} via USB")
    logger.info(f"  2. Open Vivado Hardware Manager")
    logger.info(f"  3. Open target -> Auto Connect")
    logger.info(f"  4. Right-click FPGA device -> Program Device")
    logger.info(f"  5. Select bitstream: {bit_file if os.path.isfile(bit_file) else '<build_dir>/*.bit'}")
    logger.info(f"  6. Click Program")
    logger.info(f"")
    logger.info(f"  Or from command line:")
    logger.info(f"  {cfg.get('vivado_path', '/path/to/vivado')}/bin/vivado -mode batch \\")
    logger.info(f"    -source program_fpga.tcl")

    # Generate programming TCL
    program_tcl = os.path.join(BUILD_DIR, "program_fpga.tcl")
    with open(program_tcl, 'w') as f:
        f.write(f"""\
# Auto-generated FPGA programming script
# Board: {cfg['name']} ({cfg['part']})
open_hw_manager
connect_hw_server -allow_non_jtag
open_hw_target
set_property PROGRAM.FILE {{[glob {os.path.abspath(BUILD_DIR)}/*.bit]}} [current_hw_device]
program_hw_devices [current_hw_device]
close_hw_manager
""")
    logger.info(f"\n  Programming script: {program_tcl}")


# ============================================================
# Generate UART pixel sender script
# ============================================================
def generate_uart_sender(logger):
    """Generate a Python script to send pixel data via UART to the FPGA."""
    logger.header("STEP 7: Generate UART Pixel Sender Utility")

    sender_path = os.path.join(BUILD_DIR, "send_pixels_uart.py")

    sender_content = '''#!/usr/bin/env python3
"""
Send pixel data to FPGA via UART for CNN inference.

Usage:
    python3 send_pixels_uart.py --port /dev/ttyUSB0 --file test_healthy_0.txt

The FPGA expects 12288 pixels (64x64x3) in Q7.8 fixed-point format.
Each pixel is sent as 2 bytes (high byte first) over UART at 115200 baud.
"""

import serial
import argparse
import time
import sys

def send_pixels(port, pixel_file, baud=115200):
    """Send pixel data file over UART to FPGA."""
    print(f"[UART] Opening {port} at {baud} baud...")
    ser = serial.Serial(port, baud, timeout=1)

    # Read pixel file
    with open(pixel_file, 'r') as f:
        pixels = [int(line.strip()) for line in f if line.strip()]

    print(f"[UART] Loaded {len(pixels)} pixels from {pixel_file}")

    if len(pixels) != 12288:
        print(f"[UART] WARNING: Expected 12288 pixels, got {len(pixels)}")

    # Send each pixel as 2 bytes (big-endian)
    sent = 0
    for pixel in pixels:
        # Convert signed 16-bit to unsigned 16-bit for transmission
        if pixel < 0:
            pixel = pixel + 65536

        high_byte = (pixel >> 8) & 0xFF
        low_byte = pixel & 0xFF

        ser.write(bytes([high_byte, low_byte]))
        sent += 1

        if sent % 1000 == 0:
            print(f"[UART] Progress: {sent}/{len(pixels)} pixels sent...")

    print(f"[UART] All {sent} pixels sent!")
    print(f"[UART] Waiting for FPGA result...")

    # Read result back from FPGA (if UART TX is connected)
    start = time.time()
    while time.time() - start < 30:
        if ser.in_waiting > 0:
            data = ser.read(ser.in_waiting)
            print(f"[UART] Received: {data.hex()}")
        time.sleep(0.1)

    ser.close()
    print("[UART] Done.")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Send pixel data to FPGA via UART")
    parser.add_argument("--port", required=True, help="Serial port (e.g., /dev/ttyUSB0)")
    parser.add_argument("--file", required=True, help="Pixel data file (.txt)")
    parser.add_argument("--baud", type=int, default=115200, help="Baud rate")
    args = parser.parse_args()
    send_pixels(args.port, args.file, args.baud)
'''

    with open(sender_path, 'w') as f:
        f.write(sender_content)

    logger.ok(f"UART pixel sender: {sender_path}")
    logger.info("  Usage: python3 send_pixels_uart.py --port /dev/ttyUSB0 --file test_healthy_0.txt")


# ============================================================
# Main
# ============================================================
def main():
    parser = argparse.ArgumentParser(
        description="CNN FPGA Bitstream Builder for Plant Health Detection",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
Examples:
  python3 fpga_build.py                         # Interactive mode
  python3 fpga_build.py --vivado /opt/Xilinx/Vivado/2023.2
  python3 fpga_build.py --board zybo_z10
  python3 fpga_build.py --sim-only              # Simulation only, no bitstream
  python3 fpga_build.py --list-files            # Just verify files, don't build
        """
    )
    parser.add_argument("--vivado", type=str, default=None,
                        help="Path to Vivado installation directory")
    parser.add_argument("--board", type=str, default=None,
                        choices=list(BOARD_CONFIGS.keys()),
                        help="Target board (zybo_z10 or zedboard)")
    parser.add_argument("--sim-only", action="store_true",
                        help="Run simulation testbench only (no Vivado bitstream)")
    parser.add_argument("--list-files", action="store_true",
                        help="List and verify required files, then exit")
    parser.add_argument("--skip-sim", action="store_true",
                        help="Skip simulation step")
    args = parser.parse_args()

    # Initialize logger
    logger = Logger(LOG_DIR)

    print(f"\n{C.BLD}{C.CYN}")
    print(f"  +----------------------------------------------------------+")
    print(f"  |  CNN FPGA BISTREAM BUILDER                               |")
    print(f"  |  Plant Health Detection - Verilog CNN Accelerator        |")
    print(f"  |  Target: Zybo Z10 / Zedboard                             |")
    print(f"  |  Output: Onboard LEDs show classification result         |")
    print(f"  +----------------------------------------------------------+")
    print(f"{C.RST}")
    logger.info(f"Working directory: {BASE_DIR}")
    logger.info(f"FPGA directory:    {FPGA_DIR}")
    logger.info(f"Build directory:   {BUILD_DIR}")

    # Step 1: Vivado path
    if args.sim_only:
        vivado_path = "/not/needed"
        logger.info("Simulation-only mode - skipping Vivado path")
    else:
        vivado_path = ask_vivado_path(logger, args.vivado)

    # Step 2: Board selection
    board_key = ask_board(logger, args.board)

    # Step 3: Verify files
    rtl_files, xdc_path, mem_files = verify_project_files(logger, board_key)

    if args.list_files:
        logger.ok("All required files verified. Exiting (--list-files).")
        log_file = logger.close()
        print(f"\n  Log saved: {log_file}")
        return 0

    # Step 4: Generate Vivado TCL
    tcl_path = generate_vivado_tcl(logger, board_key, vivado_path, rtl_files, xdc_path, mem_files)

    # Step 5: Run simulation (before long Vivado build)
    if not args.skip_sim:
        run_simulation(logger, board_key)

    # Step 6: Run Vivado build (if not sim-only)
    if not args.sim_only:
        success = run_vivado_build(logger, vivado_path, tcl_path)
        if success:
            report_results(logger, board_key)
        else:
            logger.error("Vivado build failed. Check log files for details.")
            logger.info(f"  Vivado log: {os.path.join(BUILD_DIR, 'vivado_build.log')}")
    else:
        logger.info("Skipping bitstream generation (--sim-only)")

    # Step 7: Generate UART sender utility
    generate_uart_sender(logger)

    # Final summary
    cfg = BOARD_CONFIGS[board_key]
    log_file = logger.close()

    print(f"\n{C.BLD}{C.GRN}")
    print(f"  +----------------------------------------------------------+")
    print(f"  |  BUILD PIPELINE COMPLETE                                 |")
    print(f"  +----------------------------------------------------------+")
    print(f"{C.RST}")
    print(f"  Board:     {cfg['name']} ({cfg['part']})")
    print(f"  Top module: {cfg['top_module']}")
    print(f"  Build dir: {BUILD_DIR}")
    print(f"  Log file:  {log_file}")
    print(f"")
    print(f"  {C.BLD}LED Encoding:{C.RST}")
    print(f"    {C.GRN}Healthy   = 2 LEDs (led_result = 0010){C.RST}")
    print(f"    {C.RED}Unhealthy = 1 LED  (led_result = 0001){C.RST}")
    print(f"    {C.YEL}Error     = 4 LEDs (led_result = 1111){C.RST}")
    print(f"")
    print(f"  {C.DIM}To program: connect board, open Vivado HW Manager, select .bit file{C.RST}")
    print(f"  {C.DIM}To send pixels: python3 {BUILD_DIR}/send_pixels_uart.py --port <PORT>{C.RST}")
    print()

    return 0


if __name__ == "__main__":
    sys.exit(main())
