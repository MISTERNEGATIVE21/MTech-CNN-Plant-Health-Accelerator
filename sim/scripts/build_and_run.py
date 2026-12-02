#!/usr/bin/env python3
"""
Build a custom Verilator test harness and run it.

This script:
1. Discovers available test pixel files
2. Generates a C++ harness with those tests hardcoded
3. Compiles the harness and links against existing Verilated objects
4. Runs the simulation
5. Returns structured results
"""

import os
import sys
import glob
import json
import subprocess
import time
from datetime import datetime

SIM_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO_ROOT = os.path.dirname(SIM_DIR)
VERILOG_DIR = os.path.join(REPO_ROOT, "rtl", "behavioral_unrolled")
SIM_DATA_DIR = os.path.join(SIM_DIR, "test_data", "sim_data")
VL_BUILD_DIR = os.path.join(SIM_DIR, "vl_build")
RESULTS_DIR = os.path.join(SIM_DIR, "results")
try:
    res = subprocess.run(["verilator", "--getenv", "VERILATOR_ROOT"], capture_output=True, text=True, check=True)
    VERILATOR_ROOT = res.stdout.strip()
except Exception:
    VERILATOR_ROOT = "/usr/share/verilator"
VERILATOR_INCLUDE = os.path.join(VERILATOR_ROOT, "include")


def generate_harness(test_files, output_cpp):
    """Generate a C++ harness with the specified test files."""

    harness_template = r'''//============================================================================
// Auto-generated C++ Test Harness for Verilator CNN Simulation
// Generated: {timestamp}
// Tests: {num_tests}
//============================================================================

#include <iostream>
#include <fstream>
#include <vector>
#include <cstdint>
#include <cstdio>
#include <cstring>

#include "Vcnn_top_vl.h"
#include "verilated.h"

#define TOTAL_PIXELS 12288
#define MAX_WAIT_CYCLES 2000000

struct TestCase {{
    std::string filename;
    std::string class_name;
    int expected_class;
    int predicted_class;
    int32_t score_0;
    int32_t score_1;
    uint32_t cycles;
    bool timed_out;
    bool passed;
}};

std::vector<int32_t> load_pixels(const std::string& filename, bool& ok) {{
    std::vector<int32_t> pixels;
    std::ifstream file(filename);
    ok = false;
    if (!file.is_open()) {{
        std::cerr << "  [ERROR] Cannot open: " << filename << std::endl;
        return pixels;
    }}
    int32_t val;
    while (file >> val) pixels.push_back(val);
    ok = ((int)pixels.size() == TOTAL_PIXELS);
    if (!ok) {{
        std::cerr << "  [WARN] Got " << pixels.size() << " pixels, expected " << TOTAL_PIXELS << std::endl;
    }}
    return pixels;
}}

TestCase run_test(Vcnn_top_vl* dut, const std::string& filename,
                  const std::string& class_name, int expected_class,
                  vluint64_t& sim_time, int test_num) {{
    TestCase tc;
    tc.filename = filename;
    tc.class_name = class_name;
    tc.expected_class = expected_class;
    tc.predicted_class = -1;
    tc.score_0 = 0;
    tc.score_1 = 0;
    tc.cycles = 0;
    tc.timed_out = false;
    tc.passed = false;

    bool load_ok = false;
    std::vector<int32_t> pixels = load_pixels(filename, load_ok);
    if (!load_ok) {{ tc.timed_out = true; return tc; }}

    for (int i = 0; i < 5; i++) {{
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }}

    dut->start_inference = 1;
    dut->clk = 0; dut->eval(); sim_time++;
    dut->clk = 1; dut->eval(); sim_time++;
    dut->start_inference = 0;

    for (int i = 0; i < TOTAL_PIXELS; i++) {{
        dut->pixel_data = pixels[i];
        dut->pixel_valid = 1;
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }}

    dut->pixel_valid = 0;
    dut->pixel_data = 0;

    uint32_t wait_cycles = 0;
    while (!dut->inference_done && wait_cycles < MAX_WAIT_CYCLES) {{
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
        wait_cycles++;
    }}

    tc.cycles = wait_cycles;
    if (dut->inference_done) {{
        tc.score_0 = dut->class_score_0;
        tc.score_1 = dut->class_score_1;
        tc.predicted_class = dut->predicted_class;
        tc.passed = (tc.predicted_class == tc.expected_class);
    }} else {{
        tc.timed_out = true;
    }}

    for (int i = 0; i < 20; i++) {{
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }}

    // Machine-readable output for Python parsing
    if (tc.timed_out) {{
        printf("RESULT|%d|%s|%d|TIMEOUT|0|0|0|FAIL\n", test_num, tc.class_name.c_str(), tc.expected_class);
    }} else {{
        printf("RESULT|%d|%s|%d|%d|%d|%d|%u|%s\n",
               test_num, tc.class_name.c_str(), tc.expected_class,
               tc.predicted_class, tc.score_0, tc.score_1, tc.cycles,
               tc.passed ? "PASS" : "FAIL");
    }}
    fflush(stdout);

    return tc;
}}

int main(int argc, char** argv) {{
    Verilated::commandArgs(argc, argv);

    Vcnn_top_vl* dut = new Vcnn_top_vl;
    vluint64_t sim_time = 0;
    dut->rst_n = 0;
    dut->start_inference = 0;
    dut->pixel_data = 0;
    dut->pixel_valid = 0;

    for (int i = 0; i < 20; i++) {{
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }}
    dut->rst_n = 1;

    for (int i = 0; i < 10; i++) {{
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }}

    std::vector<TestCase> results;

{test_calls}

    int pass_count = 0;
    for (auto& r : results) if (r.passed) pass_count++;

    // Summary line
    int h_total = 0, h_pass = 0, u_total = 0, u_pass = 0;
    for (auto& r : results) {{
        if (r.expected_class == 0) {{ h_total++; if (r.passed) h_pass++; }}
        else {{ u_total++; if (r.passed) u_pass++; }}
    }}
    printf("SUMMARY|%zu|%d|%d|%d|%d|%d\n", results.size(), pass_count,
           h_total, h_pass, u_total, u_pass);
    fflush(stdout);

    dut->final();
    delete dut;
    return (pass_count == (int)results.size()) ? 0 : 1;
}}
'''

    # Generate test call code
    test_calls = []
    for i, (filename, class_name, expected) in enumerate(test_files):
        test_calls.append(
            f'    results.push_back(run_test(dut, "../test_data/sim_data/{filename}", '
            f'"{class_name}", {expected}, sim_time, {i+1}));'
        )

    code = harness_template.format(
        timestamp=datetime.now().isoformat(),
        num_tests=len(test_files),
        test_calls='\n'.join(test_calls)
    )

    with open(output_cpp, 'w') as f:
        f.write(code)

    return len(test_files)


def compile_harness(harness_cpp, obj_dir, output_binary):
    """Compile harness + Verilator runtime + link against existing archive."""
    os.makedirs(obj_dir, exist_ok=True)

    # Common compiler flags matching Verilator's settings (as list, not string)
    common_flags = [
        "-std=c++17", "-O2", "-DVERILATOR=1",
        f"-I{obj_dir}",
        f"-I{VERILATOR_INCLUDE}",
        f"-I{VERILATOR_INCLUDE}/vltstd",
        "-MMD",
        "-faligned-new", "-fcf-protection=none",
        "-Wno-bool-operation", "-Wno-sign-compare",
        "-Wno-unused-parameter", "-Wno-unused-variable",
    ]

    # Step 1: Compile the custom harness
    harness_o = os.path.join(obj_dir, "cnn_test_harness_auto.o")
    cmd = ["g++"] + common_flags + ["-c", "-o", harness_o, harness_cpp]
    print(f"  [1/3] Compiling harness...")
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
    if result.returncode != 0:
        print(f"  ERROR compiling harness:\n{result.stderr}")
        return False

    # Step 2: Compile Verilator runtime (verilated.cpp + verilated_threads.cpp)
    runtime_sources = [
        os.path.join(VERILATOR_INCLUDE, "verilated.cpp"),
        os.path.join(VERILATOR_INCLUDE, "verilated_threads.cpp"),
    ]
    runtime_objs = []
    for src in runtime_sources:
        basename = os.path.splitext(os.path.basename(src))[0]
        obj = os.path.join(obj_dir, f"{basename}.o")
        if not os.path.exists(obj) or os.path.getmtime(src) > os.path.getmtime(obj):
            cmd = ["g++"] + common_flags + ["-c", "-o", obj, src]
            print(f"  [2/3] Compiling runtime: {basename}.cpp")
            result = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
            if result.returncode != 0:
                print(f"  ERROR compiling {basename}:\n{result.stderr}")
                return False
        else:
            print(f"  [2/3] Runtime already compiled: {basename}.o")
        runtime_objs.append(obj)

    # Step 3: Link everything
    archive = os.path.join(obj_dir, "Vcnn_top_vl__ALL.a")
    verilated_all_o = os.path.join(obj_dir, "Vcnn_top_vl__ALL.o")

    link_objs = [harness_o, verilated_all_o] + runtime_objs + [archive]
    cmd = ["g++", "-std=c++17", "-O2"] + link_objs + [
        "-pthread", "-lpthread", "-latomic", "-lm",
        "-o", output_binary
    ]
    print(f"  [3/3] Linking: {len(link_objs)} objects -> {output_binary}")
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    if result.returncode != 0:
        print(f"  ERROR linking:\n{result.stderr[:2000]}")
        return False

    print(f"  Build SUCCESS: {output_binary}")
    return True


def run_simulation(binary_path):
    """Run the Verilator simulation and parse results."""
    result = subprocess.run(
        [binary_path],
        capture_output=True, text=True,
        cwd=VL_BUILD_DIR, timeout=600
    )
    return parse_output(result.stdout + result.stderr)


def parse_output(output):
    """Parse machine-readable output from the simulation."""
    results = []
    for line in output.split('\n'):
        line = line.strip()
        if line.startswith('RESULT|'):
            parts = line.split('|')
            if len(parts) >= 8:
                pred = parts[4]
                r = {
                    'test_num': int(parts[1]),
                    'class_name': parts[2],
                    'expected_class': int(parts[3]),
                    'predicted_class': int(pred) if pred != 'TIMEOUT' else -1,
                    'score_0': int(parts[5]) if pred != 'TIMEOUT' else 0,
                    'score_1': int(parts[6]) if pred != 'TIMEOUT' else 0,
                    'cycles': int(parts[7]) if pred != 'TIMEOUT' else 0,
                    'passed': parts[-1] == 'PASS',
                    'timed_out': pred == 'TIMEOUT',
                }
                results.append(r)
    return results
