#!/bin/bash
#
# sim_config.sh — Separate simulation configuration file
# This file configures the simulation environment WITHOUT changing
# any original project paths. All settings are localized.
#
# Usage: source sim_config.sh && ./run_sim.sh <command>
#

# ── Simulator paths (local binaries, not system PATH) ──────────
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SIM_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SIM_DIR/.." && pwd)"
export CNN_IVERILOG="iverilog"
export CNN_VVP="vvp"

# ── Directory configuration ────────────────────────────────────
export CNN_VERILOG_DIR="$REPO_ROOT/rtl/behavioral_unrolled"
export CNN_TB_DIR="$SIM_DIR/verilog_tb"
export CNN_BUILD_DIR="$SIM_DIR/build"
export CNN_SIM_DATA_DIR="$SIM_DIR/test_data/sim_data"
export CNN_RESULTS_DIR="$SIM_DIR/results"
export CNN_IMAGE_DIR="$SIM_DIR/test_data/images"

# ── Verilog source files to compile ────────────────────────────
# Only cnn_top.v + testbench needed (sub-module stubs not instantiated)
export CNN_VERILOG_SOURCES="$CNN_VERILOG_DIR/cnn_top.v"
export CNN_TESTBENCH="$CNN_TB_DIR/tb_cnn_top_pytorch_style.v"

# ── Weight files directory ────────────────────────────────────
export CNN_MEM_DIR="$SIM_DIR/weights/mem"

# ── Simulation parameters ─────────────────────────────────────
export CNN_CLK_PERIOD_NS=10     # 100MHz clock
export CNN_IMG_SIZE=64          # 64x64 images
export CNN_NUM_TESTS=6          # 3 healthy + 3 unhealthy

echo "[sim_config] CNN Simulation Environment configured"
echo "[sim_config]   Simulator:  $CNN_IVERILOG"
echo "[sim_config]   Verilog:    $CNN_VERILOG_DIR"
echo "[sim_config]   Build:      $CNN_BUILD_DIR"
echo "[sim_config]   Test data:  $CNN_SIM_DATA_DIR"
echo "[sim_config]   Testbench:  $CNN_TESTBENCH"
