//============================================================================
// Auto-generated C++ Test Harness for Verilator CNN Simulation
// Generated: 2026-05-24T17:31:03.516019
// Tests: 40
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

struct TestCase {
    std::string filename;
    std::string class_name;
    int expected_class;
    int predicted_class;
    int32_t score_0;
    int32_t score_1;
    uint32_t cycles;
    bool timed_out;
    bool passed;
};

std::vector<int32_t> load_pixels(const std::string& filename, bool& ok) {
    std::vector<int32_t> pixels;
    std::ifstream file(filename);
    ok = false;
    if (!file.is_open()) {
        std::cerr << "  [ERROR] Cannot open: " << filename << std::endl;
        return pixels;
    }
    int32_t val;
    while (file >> val) pixels.push_back(val);
    ok = ((int)pixels.size() == TOTAL_PIXELS);
    if (!ok) {
        std::cerr << "  [WARN] Got " << pixels.size() << " pixels, expected " << TOTAL_PIXELS << std::endl;
    }
    return pixels;
}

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

    bool load_ok = false;
    std::vector<int32_t> pixels = load_pixels(filename, load_ok);
    if (!load_ok) { tc.timed_out = true; return tc; }

    for (int i = 0; i < 5; i++) {
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }

    dut->start_inference = 1;
    dut->clk = 0; dut->eval(); sim_time++;
    dut->clk = 1; dut->eval(); sim_time++;
    dut->start_inference = 0;

    for (int i = 0; i < TOTAL_PIXELS; i++) {
        dut->pixel_data = pixels[i];
        dut->pixel_valid = 1;
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }

    dut->pixel_valid = 0;
    dut->pixel_data = 0;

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
        tc.passed = (tc.predicted_class == tc.expected_class);
    } else {
        tc.timed_out = true;
    }

    for (int i = 0; i < 20; i++) {
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }

    // Machine-readable output for Python parsing
    if (tc.timed_out) {
        printf("RESULT|%d|%s|%d|TIMEOUT|0|0|0|FAIL\n", test_num, tc.class_name.c_str(), tc.expected_class);
    } else {
        printf("RESULT|%d|%s|%d|%d|%d|%d|%u|%s\n",
               test_num, tc.class_name.c_str(), tc.expected_class,
               tc.predicted_class, tc.score_0, tc.score_1, tc.cycles,
               tc.passed ? "PASS" : "FAIL");
    }
    fflush(stdout);

    return tc;
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);

    Vcnn_top_vl* dut = new Vcnn_top_vl;
    vluint64_t sim_time = 0;
    dut->rst_n = 0;
    dut->start_inference = 0;
    dut->pixel_data = 0;
    dut->pixel_valid = 0;

    for (int i = 0; i < 20; i++) {
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }
    dut->rst_n = 1;

    for (int i = 0; i < 10; i++) {
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }

    std::vector<TestCase> results;

    results.push_back(run_test(dut, "../sim_data/test_healthy_0.txt", "Healthy", 0, sim_time, 1));
    results.push_back(run_test(dut, "../sim_data/test_healthy_1.txt", "Healthy", 0, sim_time, 2));
    results.push_back(run_test(dut, "../sim_data/test_healthy_10.txt", "Healthy", 0, sim_time, 3));
    results.push_back(run_test(dut, "../sim_data/test_healthy_11.txt", "Healthy", 0, sim_time, 4));
    results.push_back(run_test(dut, "../sim_data/test_healthy_12.txt", "Healthy", 0, sim_time, 5));
    results.push_back(run_test(dut, "../sim_data/test_healthy_13.txt", "Healthy", 0, sim_time, 6));
    results.push_back(run_test(dut, "../sim_data/test_healthy_14.txt", "Healthy", 0, sim_time, 7));
    results.push_back(run_test(dut, "../sim_data/test_healthy_15.txt", "Healthy", 0, sim_time, 8));
    results.push_back(run_test(dut, "../sim_data/test_healthy_16.txt", "Healthy", 0, sim_time, 9));
    results.push_back(run_test(dut, "../sim_data/test_healthy_17.txt", "Healthy", 0, sim_time, 10));
    results.push_back(run_test(dut, "../sim_data/test_healthy_18.txt", "Healthy", 0, sim_time, 11));
    results.push_back(run_test(dut, "../sim_data/test_healthy_19.txt", "Healthy", 0, sim_time, 12));
    results.push_back(run_test(dut, "../sim_data/test_healthy_2.txt", "Healthy", 0, sim_time, 13));
    results.push_back(run_test(dut, "../sim_data/test_healthy_3.txt", "Healthy", 0, sim_time, 14));
    results.push_back(run_test(dut, "../sim_data/test_healthy_4.txt", "Healthy", 0, sim_time, 15));
    results.push_back(run_test(dut, "../sim_data/test_healthy_5.txt", "Healthy", 0, sim_time, 16));
    results.push_back(run_test(dut, "../sim_data/test_healthy_6.txt", "Healthy", 0, sim_time, 17));
    results.push_back(run_test(dut, "../sim_data/test_healthy_7.txt", "Healthy", 0, sim_time, 18));
    results.push_back(run_test(dut, "../sim_data/test_healthy_8.txt", "Healthy", 0, sim_time, 19));
    results.push_back(run_test(dut, "../sim_data/test_healthy_9.txt", "Healthy", 0, sim_time, 20));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_0.txt", "Unhealthy", 1, sim_time, 21));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_1.txt", "Unhealthy", 1, sim_time, 22));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_10.txt", "Unhealthy", 1, sim_time, 23));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_11.txt", "Unhealthy", 1, sim_time, 24));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_12.txt", "Unhealthy", 1, sim_time, 25));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_13.txt", "Unhealthy", 1, sim_time, 26));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_14.txt", "Unhealthy", 1, sim_time, 27));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_15.txt", "Unhealthy", 1, sim_time, 28));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_16.txt", "Unhealthy", 1, sim_time, 29));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_17.txt", "Unhealthy", 1, sim_time, 30));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_18.txt", "Unhealthy", 1, sim_time, 31));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_19.txt", "Unhealthy", 1, sim_time, 32));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_2.txt", "Unhealthy", 1, sim_time, 33));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_3.txt", "Unhealthy", 1, sim_time, 34));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_4.txt", "Unhealthy", 1, sim_time, 35));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_5.txt", "Unhealthy", 1, sim_time, 36));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_6.txt", "Unhealthy", 1, sim_time, 37));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_7.txt", "Unhealthy", 1, sim_time, 38));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_8.txt", "Unhealthy", 1, sim_time, 39));
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_9.txt", "Unhealthy", 1, sim_time, 40));

    int pass_count = 0;
    for (auto& r : results) if (r.passed) pass_count++;

    // Summary line
    int h_total = 0, h_pass = 0, u_total = 0, u_pass = 0;
    for (auto& r : results) {
        if (r.expected_class == 0) { h_total++; if (r.passed) h_pass++; }
        else { u_total++; if (r.passed) u_pass++; }
    }
    printf("SUMMARY|%zu|%d|%d|%d|%d|%d\n", results.size(), pass_count,
           h_total, h_pass, u_total, u_pass);
    fflush(stdout);

    dut->final();
    delete dut;
    return (pass_count == (int)results.size()) ? 0 : 1;
}
