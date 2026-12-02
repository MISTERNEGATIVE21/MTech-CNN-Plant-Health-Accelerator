//============================================================================
// C++ Test Harness for Verilator CNN Simulation
//
// This harness mirrors the PyTorch image loading pipeline:
//   1. Load Q7.8 pixel values from .txt files (preprocessed by Python)
//   2. Stream ALL 12288 pixels to the CNN accelerator (one per clock)
//   3. Wait for inference_done
//   4. Read class scores and predicted class
//   5. Report results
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

#include "Vcnn_top_vl.h"
#include "verilated.h"

// Total pixels for 64x64x3 image
#define TOTAL_PIXELS 12288
#define CLK_PERIOD_NS 10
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
// This is the C++ equivalent of PyTorch's:
//   img = Image.open(path)
//   tensor = transforms.ToTensor()(img)
//   tensor = transforms.Normalize(mean, std)(tensor)
//   quantized = (tensor * 256).round().int()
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
                  << pixels.size() << std::endl;
    } else {
        ok = true;
    }

    return pixels;
}

// Run a single inference test
TestCase run_test(Vcnn_top_vl* dut, const std::string& filename,
                  const std::string& class_name, int expected_class, vluint64_t& sim_time) {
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

    std::cout << "  Loaded " << pixels.size() << " / " << TOTAL_PIXELS
              << " pixels from " << filename << std::endl;
    std::cout << "  First 6 pixels: " << pixels[0] << ", " << pixels[1] << ", "
              << pixels[2] << ", " << pixels[3] << ", " << pixels[4] << ", "
              << pixels[5] << " (CHW: R00,R10,R20,R01,R11,R21)" << std::endl;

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
    // This is the CRITICAL FIX - the original bug only sent 1 pixel
    // Now we stream ALL pixels like PyTorch feeds the entire tensor
    for (int i = 0; i < TOTAL_PIXELS; i++) {
        dut->pixel_data = pixels[i];  // Q7.8 fixed-point value
        dut->pixel_valid = 1;
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }

    // Deassert valid after all pixels sent
    dut->pixel_valid = 0;
    dut->pixel_data = 0;

    std::cout << "  Pixel stream complete: " << TOTAL_PIXELS
              << " pixels fed to DUT" << std::endl;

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

        std::cout << "  Inference complete in " << wait_cycles << " cycles" << std::endl;
        std::cout << "  ========================================" << std::endl;
        std::cout << "  CLASSIFICATION RESULTS:" << std::endl;
        printf("    Score[0] (Healthy):   %d  (float: %.4f)\n",
               tc.score_0, tc.score_0 / 256.0);
        printf("    Score[1] (Unhealthy): %d  (float: %.4f)\n",
               tc.score_1, tc.score_1 / 256.0);
        printf("    Predicted Class:      %d (%s)\n",
               tc.predicted_class,
               tc.predicted_class == 0 ? "Healthy" : "Unhealthy");
        std::cout << "  ========================================" << std::endl;

        if (tc.passed) {
            std::cout << "  >>> PASS <<<" << std::endl;
        } else {
            printf("  >>> FAIL <<< (expected %d, got %d)\n",
                   tc.expected_class, tc.predicted_class);
        }
    } else {
        tc.timed_out = true;
        std::cout << "  TIMEOUT after " << wait_cycles << " cycles" << std::endl;
    }

    // Cool-down
    for (int i = 0; i < 20; i++) {
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }

    return tc;
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);

    std::cout << "================================================================" << std::endl;
    std::cout << "[TB] CNN Inference Testbench - VERILATOR NATIVE EXECUTABLE" << std::endl;
    std::cout << "[TB]" << std::endl;
    std::cout << "[TB] Verilator compiles Verilog -> C++ -> native binary" << std::endl;
    std::cout << "[TB] This testbench mirrors PyTorch image loading:" << std::endl;
    std::cout << "[TB]   PyTorch: Image -> Resize(64) -> ToTensor() -> Normalize()" << std::endl;
    std::cout << "[TB]   Here: .txt file -> load_pixels() -> stream to DUT" << std::endl;
    std::cout << "[TB]" << std::endl;
    std::cout << "[TB]   PyTorch: model(tensor) -> all 12288 values at once" << std::endl;
    std::cout << "[TB]   Here: feed ALL pixels one/clock through pixel_data" << std::endl;
    std::cout << "[TB]" << std::endl;
    std::cout << "[TB] Image size: 64x64x3 = 12288 Q7.8 pixels" << std::endl;
    std::cout << "================================================================" << std::endl;

    // Create DUT
    Vcnn_top_vl* dut = new Vcnn_top_vl;

    // Initialize
    vluint64_t sim_time = 0;
    dut->rst_n = 0;
    dut->start_inference = 0;
    dut->pixel_data = 0;
    dut->pixel_valid = 0;

    // Reset for 20 cycles
    for (int i = 0; i < 20; i++) {
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }
    dut->rst_n = 1;
    std::cout << "[TB] Reset deasserted, DUT ready" << std::endl;

    // Additional settle cycles
    for (int i = 0; i < 10; i++) {
        dut->clk = 0; dut->eval(); sim_time++;
        dut->clk = 1; dut->eval(); sim_time++;
    }

    // Run tests
    std::vector<TestCase> results;

    // Test 1-3: Healthy plant images
    std::cout << "\n============================================================" << std::endl;
    std::cout << "[TB] Test 1: Healthy (expected class 0)" << std::endl;
    std::cout << "============================================================" << std::endl;
    results.push_back(run_test(dut, "../sim_data/test_healthy_0.txt", "Healthy", 0, sim_time));

    std::cout << "\n============================================================" << std::endl;
    std::cout << "[TB] Test 2: Healthy (expected class 0)" << std::endl;
    std::cout << "============================================================" << std::endl;
    results.push_back(run_test(dut, "../sim_data/test_healthy_1.txt", "Healthy", 0, sim_time));

    std::cout << "\n============================================================" << std::endl;
    std::cout << "[TB] Test 3: Healthy (expected class 0)" << std::endl;
    std::cout << "============================================================" << std::endl;
    results.push_back(run_test(dut, "../sim_data/test_healthy_2.txt", "Healthy", 0, sim_time));

    // Test 4-6: Unhealthy plant images
    std::cout << "\n============================================================" << std::endl;
    std::cout << "[TB] Test 4: Unhealthy (expected class 1)" << std::endl;
    std::cout << "============================================================" << std::endl;
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_0.txt", "Unhealthy", 1, sim_time));

    std::cout << "\n============================================================" << std::endl;
    std::cout << "[TB] Test 5: Unhealthy (expected class 1)" << std::endl;
    std::cout << "============================================================" << std::endl;
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_1.txt", "Unhealthy", 1, sim_time));

    std::cout << "\n============================================================" << std::endl;
    std::cout << "[TB] Test 6: Unhealthy (expected class 1)" << std::endl;
    std::cout << "============================================================" << std::endl;
    results.push_back(run_test(dut, "../sim_data/test_unhealthy_2.txt", "Unhealthy", 1, sim_time));

    // Summary
    int pass_count = 0;
    for (auto& r : results) {
        if (r.passed) pass_count++;
    }

    std::cout << "\n================================================================" << std::endl;
    std::cout << "[TB] FINAL TEST SUMMARY: " << pass_count << " / " << results.size() << " passed" << std::endl;
    std::cout << "----------------------------------------------------------------" << std::endl;
    for (size_t i = 0; i < results.size(); i++) {
        auto& r = results[i];
        if (r.timed_out) {
            printf("  Test %zu: %-10s  expected=%d got=TIMEOUT  cycles=%u  FAIL\n",
                   i+1, r.class_name.c_str(), r.expected_class, r.cycles);
        } else {
            printf("  Test %zu: %-10s  expected=%d got=%d       cycles=%u  %s  scores=[%d, %d]\n",
                   i+1, r.class_name.c_str(), r.expected_class, r.predicted_class,
                   r.cycles, r.passed ? "PASS" : "FAIL", r.score_0, r.score_1);
        }
    }
    std::cout << "================================================================" << std::endl;
    std::cout << "\n[TB] SCORE ANALYSIS:" << std::endl;
    std::cout << "[TB]   Healthy plants should have score_0 > score_1" << std::endl;
    std::cout << "[TB]   Unhealthy plants should have score_1 > score_0" << std::endl;
    std::cout << "[TB]   If all tests give the SAME class, check weight loading." << std::endl;
    std::cout << "[TB]   Verilator scores should match iverilog and Python reference." << std::endl;
    std::cout << std::endl;

    // Cleanup
    dut->final();
    delete dut;

    return (pass_count == (int)results.size()) ? 0 : 1;
}
