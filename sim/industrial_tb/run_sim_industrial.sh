#!/bin/bash
#============================================================================
# Build and Run Simulation for Industrial CNN Accelerator Design
#============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
RTL_DIR="$REPO_ROOT/rtl/industrial_rolled"
MEM_DIR="$REPO_ROOT/sim/weights/mem"

BUILD_DIR="$SCRIPT_DIR/build"
mkdir -p "$BUILD_DIR"

echo "[1/3] Copying weight memory files..."
# Copy the ROM weights so that iverilog runs from the build directory can read them
cp "$MEM_DIR/"*.mem "$BUILD_DIR/"

echo "[2/3] Compiling synthesizable design with Icarus Verilog..."
iverilog -g2012 \
    -o "$BUILD_DIR/cnn_industrial_sim" \
    -I"$RTL_DIR" \
    "$SCRIPT_DIR/tb_cnn_top_industrial.v" \
    "$RTL_DIR/cnn_top_industrial.v" \
    "$RTL_DIR/cnn_memories.v" \
    "$RTL_DIR/fc1_weight_rom_industrial.v"

echo "[3/3] Running simulation execution..."
cd "$BUILD_DIR"
vvp cnn_industrial_sim

echo "Simulation completed successfully!"
