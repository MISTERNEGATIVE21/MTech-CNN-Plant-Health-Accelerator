#!/usr/bin/env python3
"""
ASIC Flow: RTL-to-GDS2 for CNN Plant Health Detector using SiliconCompiler + Sky130
Runs: Synthesis (Yosys) -> Floorplan -> Placement -> CTS -> Routing -> GDS2 (OpenROAD)
"""
import os
import sys
import shutil
import siliconcompiler
from siliconcompiler import Design, ASIC
from siliconcompiler.targets import skywater130_demo

# Set up paths
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.dirname(os.path.dirname(SCRIPT_DIR))
WORK_DIR = "/tmp/asic_flow/runs"
RTL_DIR = os.path.join(REPO_ROOT, "rtl", "asic_demo_4x4")
if not os.path.exists(RTL_DIR):
    RTL_DIR = "/foss/designs/rtl/asic_demo_4x4"
OUTPUT_DIR = SCRIPT_DIR

os.makedirs(WORK_DIR, exist_ok=True)
os.makedirs(OUTPUT_DIR, exist_ok=True)

def run_cnn_asic():
    """Run the full ASIC flow for the CNN accelerator"""
    
    # Create ASIC design object
    chip = ASIC('cnn_accelerator')
    
    # Create Design object
    design = Design('cnn_asic_top')
    
    # Add RTL source files
    with design.active_fileset("rtl"):
        design.set_topmodule("cnn_asic_top")
        design.add_file(os.path.join(RTL_DIR, 'cnn_asic_top.v'), filetype='verilog')
        
    # Add SDC constraint files
    with design.active_fileset("sdc"):
        design.add_file(os.path.join(OUTPUT_DIR, 'cnn_asic_top.sdc'), filetype='sdc')
        
    # Set design on chip project
    chip.set_design(design)
    chip.add_fileset("rtl")
    chip.add_fileset("sdc")
    
    # Apply Sky130 HD target (high-density standard cells)
    skywater130_demo(chip)
    
    # Set die/core area for a small design (list of tuples for float,float coord pairs)
    chip.set('constraint', 'area', 'diearea', [(0.0, 0.0), (500.0, 500.0)])      # 500um x 500um die
    chip.set('constraint', 'area', 'corearea', [(20.0, 20.0), (480.0, 480.0)])    # with margins
    
    # Set placement density
    chip.set('constraint', 'area', 'density', 40)
    
    # Set custom klayout export script to bypass name collision bug
    chip.set('tool', 'klayout', 'task', 'export', 'script', os.path.join(SCRIPT_DIR, 'klayout_export.py'))
    
    # Configure build directory
    chip.set('option', 'builddir', WORK_DIR)
    
    # Run the flow
    print("=" * 60)
    print("Starting ASIC Flow: RTL -> GDS2")
    print("Design: CNN Plant Health Detector (cnn_asic_top)")
    print("PDK: SkyWater 130nm HD")
    print("Target: 50 MHz, 500um x 500um die")
    print("=" * 60)
    
    try:
        chip.run()
        print("\n" + "=" * 60)
        print("ASIC FLOW COMPLETED SUCCESSFULLY!")
        print("=" * 60)
        
        # Show results
        chip.summary()
        
        # Find GDS2 output
        gds_path = chip.find_result('gds', step='writegds')
        if gds_path:
            print(f"\nGDS2 file: {gds_path}")
            # Copy to output directory
            dest = os.path.join(OUTPUT_DIR, 'cnn_accelerator.gds')
            shutil.copy2(gds_path, dest)
            print(f"GDS2 copied to: {dest}")
        else:
            print("\nSearching for GDS output...")
            for root, dirs, files in os.walk(WORK_DIR):
                for f in files:
                    if f.endswith('.gds') or f.endswith('.gds2'):
                        full_path = os.path.join(root, f)
                        print(f"Found: {full_path}")
                        dest = os.path.join(OUTPUT_DIR, f)
                        shutil.copy2(full_path, dest)
                        print(f"Copied to: {dest}")
        
        return True
        
    except Exception as e:
        print(f"\nASIC Flow Error: {e}")
        import traceback
        traceback.print_exc()
        
        # Still try to find any partial results
        print("\nSearching for partial results...")
        for root, dirs, files in os.walk(WORK_DIR):
            for f in files:
                if f.endswith(('.gds', '.gds2', '.def', '.lef', '.v', '.sdc')):
                    print(f"  {os.path.join(root, f)}")
        
        return False

if __name__ == '__main__':
    success = run_cnn_asic()
    sys.exit(0 if success else 1)
