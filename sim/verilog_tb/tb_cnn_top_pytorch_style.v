//============================================================================
// PyTorch-Style CNN Testbench for Plant Health Classification
//
// THIS IS THE CORRECTED TESTBENCH that mirrors how PyTorch loads images
// and feeds them through the CNN pipeline.
//
// =========================================================================
// THE ORIGINAL BUG (tb_cnn_top.v):
// =========================================================================
//   The original feed_pixels task only sent 1 pixel:
//
//     task feed_pixels;
//         begin
//             @(posedge clk);
//             pixel_data = test_image[0];  // <-- BUG: Only pixel[0]!
//             pixel_valid = 1;
//             start_inference = 1;
//             @(posedge clk);
//             start_inference = 0;
//             pixel_valid = 0;             // <-- BUG: Deasserted after 1 clk!
//         end
//     endtask
//
//   This meant the CNN received ONLY 1 pixel out of 12288 (64x64x3).
//   The convolution, pooling, and FC layers operated on essentially zero
//   information - just the first pixel repeated across the input buffer
//   (all others were uninitialized/x).
//
// =========================================================================
// HOW PYTORCH LOADS IMAGES (and how this testbench mirrors it):
// =========================================================================
//
//   PyTorch Pipeline:                          This Testbench:
//   -----------------                          ---------------
//
//   1. Image.open(path)                        1. $fopen(filename, "r")
//      Loads raw RGB image from disk            Opens pixel file for reading
//
//   2. transforms.Resize(64)                   2. (Done by generate_test_pixels.py)
//      Resizes to 64x64                         Already resized before writing .txt
//
//   3. transforms.ToTensor()                   3. (Done by generate_test_pixels.py)
//      Converts to float [0,1] in CHW format    Converted to int Q7.8 in CHW format
//
//   4. transforms.Normalize(                   4. (Done by generate_test_pixels.py)
//        mean=[0.485,0.456,0.406],              Normalized with same ImageNet stats
//        std=[0.229,0.224,0.225])               before writing to .txt file
//
//   5. tensor * 256 (quantize to Q7.8)         5. $fscanf reads Q7.8 integers
//      Convert to fixed-point                   Same fixed-point representation
//
//   6. tensor.view(-1) -> 12288 elements       6. test_image[0..12287] array
//      Flatten to 1D                            Same flat array in CHW order
//
//   7. model.input = tensor                    7. Feed ALL 12288 pixels one-by-one
//      All pixels available at once             via pixel_data/pixel_valid handshake
//
//   The KEY difference: PyTorch makes all pixels available instantly,
//   but in hardware we stream them ONE PER CLOCK CYCLE through the
//   pixel_data/pixel_valid interface - exactly like a real CNN accelerator
//   would receive pixels from an image sensor or DMA engine.
//
// Architecture: Conv1(3->8) -> ReLU -> Pool -> Conv2(8->16) -> ReLU -> Pool
//               -> Flatten -> FC1(4096->64) -> ReLU -> FC2(64->2) -> Argmax
//============================================================================
`timescale 1ns / 1ps

module tb_cnn_top;

    /* verilator lint_off WIDTHEXPAND */
    /* verilator lint_off UNUSEDSIGNAL */
    /* verilator lint_off UNUSEDLOOP */
    /* verilator lint_off BLKSEQ */
    /* verilator lint_off UNDRIVEN */
    /* verilator lint_off UNOPTFLAT */
    /* verilator lint_off VARHIDDEN */
    /* verilator lint_off WIDTHTRUNC */
    /* verilator lint_off CASEINCOMPLETE */

    // ================================================================
    // Parameters (matching cnn_top.v and PyTorch model config)
    // ================================================================
    localparam DATA_W      = 16;     // 16-bit signed activations (Q7.8)
    localparam WEIGHT_W    = 8;      // 8-bit signed weights (Q0.7)
    localparam ACC_W       = 32;     // 32-bit accumulator
    localparam NUM_CLASSES = 2;      // Healthy (0) vs Unhealthy (1)
    localparam IMG_W       = 64;     // Image width  (PyTorch: transforms.Resize(64))
    localparam IMG_H       = 64;     // Image height (PyTorch: transforms.Resize(64))
    localparam IMG_CH      = 3;      // RGB channels
    localparam CLK_PERIOD  = 10;     // 100MHz clock (matches config.py)
    localparam TOTAL_PIXELS = IMG_CH * IMG_H * IMG_W;  // 3*64*64 = 12288

    // ================================================================
    // Clock and Reset
    // ================================================================
    reg clk;
    reg rst_n;

    // ================================================================
    // DUT Signals
    // ================================================================
    reg  start_inference;
    wire inference_done;
    wire result_valid;
    wire dut_ready;
    reg  signed [DATA_W-1:0] pixel_data;
    reg  pixel_valid;
    wire signed [ACC_W-1:0]  class_scores [0:NUM_CLASSES-1];
    wire [7:0] predicted_class;
    wire [15:0] confidence;

    // ================================================================
    // Test Control
    // ================================================================
    reg  [31:0] cycle_count;
    integer test_pass;
    integer test_count;

    // ================================================================
    // Image Storage
    // Just like PyTorch stores the entire image tensor in memory
    // before passing it to the model, we store all 12288 Q7.8 pixels
    // in this array before streaming them to the DUT.
    // ================================================================
    reg signed [DATA_W-1:0] test_image [0:TOTAL_PIXELS-1];
    integer fd;
    integer scan_result;
    integer pixels_loaded;

    // Per-test tracking (up to 8 tests: 4 healthy + 4 unhealthy)
    integer test_expected  [0:7];
    integer test_predicted [0:7];
    integer test_cycles    [0:7];
    reg     test_timed_out [0:7];
    reg     test_result    [0:7];
    reg [255:0] test_name  [0:7];

    // ================================================================
    // VCD Waveform Dump
    // ================================================================
    initial begin
        $dumpfile("cnn_simulation.vcd");
        $dumpvars(0, tb_cnn_top);
    end

    // ================================================================
    // Clock Generation: 100MHz (10ns period)
    // ================================================================
    initial clk = 0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // Global safety timeout (prevent infinite sim)
    initial begin
        #(CLK_PERIOD * 5000000);  // 5M cycles max
        $display("[TB] FATAL: Global timeout reached!");
        $finish;
    end

    // ================================================================
    // DUT Instantiation
    // ================================================================
    cnn_top #(
        .DATA_W(DATA_W),
        .WEIGHT_W(WEIGHT_W),
        .ACC_W(ACC_W),
        .NUM_CLASSES(NUM_CLASSES),
        .IMG_W(IMG_W),
        .IMG_H(IMG_H)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start_inference(start_inference),
        .inference_done(inference_done),
        .result_valid(result_valid),
        .dut_ready(dut_ready),
        .pixel_data(pixel_data),
        .pixel_valid(pixel_valid),
        .class_scores(class_scores),
        .predicted_class(predicted_class),
        .confidence(confidence)
    );

    // ================================================================
    // Task: load_test_image
    //
    // Mirrors PyTorch's:
    //   img = Image.open(path)
    //   img = transforms.Resize(64)(img)
    //   tensor = transforms.ToTensor()(img)           # [0,1] float, CHW
    //   tensor = transforms.Normalize(mean, std)(tensor)  # ImageNet stats
    //   quantized = (tensor * 256).round().int()       # Q7.8 fixed-point
    //
    // The .txt files already contain the preprocessed Q7.8 integers
    // because generate_test_pixels.py performed steps 1-4 above.
    // Here we just load them into the test_image array (like a tensor).
    // ================================================================
    task load_test_image;
        input [1023:0] filename;
        integer i;
        begin
            fd = $fopen(filename, "r");
            if (fd == 0) begin
                $display("[TB] ERROR: Cannot open file: %0s", filename);
                $display("[TB]   Run: python3 helpers/generate_test_pixels.py");
                pixels_loaded = 0;
                test_image[0] = 0;  // prevent undef
            end else begin
                pixels_loaded = 0;
                for (i = 0; i < TOTAL_PIXELS; i = i + 1) begin
                    scan_result = $fscanf(fd, "%d", test_image[i]);
                    if (scan_result == 1)
                        pixels_loaded = pixels_loaded + 1;
                    else
                        test_image[i] = 0;  // zero-fill on read error
                end
                $fclose(fd);
                $display("[TB] Loaded %0d / %0d pixels from %0s",
                         pixels_loaded, TOTAL_PIXELS, filename);

                // Print first few pixels to verify CHW ordering matches PyTorch
                $display("[TB]   Pixel[0..5] = %0d, %0d, %0d, %0d, %0d, %0d  (CHW: R00,R10,R20,R01,R11,R21)",
                         $signed(test_image[0]), $signed(test_image[1]),
                         $signed(test_image[2]), $signed(test_image[3]),
                         $signed(test_image[4]), $signed(test_image[5]));
            end
        end
    endtask

    // ================================================================
    // Task: feed_pixels  (THE CRITICAL FIX!)
    //
    // ORIGINAL BUG: Only sent 1 pixel (test_image[0]) and deasserted
    //   pixel_valid after 2 clock cycles. The CNN received just 1 pixel!
    //
    // FIX: Stream ALL 12288 pixels, one per clock cycle, through the
    //   pixel_data/pixel_valid handshake interface.
    //
    // This mirrors how PyTorch passes the entire image tensor to the model:
    //   output = model(tensor)  # All 12288 values available at once
    //
    // In hardware, the equivalent is streaming all pixels through the
    // input port sequentially. The DUT's S_LOAD_PIX state collects them
    // into input_buf[] (same as PyTorch's tensor stored in memory).
    //
    // Protocol:
    //   Cycle 0: Assert start_inference=1 (pulse for 1 cycle)
    //   Cycle 1: Deassert start_inference, begin pixel stream
    //   Cycle 2..12289: pixel_data=test_image[i], pixel_valid=1
    //   Cycle 12290: pixel_valid=0 (end of stream)
    // ================================================================
    task feed_pixels;
        integer i;
        begin
            // Pulse start_inference for 1 clock cycle (like pressing "GO")
            @(posedge clk);
            start_inference = 1;
            pixel_valid = 0;
            pixel_data = 0;
            @(posedge clk);
            start_inference = 0;

            // Stream ALL 12288 pixels to DUT, one per clock cycle
            // This is the hardware equivalent of: model.input = tensor
            for (i = 0; i < TOTAL_PIXELS; i = i + 1) begin
                pixel_data = test_image[i];
                pixel_valid = 1;
                @(posedge clk);
            end

            // Deassert valid after all pixels sent
            pixel_valid = 0;
            pixel_data = 0;
            $display("[TB] Pixel stream complete: %0d pixels fed to DUT", TOTAL_PIXELS);
        end
    endtask

    // ================================================================
    // Task: run_single_test
    //
    // Mirrors PyTorch's inference loop:
    //   with torch.no_grad():
    //       output = model(input_tensor)
    //       pred = output.argmax(dim=1)
    //       confidence = torch.softmax(output, dim=1).max()
    // ================================================================
    task run_single_test;
        input [1023:0] filename;
        input integer expected_class;
        input [255:0] class_name;
        integer test_idx;
        begin
            test_idx = test_count;

            $display("");
            $display("============================================================");
            $display("[TB] Test %0d: %0s (expected class %0d)", test_idx + 1, class_name, expected_class);
            $display("============================================================");

            // Step 1: Load image (like PyTorch DataLoader)
            load_test_image(filename);

            if (pixels_loaded < TOTAL_PIXELS) begin
                $display("[TB]   SKIP: Not enough pixels loaded (%0d / %0d)", pixels_loaded, TOTAL_PIXELS);
                test_predicted[test_idx] = -1;
                test_timed_out[test_idx] = 1;
                test_result[test_idx] = 0;
                test_name[test_idx] = class_name;
                test_count = test_count + 1;
            end else begin
                // Step 2: Wait for DUT to be ready
                #(CLK_PERIOD * 5);

                // Step 3: Feed ALL pixels and start inference
                //         (like: output = model(tensor))
                feed_pixels();

                // Step 4: Wait for inference to complete
                //         (PyTorch is instant; hardware takes cycles)
                cycle_count = 0;
                while (!inference_done && cycle_count < 2000000) begin
                    @(posedge clk);
                    cycle_count = cycle_count + 1;
                end

                test_cycles[test_idx] = cycle_count;
                test_expected[test_idx] = expected_class;
                test_name[test_idx] = class_name;

                if (inference_done) begin
                    $display("[TB]   Inference complete in %0d cycles", cycle_count);
                    $display("[TB]   ========================================");
                    $display("[TB]   CLASSIFICATION RESULTS:");
                    $display("[TB]     Score[0] (Healthy):   %0d  (float: %0.4f)",
                             $signed(class_scores[0]), $signed(class_scores[0]) / 256.0);
                    $display("[TB]     Score[1] (Unhealthy): %0d  (float: %0.4f)",
                             $signed(class_scores[1]), $signed(class_scores[1]) / 256.0);
                    $display("[TB]     Predicted Class:      %0d (%s)",
                             predicted_class, (predicted_class == 0) ? "Healthy" : "Unhealthy");
                    $display("[TB]     Confidence:           0x%04h", confidence);
                    $display("[TB]   ========================================");

                    test_predicted[test_idx] = predicted_class;
                    test_timed_out[test_idx] = 0;

                    if (predicted_class == expected_class) begin
                        $display("[TB]   >>> PASS <<<");
                        test_result[test_idx] = 1;
                        test_pass = test_pass + 1;
                    end else begin
                        $display("[TB]   >>> FAIL <<< (expected %0d, got %0d)", expected_class, predicted_class);
                        test_result[test_idx] = 0;
                    end
                end else begin
                    $display("[TB]   TIMEOUT after %0d cycles", cycle_count);
                    test_predicted[test_idx] = -1;
                    test_timed_out[test_idx] = 1;
                    test_result[test_idx] = 0;
                end

                // Cool-down between tests
                #(CLK_PERIOD * 20);
                test_count = test_count + 1;
            end
        end
    endtask

    // ================================================================
    // Main Test Sequence
    //
    // This mirrors a PyTorch evaluation loop:
    //   for images, labels in test_loader:
    //       outputs = model(images)
    //       preds = outputs.argmax(1)
    //       correct += (preds == labels).sum()
    // ================================================================
    initial begin
        $display("================================================================");
        $display("[TB] CNN Inference Testbench - PYTORCH-STYLE (FIXED)");
        $display("[TB]");
        $display("[TB] How PyTorch loads images vs this testbench:");
        $display("[TB]   PyTorch: Image -> Resize(64) -> ToTensor() -> Normalize()");
        $display("[TB]   Verilog: .txt file -> $fscanf -> test_image[12288]");
        $display("[TB]");
        $display("[TB]   PyTorch: model(tensor) -> all 12288 values at once");
        $display("[TB]   Verilog: feed_pixels() -> stream 1 pixel/clock");
        $display("[TB]");
        $display("[TB] Image size: 64x64x3 = %0d Q7.8 pixels", TOTAL_PIXELS);
        $display("[TB] Tests: 4 Healthy + 4 Unhealthy plant images");
        $display("================================================================");

        // Initialize all signals
        rst_n = 0;
        start_inference = 0;
        pixel_data = 0;
        pixel_valid = 0;
        test_pass = 0;
        test_count = 0;

        // Reset the DUT (like model.eval() + resetting internal state)
        #(CLK_PERIOD * 20);
        rst_n = 1;
        $display("[TB] Reset deasserted, DUT ready");
        #(CLK_PERIOD * 10);

        // ── Test 1: Healthy plant image ──
        run_single_test("../test_data/sim_data/test_healthy_0.txt", 0, "Healthy");

        // ── Test 2: Another Healthy plant image ──
        run_single_test("../test_data/sim_data/test_healthy_1.txt", 0, "Healthy");

        // ── Test 3: Third Healthy plant image ──
        run_single_test("../test_data/sim_data/test_healthy_2.txt", 0, "Healthy");

        // ── Test 4: Fourth Healthy plant image ──
        run_single_test("../test_data/sim_data/test_healthy_3.txt", 0, "Healthy");

        // ── Test 5: Unhealthy plant image ──
        run_single_test("../test_data/sim_data/test_unhealthy_0.txt", 1, "Unhealthy");

        // ── Test 6: Another Unhealthy plant image ──
        run_single_test("../test_data/sim_data/test_unhealthy_1.txt", 1, "Unhealthy");

        // ── Test 7: Third Unhealthy plant image ──
        run_single_test("../test_data/sim_data/test_unhealthy_2.txt", 1, "Unhealthy");

        // ── Test 8: Fourth Unhealthy plant image ──
        run_single_test("../test_data/sim_data/test_unhealthy_3.txt", 1, "Unhealthy");

        // ================================================================
        // Summary (like PyTorch: print(f"Accuracy: {correct}/{total}"))
        // ================================================================
        $display("");
        $display("================================================================");
        $display("[TB] FINAL TEST SUMMARY: %0d / %0d passed", test_pass, test_count);
        $display("----------------------------------------------------------------");
        begin : summary_block
            integer t;
            for (t = 0; t < test_count; t = t + 1) begin
                if (test_timed_out[t])
                    $display("  Test %0d: %-10s  expected=%0d got=TIMEOUT  cycles=%0d  FAIL",
                             t+1, test_name[t], test_expected[t], test_cycles[t]);
                else
                    $display("  Test %0d: %-10s  expected=%0d got=%0d       cycles=%0d  %0s",
                             t+1, test_name[t], test_expected[t], test_predicted[t],
                             test_cycles[t], test_result[t] ? "PASS" : "FAIL");
            end
        end
        $display("================================================================");
        $display("");
        $display("[TB] SCORE ANALYSIS:");
        $display("[TB]   If most healthy plants get class=0 and unhealthy get class=1,");
        $display("[TB]   the convolution and FC weights are working correctly.");
        $display("[TB]   If all tests give the SAME class, the model may need retraining");
        $display("[TB]   or the weights may not have been loaded properly.");
        $display("");

        $finish;
    end

endmodule
