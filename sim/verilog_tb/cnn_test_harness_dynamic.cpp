//============================================================================
// Dynamic C++ Test Harness for Verilator CNN Simulation
//
// Accepts test files via command-line arguments:
//   ./cnn_verilator_sim [--data-dir DIR] test_healthy_0.txt 0 test_unhealthy_0.txt 1 ...
//
// Each test is specified as: <filename> <expected_class>
// Files are looked up relative to --data-dir (default: ../sim_data)
//============================================================================

#include <iostream>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <algorithm>

#include "Vcnn_top_vl.h"
#include "verilated.h"

// Total pixels for 64x64x3 image
#define TOTAL_PIXELS 12288
#define MAX_WAIT_CYCLES 2000000

// Test case definition
struct TestCase {
    std::string filename;
    std::string class_name;
    int expected_class;
    int predicted_class;
    int32_t score_0;  // Healthy
    int32_t score_1;  // Unhealthy
    uint32_t cycles;
    bool timed_out;
    bool passed;
};

// Load pixel values from .txt file (Q7.8 fixed-point integers)
std::vector<int32_t> load_pixels(const std::string& filename, bool& ok) {
    std::vector<int32_t> pixels;
    std::ifstream file(filename);
    ok = false;

    if (!file.is_open()) {
        std::cerr << "  [ERROR] Cannot open file: " << filename << std::endl;
        return pixels;
    }

    int32_t val;
    while (file >> val) {
        pixels.push_back(val);
    }

    if ((int)pixels.size() != TOTAL_PIXELS) {
        std::cerr << "  [WARN] Expected " << TOTAL_PIXELS << " pixels, got "
                  << pixels.size() << " in " << filename << std::endl;
    } else {
        ok = true;
    }

    return pixels;
}

// Run a single inference test
TestCase run_test(Vcnn_top_vl* dut, const std::string& filename,
                  const std::string& class_name, int expected_class,
                  vluint64_t& sim_time, int test_num) {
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

    // Load pixel data from file
    bool load_ok = false;
    std::vector<int32_t> pixels = load_pixels(filename, load_ok);
    if (!load_ok) {
        tc.timed_out = true;
        return tc;
    }

    // Wait a few cycles
    for (int i = 0; i < 5; i++) {
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }

    // Pulse start_inference for 1 clock cycle
    dut->start_inference = 1;
    dut->clk = 0; dut->eval(); sim_time++;
    dut->clk = 1; dut->eval(); sim_time++;
    dut->start_inference = 0;

    // Feed ALL 12288 pixels, one per clock cycle
    for (int i = 0; i < TOTAL_PIXELS; i++) {
        dut->pixel_data = pixels[i];
        dut->pixel_valid = 1;
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }

    // Deassert valid after all pixels sent
    dut->pixel_valid = 0;
    dut->pixel_data = 0;

    // Wait for inference_done
    uint32_t wait_cycles = 0;
    while (!dut->inference_done && wait_cycles < MAX_WAIT_CYCLES) {
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
        wait_cycles++;
    }

    tc.cycles = wait_cycles;

    if (dut->inference_done) {
        tc.score_0 = dut->class_score_0;
        tc.score_1 = dut->class_score_1;
        tc.predicted_class = dut->predicted_class;
        tc.timed_out = false;
        tc.passed = (tc.predicted_class == tc.expected_class);
    } else {
        tc.timed_out = true;
    }

    // Cool-down
    for (int i = 0; i < 20; i++) {
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }

    // Print result line (machine-readable for Python parsing)
    if (tc.timed_out) {
        printf("RESULT|%d|%s|%d|TIMEOUT|0|0|0|FAIL\n",
               test_num, tc.class_name.c_str(), tc.expected_class);
    } else {
        printf("RESULT|%d|%s|%d|%d|%d|%d|%u|%s\n",
               test_num, tc.class_name.c_str(), tc.expected_class,
               tc.predicted_class, tc.score_0, tc.score_1, tc.cycles,
               tc.passed ? "PASS" : "FAIL");
    }
    fflush(stdout);

    return tc;
}

void print_usage(const char* prog) {
    std::cerr << "Usage: " << prog << " [options] <file> <class> [<file> <class> ...]" << std::endl;
    std::cerr << "  Options:" << std::endl;
    std::cerr << "    --data-dir DIR   Set test data directory (default: ../sim_data)" << std::endl;
    std::cerr << "    --quiet          Reduce output verbosity" << std::endl;
    std::cerr << "  Each test: <filename> <expected_class>" << std::endl;
    std::cerr << "  Example: " << prog << " test_healthy_0.txt 0 test_unhealthy_0.txt 1" << std::endl;
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);

    std::string data_dir = "../sim_data";
    bool quiet = false;
    std::vector<std::pair<std::string, int>> tests;

    // Parse arguments
    int i = 1;
    while (i < argc) {
        std::string arg = argv[i];
        if (arg == "--data-dir" && i + 1 < argc) {
            data_dir = argv[++i];
        } else if (arg == "--quiet") {
            quiet = true;
        } else if (arg == "--help" || arg == "-h") {
            print_usage(argv[0]);
            return 0;
        } else {
            // Must be filename + expected_class pairs
            if (i + 1 < argc) {
                std::string filename = arg;
                int expected_class = atoi(argv[++i]);
                tests.push_back({filename, expected_class});
            }
        }
        i++;
    }

    if (tests.empty()) {
        print_usage(argv[0]);
        return 1;
    }

    if (!quiet) {
        std::cout << "================================================================" << std::endl;
        std::cout << "[TB] CNN Inference Testbench - VERILATOR NATIVE EXECUTABLE" << std::endl;
        std::cout << "[TB] Running " << tests.size() << " tests from " << data_dir << std::endl;
        std::cout << "[TB] Image size: 64x64x3 = 12288 Q7.8 pixels" << std::endl;
        std::cout << "================================================================" << std::endl;
    }

    // Create DUT
    Vcnn_top_vl* dut = new Vcnn_top_vl;

    // Initialize
    vluint64_t sim_time = 0;
    dut->rst_n = 0;
    dut->start_inference = 0;
    dut->pixel_data = 0;
    dut->pixel_valid = 0;

    // Reset for 20 cycles
    for (int j = 0; j < 20; j++) {
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }
    dut->rst_n = 1;

    // Settle
    for (int j = 0; j < 10; j++) {
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }

    // Run tests
    std::vector<TestCase> results;
    for (size_t t = 0; t < tests.size(); t++) {
        std::string filepath = data_dir + "/" + tests[t].first;
        std::string class_name = (tests[t].second == 0) ? "Healthy" : "Unhealthy";

        if (!quiet) {
            std::cout << "\n[Test " << (t+1) << "/" << tests.size() << "] "
                      << class_name << " - " << tests[t].first << std::endl;
        }

        results.push_back(run_test(dut, filepath, class_name, tests[t].second,
                                   sim_time, (int)(t + 1)));
    }

    // Summary
    int pass_count = 0;
    int timeout_count = 0;
    int healthy_correct = 0, healthy_total = 0;
    int unhealthy_correct = 0, unhealthy_total = 0;

    for (auto& r : results) {
        if (r.passed) pass_count++;
        if (r.timed_out) timeout_count++;
        if (r.expected_class == 0) {
            healthy_total++;
            if (r.passed) healthy_correct++;
        } else {
            unhealthy_total++;
            if (r.passed) unhealthy_correct++;
        }
    }

    std::cout << "\n================================================================" << std::endl;
    printf("SUMMARY|%zu|%d|%d|%d|%d|%d|%d|%d\n",
           results.size(), pass_count, (int)results.size() - pass_count,
           timeout_count, healthy_total, healthy_correct,
           unhealthy_total, unhealthy_correct);
    std::cout << "================================================================" << std::endl;

    if (!quiet) {
        std::cout << "\n[TB] DETAILED RESULTS:" << std::endl;
        std::cout << "[TB]   Healthy accuracy:   " << healthy_correct << "/" << healthy_total
                  << " (" << (healthy_total ? 100.0*healthy_correct/healthy_total : 0) << "%)" << std::endl;
        std::cout << "[TB]   Unhealthy accuracy: " << unhealthy_correct << "/" << unhealthy_total
                  << " (" << (unhealthy_total ? 100.0*unhealthy_correct/unhealthy_total : 0) << "%)" << std::endl;
        std::cout << "[TB]   Overall accuracy:   " << pass_count << "/" << results.size()
                  << " (" << (results.size() ? 100.0*pass_count/results.size() : 0) << "%)" << std::endl;
    }

    // Cleanup
    dut->final();
    delete dut;

    return (pass_count == (int)results.size()) ? 0 : 1;
}
