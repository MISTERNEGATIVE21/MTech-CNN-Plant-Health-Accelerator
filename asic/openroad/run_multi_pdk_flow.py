#!/usr/bin/env python3
import os
import sys
import shutil
import siliconcompiler
from siliconcompiler import Design, ASIC
from siliconcompiler.targets import skywater130_demo, gf180_demo, ihp130_demo

# Set up paths
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.dirname(os.path.dirname(SCRIPT_DIR))
WORK_DIR_BASE = "/tmp/multi_pdk/runs"
RTL_PATH = os.path.join(REPO_ROOT, "rtl", "asic_demo_4x4", "cnn_asic_top.v")
if not os.path.exists(RTL_PATH):
    RTL_PATH = "/foss/designs/rtl/asic_demo_4x4/cnn_asic_top.v"
SDC_PATH = os.path.join(SCRIPT_DIR, "cnn_asic_top.sdc")
OUTPUT_DIR = os.path.join(SCRIPT_DIR, "gds_outputs")

os.makedirs(OUTPUT_DIR, exist_ok=True)

def run_pdk_flow(pdk_name, target_func):
    """Run the ASIC flow for a specific PDK target"""
    print("=" * 60)
    print(f"STARTING ASIC FLOW FOR PDK: {pdk_name.upper()}")
    print("=" * 60)
    
    work_dir = os.path.join(WORK_DIR_BASE, pdk_name)
    os.makedirs(work_dir, exist_ok=True)
    
    # Create design and chip objects
    chip = ASIC('cnn_accelerator')
    design = Design('cnn_asic_top')
    
    # Add files
    with design.active_fileset("rtl"):
        design.set_topmodule("cnn_asic_top")
        design.add_file(RTL_PATH, filetype='verilog')
        
    with design.active_fileset("sdc"):
        design.add_file(SDC_PATH, filetype='sdc')
        
    chip.set_design(design)
    chip.add_fileset("rtl")
    chip.add_fileset("sdc")
    
    # Apply PDK target function
    target_func(chip)
    
    # Auto-size die area based on density (30% utilization)
    # This lets each PDK size its own die based on its cell geometries
    chip.set('constraint', 'area', 'density', 30)
    
    # Set custom KLayout script path to bypass name collision bug
    chip.set('tool', 'klayout', 'task', 'export', 'script', os.path.join(SCRIPT_DIR, 'klayout_export.py'))
    
    # Configure build directory
    chip.set('option', 'builddir', work_dir)
    
    try:
        chip.run()
        print(f"\nFlow completed for {pdk_name}!")
        
        # Extract metrics
        # Try to retrieve metrics using correct SC schema keywords, or default to N/A
        try:
            cells = chip.get('metric', 'cells', step='synthesis', index='0')
        except Exception:
            try:
                cells = chip.get('metric', 'cells')
            except Exception:
                cells = "N/A"
                
        try:
            vias = chip.get('metric', 'vias', step='route', index='0')
        except Exception:
            try:
                vias = chip.get('metric', 'vias')
            except Exception:
                vias = "N/A"
        
        print(f"\n--- {pdk_name.upper()} Metrics ---")
        print(f"Cells: {cells}")
        print(f"Vias:  {vias}")
        
        # Copy GDS output
        gds_path = chip.find_result('gds', step='writegds')
        if gds_path:
            dest = os.path.join(OUTPUT_DIR, f"{pdk_name}_cnn.gds")
            shutil.copy2(gds_path, dest)
            print(f"Saved GDS to: {dest}")
            return {
                "status": "Success",
                "cells": cells,
                "vias": vias,
                "gds": dest
            }
        else:
            print("GDS file not found!")
            return {"status": "GDS Missing"}
            
    except Exception as e:
        print(f"Failed for {pdk_name}: {e}")
        return {"status": f"Error: {e}"}

def main():
    pdk_targets = [
        ("skywater130", skywater130_demo),
        ("gf180", gf180_demo),
        ("ihp130", ihp130_demo)
    ]
    
    results = {}
    for pdk_name, target_func in pdk_targets:
        res = run_pdk_flow(pdk_name, target_func)
        results[pdk_name] = res
        
    print("\n" + "=" * 60)
    print("ASIC MULTI-PDK SUMMARY REPORT")
    print("=" * 60)
    for pdk, data in results.items():
        print(f"\nPDK: {pdk.upper()}")
        print(f"  Status: {data.get('status')}")
        if data.get('status') == "Success":
            print(f"  Cells:  {data.get('cells')}")
            print(f"  Vias:   {data.get('vias')}")
            print(f"  GDS:    {data.get('gds')}")

if __name__ == '__main__':
    main()
