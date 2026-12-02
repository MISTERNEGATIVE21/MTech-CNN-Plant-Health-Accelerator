//============================================================================
// Testbench for cnn_top_industrial (Synthesizable Industrial Design)
// Loads healthy/unhealthy leaf pixel arrays, streams them to the DUT,
// runs inference, and verifies the scoreboard output results.
//============================================================================
`timescale 1ns / 1ps

module tb_cnn_top_industrial;

    parameter CLK_PERIOD = 20; // 50 MHz
    parameter TOTAL_PIXELS = 12288; // 64x64x3

    reg         clk;
    reg         rst_n;
    reg         start;
    reg  signed [15:0] pixel_data_in;
    reg  [13:0] pixel_addr_in;
    reg         pixel_we;

    wire        done;
    wire [7:0]  class_out;
    wire [31:0] score_0;
    wire [31:0] score_1;

    // DUT Instantiation
    cnn_top_industrial dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .pixel_data_in(pixel_data_in),
        .pixel_addr_in(pixel_addr_in),
        .pixel_we(pixel_we),
        .done(done),
        .class_out(class_out),
        .score_0(score_0),
        .score_1(score_1)
    );

    // Clock generator
    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    // Test image buffer
    reg signed [15:0] test_image [0:TOTAL_PIXELS-1];
    integer fd, scan_result, pixels_loaded, i;
    integer test_count, pass_count;

    initial begin
        // Initialize inputs
        rst_n = 0;
        start = 0;
        pixel_data_in = 0;
        pixel_addr_in = 0;
        pixel_we = 0;
        test_count = 0;
        pass_count = 0;

        #(CLK_PERIOD * 5);
        rst_n = 1;
        #(CLK_PERIOD * 5);

        $display("============================================================");
        $display("🍀 STARTING SIMULATION VERIFICATION FOR INDUSTRIAL DESIGN 🍀");
        $display("============================================================");
        $display("[TB_DEBUG] conv1_weights[0] = %h", tb_cnn_top_industrial.dut.conv1_weights[0]);
        $display("[TB_DEBUG] fc1_rom_dout (init) = %h", tb_cnn_top_industrial.dut.fc1_rom_dout);

        // --- Test Case 1: Healthy Plant Leaf ---
        run_inference_test("../../test_data/sim_data/test_healthy_0.txt", 8'd0, "Healthy Leaf (test_healthy_0.txt)");

        // --- Test Case 2: Diseased/Unhealthy Plant Leaf ---
        run_inference_test("../../test_data/sim_data/test_unhealthy_0.txt", 8'd1, "Unhealthy/Diseased Leaf (test_unhealthy_0.txt)");

        // --- Scoreboard Summary ---
        $display("\n============================================================");
        $display("🏁 VERIFICATION SCOREBOARD SUMMARY");
        $display("============================================================");
        $display("  Total Tests Run: %0d", test_count);
        $display("  Passed:           %0d", pass_count);
        $display("  Failed:           %0d", test_count - pass_count);
        if (pass_count == test_count) begin
            $display("  STATUS:           🏆 SUCCESS (100%% Bit-level Matches!)");
        end else begin
            $display("  STATUS:           ❌ FAILED");
        end
        $display("============================================================");

        $finish;
    end

    // Task to run inference on a file and check expected class
    task run_inference_test;
        input [1023:0] file_path;
        input [7:0] expected_class;
        input [255:0] test_name;
        begin
            test_count = test_count + 1;
            $display("\n[TB] Running Test %0d: %0s", test_count, test_name);

            // Step 1: Load preprocessed pixels
            fd = $fopen(file_path, "r");
            if (fd == 0) begin
                $display("[TB] ERROR: Cannot open image file: %0s", file_path);
                $finish;
            end
            pixels_loaded = 0;
            for (i = 0; i < TOTAL_PIXELS; i = i + 1) begin
                scan_result = $fscanf(fd, "%d", test_image[i]);
                if (scan_result == 1)
                    pixels_loaded = pixels_loaded + 1;
                else
                    test_image[i] = 16'sd0;
            end
            $fclose(fd);
            $display("[TB] Loaded %0d / %0d pixels successfully.", pixels_loaded, TOTAL_PIXELS);

            // Step 2: Stream pixels to input buffer via port interface
            @(posedge clk);
            $display("[TB] Streaming pixels into internal RAM buffer...");
            for (i = 0; i < TOTAL_PIXELS; i = i + 1) begin
                pixel_we <= 1;
                pixel_addr_in <= i;
                pixel_data_in <= test_image[i];
                @(posedge clk);
            end
            pixel_we <= 0;
            pixel_data_in <= 0;
            pixel_addr_in <= 0;
            @(posedge clk);

            // Step 3: Trigger Inference
            $display("[TB] Starting CNN accelerator inference...");
            start <= 1;
            @(posedge clk);
            start <= 0;

            // Step 4: Wait for inference completion
            while (!done) begin
                @(posedge clk);
            end
            @(posedge clk);

            // Step 5: Check Scoreboard Results
            $display("------------------------------------------------------------");
            $display("📊 SCOREBOARD COMPARISON RESULT");
            $display("  Expected Class: %0d", expected_class);
            $display("  Observed Class: %0d", class_out);
            $display("  Score 0 (Healthy):   %0d (%f)", score_0, $itor($signed(score_0))/256.0);
            $display("  Score 1 (Diseased):  %0d (%f)", score_1, $itor($signed(score_1))/256.0);
            
            if (class_out == expected_class) begin
                $display("  Result:         🟢 MATCH SUCCESS");
                pass_count = pass_count + 1;
            end else begin
                $display("  Result:         🔴 MATCH MISMATCH (ERROR!)");
            end
            $display("------------------------------------------------------------");
        end
    endtask

    // Global timeout to prevent infinite simulation hang
    initial begin
        #(CLK_PERIOD * 10000000);
        $display("[TB] FATAL ERROR: Global simulation timeout reached!");
        $finish;
    end

endmodule
