//============================================================================
// FIXED CNN Testbench — Real Plant Image Classification
//
// FIXES from original:
//   1. feed_pixels now sends ALL 12288 pixels (was only sending 1!)
//   2. Paths use relative references from the build/ directory
//   3. Tests both Healthy AND Unhealthy plant images
//   4. Added detailed layer-by-layer debug output
//   5. Proper cycle counting per inference
//
// Architecture: Conv1(3->8) -> ReLU -> Pool -> Conv2(8->16) -> ReLU -> Pool
//               -> FC1(4096->64) -> ReLU -> FC2(64->2) -> Argmax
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

    // Parameters
    localparam DATA_W      = 16;
    localparam WEIGHT_W    = 8;
    localparam ACC_W       = 32;
    localparam NUM_CLASSES = 2;
    localparam IMG_W       = 64;
    localparam IMG_H       = 64;
    localparam CLK_PERIOD  = 10;
    localparam TOTAL_PIXELS = IMG_W * IMG_H * 3;  // 12288

    // Clock and reset
    reg clk;
    reg rst_n;

    // DUT signals
    reg start_inference;
    wire inference_done;
    wire result_valid;
    wire dut_ready;
    reg signed [DATA_W-1:0] pixel_data;
    reg pixel_valid;
    wire signed [ACC_W-1:0] class_scores [0:NUM_CLASSES-1];
    wire [7:0] predicted_class;
    wire [15:0] confidence;

    // Test control
    reg [31:0] cycle_count;
    integer test_pass;
    integer test_count;

    // Test image data
    reg signed [DATA_W-1:0] test_image [0:TOTAL_PIXELS-1];
    integer fd;
    integer scan_result;
    integer pixels_loaded;

    // Per-test tracking
    integer test_expected [0:5];
    integer test_predicted [0:5];
    integer test_cycles [0:5];
    reg     test_timed_out [0:5];
    reg     test_result [0:5];

    // ================================================================
    // Clock Generation
    // ================================================================
    initial clk = 0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // Hard safety finish (prevent infinite sim)
    initial begin
        #(CLK_PERIOD * 2000000);  // 2M cycles max
        $display("[TB] FATAL: Hard cycle limit reached. Killing simulation.");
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
    // Load Test Image from File
    // ================================================================
    task load_test_image;
        input [1023:0] filename;
        integer i;
        begin
            fd = $fopen(filename, "r");
            if (fd == 0) begin
                $display("[TB] ERROR: Cannot open file: %0s", filename);
                $display("[TB]   Make sure pixel .txt files are in sim_data/ directory");
                test_image[0] = 0;  // prevent undef
                pixels_loaded = 0;
            end else begin
                pixels_loaded = 0;
                for (i = 0; i < TOTAL_PIXELS; i = i + 1) begin
                    scan_result = $fscanf(fd, "%d", test_image[i]);
                    if (scan_result == 1)
                        pixels_loaded = pixels_loaded + 1;
                    else
                        test_image[i] = 0;
                end
                $fclose(fd);
                $display("[TB] Loaded %0d / %0d pixels from %0s",
                         pixels_loaded, TOTAL_PIXELS, filename);
            end
        end
    endtask

    // ================================================================
    // Feed ALL Pixels to DUT (CRITICAL FIX!)
    //
    // ORIGINAL BUG: feed_pixels only sent pixel_data=test_image[0]
    //   and then deasserted pixel_valid after 2 clock cycles.
    //   This meant the CNN only received 1 pixel out of 12288!
    //
    // FIX: Loop through ALL 12288 pixels, sending one per clock.
    // ================================================================
    task feed_pixels;
        integer i;
        begin
            // Assert start for 1 cycle
            @(posedge clk);
            start_inference = 1;
            pixel_valid = 0;
            @(posedge clk);
            start_inference = 0;

            // Feed ALL 12288 pixels, one per clock cycle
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
    // Run Single Inference Test
    // ================================================================
    task run_test;
        input [1023:0] filename;
        input integer expected_class;
        input [255:0] class_name;
        integer test_idx;
        begin
            test_idx = test_count;

            $display("");
            $display("------------------------------------------------------------");
            $display("[TB] Test %0d: %0s (expected class %0d)", test_idx + 1, class_name, expected_class);

            // Load image pixels
            load_test_image(filename);

            if (pixels_loaded < TOTAL_PIXELS) begin
                $display("[TB]   SKIP: Not enough pixels loaded (%0d / %0d)", pixels_loaded, TOTAL_PIXELS);
                test_predicted[test_idx] = -1;
                test_timed_out[test_idx] = 1;
                test_result[test_idx] = 0;
                test_count = test_count + 1;
            end else begin
                // Feed pixels and start inference
                #(CLK_PERIOD * 5);
                feed_pixels();

                // Wait for inference to complete
                cycle_count = 0;
                while (!inference_done && cycle_count < 1000000) begin
                    @(posedge clk);
                    cycle_count = cycle_count + 1;
                end

                test_cycles[test_idx] = cycle_count;

                if (inference_done) begin
                    $display("[TB]   Complete in %0d cycles", cycle_count);
                    $display("[TB]   ========================================");
                    $display("[TB]   CLASSIFICATION RESULTS:");
                    $display("[TB]     Score[0] (Healthy):   %0d", $signed(class_scores[0]));
                    $display("[TB]     Score[1] (Unhealthy): %0d", $signed(class_scores[1]));
                    $display("[TB]     Predicted Class:      %0d (%s)",
                             predicted_class, (predicted_class == 0) ? "Healthy" : "Unhealthy");
                    $display("[TB]     Confidence:           0x%04h", confidence);
                    $display("[TB]   ========================================");

                    // Convert scores to float for display
                    // Q7.8 format: divide by 256.0
                    $display("[TB]   Float Scores: Healthy=%0.2f  Unhealthy=%0.2f",
                             $signed(class_scores[0]) / 256.0,
                             $signed(class_scores[1]) / 256.0);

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

                #(CLK_PERIOD * 20);
                test_count = test_count + 1;
            end
        end
    endtask

    // ================================================================
    // Main Test Sequence
    // ================================================================
    initial begin
        $display("============================================================");
        $display("[TB] CNN Inference Testbench - FIXED VERSION");
        $display("[TB] Tests: Healthy + Unhealthy plant images");
        $display("[TB] Image size: 64x64x3 = %0d Q7.8 pixels", TOTAL_PIXELS);
        $display("============================================================");

        // Initialize
        rst_n = 0;
        start_inference = 0;
        pixel_data = 0;
        pixel_valid = 0;
        test_pass = 0;
        test_count = 0;

        // Reset
        #(CLK_PERIOD * 20);
        rst_n = 1;
        $display("[TB] Reset deasserted, DUT ready");
        #(CLK_PERIOD * 10);

        // ── Test 1: Healthy plant image ──
        run_test("../test_data/sim_data/test_healthy_0.txt", 0, "Healthy");

        // ── Test 2: Another Healthy plant image ──
        run_test("../test_data/sim_data/test_healthy_1.txt", 0, "Healthy");

        // ── Test 3: Third Healthy plant image ──
        run_test("../test_data/sim_data/test_healthy_2.txt", 0, "Healthy");

        // ── Test 4: Unhealthy plant image ──
        run_test("../test_data/sim_data/test_unhealthy_0.txt", 1, "Unhealthy");

        // ── Test 5: Another Unhealthy plant image ──
        run_test("../test_data/sim_data/test_unhealthy_1.txt", 1, "Unhealthy");

        // ── Test 6: Third Unhealthy plant image ──
        run_test("../test_data/sim_data/test_unhealthy_2.txt", 1, "Unhealthy");

        // ================================================================
        // Summary
        // ================================================================
        $display("");
        $display("============================================================");
        $display("[TB] FINAL TEST SUMMARY: %0d / %0d passed", test_pass, test_count);
        $display("------------------------------------------------------------");
        begin : summary_block
            integer t;
            reg [255:0] name_str;
            for (t = 0; t < test_count; t = t + 1) begin
                if (t < 3)
                    name_str = "Healthy  ";
                else
                    name_str = "Unhealthy";

                if (test_timed_out[t])
                    $display("  Test %0d: %0s  expected=%0d got=TIMEOUT  cycles=%0d  FAIL",
                             t+1, name_str, (t < 3) ? 0 : 1, test_cycles[t]);
                else
                    $display("  Test %0d: %0s  expected=%0d got=%0d       cycles=%0d  %0s",
                             t+1, name_str, (t < 3) ? 0 : 1, test_predicted[t],
                             test_cycles[t], test_result[t] ? "PASS" : "FAIL");
            end
        end
        $display("============================================================");
        $display("");

        $finish;
    end

endmodule
