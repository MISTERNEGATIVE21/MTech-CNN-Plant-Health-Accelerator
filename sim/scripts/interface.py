#!/usr/bin/env python3
"""
Automated Verilator CNN Simulation Interface
=============================================

One-command pipeline that:
  1. Generates test pixel files from the plant image dataset
  2. Builds a custom C++ test harness (links against existing Verilated objects)
  3. Runs the native executable with all test images
  4. Parses results and prints a summary report with confusion matrix

Usage:
    python interface.py [OPTIONS]

Options:
    --num-per-class N   Number of test images per class (default: 10)
    --rebuild           Force full Verilator recompilation
    --skip-build        Skip all compilation (use existing binary)
    --images-dir DIR    Path to images directory (default: auto-detect)
"""

import os
import sys
import glob
import json
import time
import shutil
import subprocess
import argparse
import re
from datetime import datetime
from collections import defaultdict

# Import helper module
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_and_run import generate_harness, compile_harness, run_simulation, parse_output

# ============================================================
# Configuration
# ============================================================
SIM_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO_ROOT = os.path.dirname(SIM_DIR)
VERILOG_DIR = os.path.join(REPO_ROOT, "rtl", "behavioral_unrolled")
TB_DIR = os.path.join(SIM_DIR, "verilog_tb")
WEIGHTS_MEM_DIR = os.path.join(SIM_DIR, "weights", "mem")
SIM_DATA_DIR = os.path.join(SIM_DIR, "test_data", "sim_data")
VL_BUILD_DIR = os.path.join(SIM_DIR, "vl_build")
IMAGES_DIR = os.path.join(SIM_DIR, "test_data", "images")
RESULTS_DIR = os.path.join(SIM_DIR, "results")
VERILATOR_BIN = "verilator"

IMG_SIZE = 64
TOTAL_PIXELS = IMG_SIZE * IMG_SIZE * 3  # 12288


# Colors for terminal output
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


# ============================================================
# Step 1: Generate Test Pixel Files
# ============================================================
def generate_test_pixels(num_per_class=10, images_dir=None):
    """Generate Q7.8 fixed-point pixel files from plant images."""
    images_dir = images_dir or IMAGES_DIR
    os.makedirs(SIM_DATA_DIR, exist_ok=True)

    print(f"\n{C.BLD}{C.MAG}{'='*66}")
    print(f"  STEP 1: Generate Test Pixel Files")
    print(f"{'='*66}{C.RST}")
    print(f"  Images dir:  {images_dir}")
    print(f"  Output dir:  {SIM_DATA_DIR}")
    print(f"  Per class:   {num_per_class}")

    # Use the existing helper script
    gen_script = os.path.join(SIM_DIR, "python_ref", "generate_test_pixels.py")
    if os.path.exists(gen_script):
        cmd = [sys.executable, gen_script, str(num_per_class)]
        result = subprocess.run(cmd, capture_output=True, text=True, cwd=SIM_DIR, timeout=60)
        if result.returncode == 0:
            print(result.stdout)
        else:
            print(f"  {C.YEL}Generator script error, using fallback...{C.RST}")
            _generate_pixels_fallback(num_per_class, images_dir)
    else:
        _generate_pixels_fallback(num_per_class, images_dir)

    # Count generated files
    healthy_files = sorted(glob.glob(os.path.join(SIM_DATA_DIR, "test_healthy_*.txt")))
    unhealthy_files = sorted(glob.glob(os.path.join(SIM_DATA_DIR, "test_unhealthy_*.txt")))
    print(f"\n  {C.GRN}Generated: {len(healthy_files)} healthy + {len(unhealthy_files)} unhealthy test files{C.RST}")

    return healthy_files + unhealthy_files


def _generate_pixels_fallback(num_per_class, images_dir):
    """Fallback pixel generator using PIL + NumPy (no PyTorch)."""
    import numpy as np
    from PIL import Image

    IMAGENET_MEAN = np.array([0.485, 0.456, 0.406], dtype=np.float32)
    IMAGENET_STD = np.array([0.229, 0.224, 0.225], dtype=np.float32)

    for class_name, label in [("Healthy", 0), ("Unhealthy", 1)]:
        class_dir = os.path.join(images_dir, class_name)
        if not os.path.isdir(class_dir):
            print(f"  {C.YEL}WARNING: {class_dir} not found{C.RST}")
            continue

        all_files = []
        for dirpath, _, filenames in os.walk(class_dir):
            for f in filenames:
                if f.lower().endswith(('.jpg', '.png', '.jpeg', '.bmp')):
                    all_files.append(os.path.join(dirpath, f))

        indices = np.linspace(0, len(all_files) - 1,
                              min(num_per_class, len(all_files)), dtype=int)

        for i, idx in enumerate(indices):
            try:
                img = Image.open(all_files[idx]).convert("RGB")
                img = img.resize((IMG_SIZE, IMG_SIZE), Image.BILINEAR)
                arr = np.array(img, dtype=np.float32) / 255.0
                arr = (arr - IMAGENET_MEAN) / IMAGENET_STD
                arr = arr.transpose(2, 0, 1)
                quantized = np.clip(np.round(arr * 256), -32768, 32767).astype(np.int32)
                pixels = quantized.flatten()

                safe = class_name.lower()
                out_path = os.path.join(SIM_DATA_DIR, f"test_{safe}_{i}.txt")
                np.savetxt(out_path, pixels, fmt="%d")
                print(f"  [{class_name}] test_{safe}_{i}.txt <- {os.path.basename(all_files[idx])}")
            except Exception as e:
                print(f"  {C.YEL}WARNING: Failed {all_files[idx]}: {e}{C.RST}")


# ============================================================
# Step 2: Build Custom Harness
# ============================================================
def build_custom_harness(force_rebuild=False):
    """Build a custom C++ harness and link against existing Verilated objects."""
    print(f"\n{C.BLD}{C.MAG}{'='*66}")
    print(f"  STEP 2: Build Custom Test Harness")
    print(f"{'='*66}{C.RST}")

    # Check that Verilated objects exist
    obj_dir = os.path.join(VL_BUILD_DIR, "obj_dir")
    archive = os.path.join(obj_dir, "Vcnn_top_vl__ALL.a")

    if not os.path.exists(archive):
        print(f"  {C.RED}Verilated archive not found: {archive}{C.RST}")
        print(f"  Need to run full Verilator compilation first.")
        if force_rebuild or not os.path.exists(archive):
            ok = _full_verilator_compile()
            if not ok:
                return False

    # Discover test files
    healthy_files = sorted(glob.glob(os.path.join(SIM_DATA_DIR, "test_healthy_*.txt")))
    unhealthy_files = sorted(glob.glob(os.path.join(SIM_DATA_DIR, "test_unhealthy_*.txt")))

    test_specs = []
    for f in healthy_files:
        test_specs.append((os.path.basename(f), "Healthy", 0))
    for f in unhealthy_files:
        test_specs.append((os.path.basename(f), "Unhealthy", 1))

    print(f"  Test files: {len(test_specs)} ({len(healthy_files)} healthy + {len(unhealthy_files)} unhealthy)")

    # Generate custom harness
    harness_cpp = os.path.join(TB_DIR, "cnn_test_harness_auto.cpp")
    num = generate_harness(test_specs, harness_cpp)
    print(f"  Generated harness: {harness_cpp} ({num} tests)")

    # Compile and link
    binary_path = os.path.join(obj_dir, "cnn_verilator_sim")
    ok = compile_harness(harness_cpp, obj_dir, binary_path)

    if ok:
        print(f"  {C.GRN}Binary ready: {binary_path}{C.RST}")
    else:
        print(f"  {C.RED}Build failed. Trying full Verilator compilation...{C.RST}")
        ok = _full_verilator_compile()
        if not ok:
            return False

    # Ensure .mem files and sim_data are in vl_build
    for mem_file in glob.glob(os.path.join(WEIGHTS_MEM_DIR, "*.mem")):
        dst = os.path.join(VL_BUILD_DIR, os.path.basename(mem_file))
        if not os.path.exists(dst) or force_rebuild:
            shutil.copy2(mem_file, dst)

    build_sim_data = os.path.join(VL_BUILD_DIR, "sim_data")
    if os.path.islink(build_sim_data):
        pass  # symlink already points to sim_data
    elif not os.path.exists(build_sim_data):
        try:
            os.symlink(SIM_DATA_DIR, build_sim_data)
        except OSError:
            shutil.copytree(SIM_DATA_DIR, build_sim_data)

    return True


def _full_verilator_compile():
    """Full Verilator compilation (may OOM for large designs)."""
    wrapper_v = os.path.join(VERILOG_DIR, "cnn_top_vl.v")
    harness_cpp = os.path.join(TB_DIR, "cnn_test_harness_auto.cpp")

    if not os.path.exists(harness_cpp):
        # Generate a minimal harness first
        test_specs = [
            ("test_healthy_0.txt", "Healthy", 0),
            ("test_unhealthy_0.txt", "Unhealthy", 1),
        ]
        generate_harness(test_specs, harness_cpp)

    os.makedirs(VL_BUILD_DIR, exist_ok=True)
    obj_dir = os.path.join(VL_BUILD_DIR, "obj_dir")

    cmd = [
        VERILATOR_BIN, "--cc", "--exe", "--build",
        "-j", "4", "--top-module", "cnn_top_vl",
        "-o", "cnn_verilator_sim",
        "-Mdir", obj_dir,
        wrapper_v, harness_cpp,
    ]

    print(f"  Full Verilator compilation: {' '.join(cmd)}")
    result = subprocess.run(cmd, capture_output=True, text=True, cwd=VL_BUILD_DIR, timeout=300)

    if result.returncode != 0:
        print(f"  {C.RED}Verilator compilation FAILED{C.RST}")
        print(f"  {result.stderr[:500]}")
        return False

    # Copy .mem files
    for mem_file in glob.glob(os.path.join(WEIGHTS_MEM_DIR, "*.mem")):
        shutil.copy2(mem_file, VL_BUILD_DIR)

    # Create sim_data link
    build_sim_data = os.path.join(VL_BUILD_DIR, "sim_data")
    if os.path.islink(build_sim_data):
        pass
    elif not os.path.exists(build_sim_data):
        try:
            os.symlink(SIM_DATA_DIR, build_sim_data)
        except OSError:
            shutil.copytree(SIM_DATA_DIR, build_sim_data)

    return True


# ============================================================
# Step 3: Run Simulation
# ============================================================
def run_sim():
    """Run the Verilator simulation with all test images."""
    print(f"\n{C.BLD}{C.MAG}{'='*66}")
    print(f"  STEP 3: Run Verilator Simulation")
    print(f"{'='*66}{C.RST}")

    binary_path = os.path.join(VL_BUILD_DIR, "obj_dir", "cnn_verilator_sim")
    if not os.path.exists(binary_path):
        print(f"  {C.RED}Binary not found. Run build step first.{C.RST}")
        return None

    healthy_files = sorted(glob.glob(os.path.join(SIM_DATA_DIR, "test_healthy_*.txt")))
    unhealthy_files = sorted(glob.glob(os.path.join(SIM_DATA_DIR, "test_unhealthy_*.txt")))
    total = len(healthy_files) + len(unhealthy_files)

    print(f"  Running {total} tests (Healthy: {len(healthy_files)}, Unhealthy: {len(unhealthy_files)})...")

    t0 = time.time()
    result = subprocess.run(
        [binary_path],
        capture_output=True, text=True,
        cwd=VL_BUILD_DIR, timeout=600
    )
    elapsed = time.time() - t0

    if result.returncode not in (0, 1):
        print(f"  {C.RED}Simulation crashed (exit {result.returncode}){C.RST}")
        print(f"  STDERR:\n{result.stderr[:500]}")
        return None

    results = parse_output(result.stdout + result.stderr)

    if not results:
        # Try the human-readable parser as fallback
        results = _parse_human_readable(result.stdout)

    print(f"  {C.GRN}Simulation completed ({elapsed:.1f}s, {len(results)} results){C.RST}")

    return results


def _parse_human_readable(stdout):
    """Fallback parser for human-readable output."""
    results = []
    pattern = r'Test\s+(\d+):\s+(\w+)\s+expected=(\d+)\s+got=(\d+|TIMEOUT)\s+cycles=(\d+)\s+(PASS|FAIL)\s+scores=\[(-?\d+),\s*(-?\d+)\]'

    for line in stdout.split('\n'):
        m = re.search(pattern, line)
        if m:
            pred = m.group(4)
            results.append({
                'test_num': int(m.group(1)),
                'class_name': m.group(2),
                'expected_class': int(m.group(3)),
                'predicted_class': int(pred) if pred != 'TIMEOUT' else -1,
                'score_0': int(m.group(7)),
                'score_1': int(m.group(8)),
                'cycles': int(m.group(5)),
                'passed': m.group(6) == 'PASS',
                'timed_out': pred == 'TIMEOUT',
            })
    return results


# ============================================================
# Step 4: Report Results
# ============================================================
def print_report(results, save_to_file=True):
    """Print a detailed classification report."""
    if not results:
        print(f"  {C.RED}No results to report.{C.RST}")
        return

    print(f"\n{C.BLD}{C.MAG}{'='*66}")
    print(f"  VERILATOR CNN SIMULATION RESULTS")
    print(f"{'='*66}{C.RST}")

    # Per-test results table
    header = f"  {'#':>3}  {'Class':10}  {'Expect':6}  {'Pred':6}  {'Score_0':>8}  {'Score_1':>8}  {'Float_0':>8}  {'Float_1':>8}  {'Status':6}"
    print(f"\n{C.BLD}{header}{C.RST}")
    print(f"  {C.DIM}{'-'*80}{C.RST}")

    pass_count = 0
    timeout_count = 0
    healthy_correct = 0
    healthy_total = 0
    unhealthy_correct = 0
    unhealthy_total = 0

    for r in results:
        if r['timed_out']:
            status = f"{C.RED}TMO{C.RST}"
            timeout_count += 1
        elif r['passed']:
            status = f"{C.GRN}PASS{C.RST}"
            pass_count += 1
        else:
            status = f"{C.RED}FAIL{C.RST}"

        if r['expected_class'] == 0:
            healthy_total += 1
            if r['passed']:
                healthy_correct += 1
        else:
            unhealthy_total += 1
            if r['passed']:
                unhealthy_correct += 1

        pred_str = str(r['predicted_class']) if not r['timed_out'] else 'TMO'
        f0 = r['score_0'] / 256.0
        f1 = r['score_1'] / 256.0
        print(f"  {r['test_num']:3}  {r['class_name']:10}  {r['expected_class']:6}  {pred_str:>6}  "
              f"{r['score_0']:8}  {r['score_1']:8}  {f0:8.4f}  {f1:8.4f}  {status}")

    # Summary
    total = len(results)
    overall_acc = 100.0 * pass_count / total if total else 0
    healthy_acc = 100.0 * healthy_correct / healthy_total if healthy_total else 0
    unhealthy_acc = 100.0 * unhealthy_correct / unhealthy_total if unhealthy_total else 0

    print(f"\n  {C.DIM}{'-'*80}{C.RST}")
    print(f"  {C.BLD}ACCURACY SUMMARY:{C.RST}")
    print(f"    Overall:    {pass_count}/{total}  ({C.GRN if overall_acc >= 80 else C.YEL if overall_acc >= 60 else C.RED}{overall_acc:.1f}%{C.RST})")
    print(f"    Healthy:    {healthy_correct}/{healthy_total}  ({C.GRN if healthy_acc >= 80 else C.YEL if healthy_acc >= 60 else C.RED}{healthy_acc:.1f}%{C.RST})")
    print(f"    Unhealthy:  {unhealthy_correct}/{unhealthy_total}  ({C.GRN if unhealthy_acc >= 80 else C.YEL if unhealthy_acc >= 60 else C.RED}{unhealthy_acc:.1f}%{C.RST})")
    if timeout_count:
        print(f"    Timeouts:   {timeout_count}")

    # Confusion matrix
    tp = sum(1 for r in results if r['expected_class'] == 1 and r.get('predicted_class') == 1)
    tn = sum(1 for r in results if r['expected_class'] == 0 and r.get('predicted_class') == 0)
    fp = sum(1 for r in results if r['expected_class'] == 0 and r.get('predicted_class') == 1)
    fn = sum(1 for r in results if r['expected_class'] == 1 and r.get('predicted_class') == 0)

    print(f"\n  {C.BLD}CONFUSION MATRIX:{C.RST}")
    print(f"                    Predicted")
    print(f"                    Healthy  Unhealthy")
    print(f"    Actual Healthy   {C.GRN}{tn:4}{C.RST}      {C.RED}{fp:4}{C.RST}")
    print(f"    Actual Unhlthy   {C.RED}{fn:4}{C.RST}      {C.GRN}{tp:4}{C.RST}")

    # Precision / Recall / F1
    precision = tp / (tp + fp) if (tp + fp) else 0
    recall = tp / (tp + fn) if (tp + fn) else 0
    f1 = 2 * precision * recall / (precision + recall) if (precision + recall) else 0

    print(f"\n    Precision (Unhealthy): {precision:.3f}")
    print(f"    Recall (Unhealthy):    {recall:.3f}")
    print(f"    F1 Score:              {f1:.3f}")

    # Score analysis
    try:
        import numpy as np
        s0 = np.array([r['score_0'] for r in results], dtype=np.float64) / 256.0
        s1 = np.array([r['score_1'] for r in results], dtype=np.float64) / 256.0

        print(f"\n  {C.BLD}SCORE ANALYSIS (float values):{C.RST}")
        print(f"    Score[0] (Healthy):   mean={s0.mean():.4f}  range=[{s0.min():.4f}, {s0.max():.4f}]")
        print(f"    Score[1] (Unhealthy): mean={s1.mean():.4f}  range=[{s1.min():.4f}, {s1.max():.4f}]")
    except ImportError:
        pass

    # Save results
    if save_to_file:
        os.makedirs(RESULTS_DIR, exist_ok=True)
        timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")
        report_file = os.path.join(RESULTS_DIR, f"verilator_results_{timestamp}.json")

        report = {
            "timestamp": timestamp,
            "engine": "verilator",
            "total_tests": total,
            "passed": pass_count,
            "failed": total - pass_count,
            "timeouts": timeout_count,
            "overall_accuracy": overall_acc,
            "healthy_accuracy": healthy_acc,
            "unhealthy_accuracy": unhealthy_acc,
            "confusion_matrix": {"TP": tp, "TN": tn, "FP": fp, "FN": fn},
            "precision": precision,
            "recall": recall,
            "f1_score": f1,
            "per_test": results,
        }

        with open(report_file, 'w') as f:
            json.dump(report, f, indent=2)
        print(f"\n  {C.CYN}Results saved: {report_file}{C.RST}")

    return {
        'total': total,
        'passed': pass_count,
        'accuracy': overall_acc,
        'healthy_acc': healthy_acc,
        'unhealthy_acc': unhealthy_acc,
    }


# ============================================================
# Main Pipeline
# ============================================================
def main():
    parser = argparse.ArgumentParser(
        description="Automated Verilator CNN Simulation Interface",
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument("--num-per-class", type=int, default=10,
                        help="Number of test images per class (default: 10)")
    parser.add_argument("--rebuild", action="store_true",
                        help="Force full Verilator recompilation")
    parser.add_argument("--skip-build", action="store_true",
                        help="Skip compilation step")
    parser.add_argument("--skip-generate", action="store_true",
                        help="Skip pixel file generation")
    parser.add_argument("--images-dir", type=str, default=None,
                        help="Path to images directory")
    args = parser.parse_args()

    print(f"\n{C.BLD}{C.CYN}")
    print(f"  +----------------------------------------------------------+")
    print(f"  |  VERILOG CNN ACCELERATOR - AUTOMATED TEST INTERFACE      |")
    print(f"  |  Plant Health Detection (Healthy vs Unhealthy)           |")
    print(f"  |  Verilator Native Executable Simulation                  |")
    print(f"  +----------------------------------------------------------+")
    print(f"{C.RST}")
    print(f"  Test images per class: {args.num_per_class}")
    print(f"  Verilator: {VERILATOR_BIN}")

    pipeline_start = time.time()

    # Step 1: Generate test pixel files
    if not args.skip_generate:
        try:
            generate_test_pixels(args.num_per_class, args.images_dir)
        except Exception as e:
            print(f"  {C.RED}Pixel generation failed: {e}{C.RST}")
            sys.exit(1)
    else:
        print(f"\n  {C.DIM}Skipping pixel generation (--skip-generate){C.RST}")

    # Step 2: Build custom harness
    if not args.skip_build:
        try:
            ok = build_custom_harness(force_rebuild=args.rebuild)
            if not ok:
                print(f"  {C.RED}Build failed{C.RST}")
                sys.exit(1)
        except Exception as e:
            print(f"  {C.RED}Build error: {e}{C.RST}")
            import traceback
            traceback.print_exc()
            sys.exit(1)
    else:
        print(f"\n  {C.DIM}Skipping build (--skip-build){C.RST}")

    # Step 3: Run simulation
    try:
        results = run_sim()
        if results is None:
            print(f"  {C.RED}Simulation failed{C.RST}")
            sys.exit(1)
    except Exception as e:
        print(f"  {C.RED}Simulation error: {e}{C.RST}")
        import traceback
        traceback.print_exc()
        sys.exit(1)

    # Step 4: Report
    summary = print_report(results)

    elapsed = time.time() - pipeline_start
    print(f"\n  {C.BLD}Total pipeline time: {elapsed:.1f}s{C.RST}")

    if summary and summary['accuracy'] >= 80:
        print(f"  {C.GRN}{C.BLD}ALL GOOD - Accuracy: {summary['accuracy']:.1f}%{C.RST}")
    elif summary:
        print(f"  {C.YEL}Accuracy: {summary['accuracy']:.1f}% - Some misclassifications detected{C.RST}")

    print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
