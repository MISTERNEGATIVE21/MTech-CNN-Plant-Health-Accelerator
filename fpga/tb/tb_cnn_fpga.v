//============================================================================
// CNN FPGA Simulation Testbench
//
// Tests the full FPGA top-level module including:
//   - Clock generation and reset
//   - Pixel loading via direct hardware port
//   - Inference trigger
//   - LED output verification
//   - Result checking (Healthy vs Unhealthy)
//
// Usage with Iverilog:
//   iverilog -o sim/tb_cnn_fpga tb/tb_cnn_fpga.v rtl/cnn_fpga_top.v \
//           ../verilog/cnn_top_vl.v -I../verilog/mem
//   vvp sim/tb_cnn_fpga
//============================================================================
`timescale 1ns / 1ps

module tb_cnn_fpga;

    // ================================================================
    // Parameters
    // ================================================================
    localparam SYS_CLK_PERIOD = 8;   // 125 MHz = 8ns
    localparam DATA_W  = 16;
    localparam ACC_W   = 32;
    localparam IMG_W   = 64;
    localparam IMG_H   = 64;
    localparam TOTAL_PIXELS = IMG_W * IMG_H * 3; // 12288
    localparam MAX_WAIT = 20000000; // Max clock cycles to wait

    // ================================================================
    // Signals
    // ================================================================
    reg  sys_clk = 0;
    reg  sys_rst_n = 0;
    reg  btn_start = 0;
    wire btn_reset;
    reg  uart_rx = 1; // Idle high
    wire uart_tx;

    wire [3:0] led_result;
    wire [3:0] led_conf;
    wire       led_status;

    // Hardware pixel port (direct feed, bypasses UART)
    reg  signed [DATA_W-1:0] hw_pixel_data = 0;
    reg                       hw_pixel_valid = 0;

    assign btn_reset = sys_rst_n; // Shared reset signal

    // ================================================================
    // Clock Generation
    // ================================================================
    initial sys_clk = 0;
    always #(SYS_CLK_PERIOD/2) sys_clk = ~sys_clk;

    // Global timeout
    initial begin
        #(SYS_CLK_PERIOD * MAX_WAIT);
        $display("[TB] FATAL: Global timeout reached!");
        $finish;
    end

    // ================================================================
    // DUT Instantiation
    // ================================================================
    cnn_fpga_top #(
        .SYS_CLK_FREQ(125000000),
        .CNN_CLK_DIV(4),
        .BAUD_RATE(115200),
        .IMG_W(IMG_W),
        .IMG_H(IMG_H)
    ) dut (
        .sys_clk(sys_clk),
        .sys_rst_n(sys_rst_n),
        .uart_rx(uart_rx),
        .uart_tx(uart_tx),
        .btn_start(btn_start),
        .btn_reset(btn_reset),
        .led_result(led_result),
        .led_conf(led_conf),
        .led_status(led_status),
        .hw_pixel_data(hw_pixel_data),
        .hw_pixel_valid(hw_pixel_valid)
    );

    // ================================================================
    // Test Image Data
    // ================================================================
    reg signed [DATA_W-1:0] test_pixels [0:TOTAL_PIXELS-1];
    integer fd;
    integer scan_code;

    // Test tracking
    integer test_num = 0;
    integer pass_count = 0;
    integer total_tests = 0;

    // ================================================================
    // Task: Load pixel file
    // ================================================================
    task load_pixel_file;
        input [1023:0] filename;
        integer i;
        begin
            fd = $fopen(filename, "r");
            if (fd == 0) begin
                $display("[TB] ERROR: Cannot open pixel file: %0s", filename);
                $finish;
            end
            for (i = 0; i < TOTAL_PIXELS; i = i + 1) begin
                scan_code = $fscanf(fd, "%d", test_pixels[i]);
                if (scan_code != 1) test_pixels[i] = 0;
            end
            $fclose(fd);
            $display("[TB] Loaded %0d pixels from %0s", TOTAL_PIXELS, filename);
        end
    endtask

    // ================================================================
    // Task: Feed all pixels via hardware port and run inference
    // ================================================================
    task run_inference_hw;
        input [1023:0] filename;
        input integer expected_class;
        input [1023:0] test_name;
        integer i;
        integer wait_cnt;
        reg [3:0] result_leds;
        reg predicted;
        begin
            test_num = test_num + 1;
            total_tests = total_tests + 1;

            $display("");
            $display("============================================================");
            $display("[TB] Test %0d: %0s", test_num, test_name);
            $display("[TB]   Pixel file: %0s", filename);
            $display("[TB]   Expected:   %0s (%0d)",
                     expected_class == 0 ? "Healthy" : "Unhealthy", expected_class);
            $display("============================================================");

            // Load pixel data
            load_pixel_file(filename);

            // Reset
            sys_rst_n = 0;
            hw_pixel_valid = 0;
            hw_pixel_data = 0;
            btn_start = 0;
            #(SYS_CLK_PERIOD * 40);
            sys_rst_n = 1;
            #(SYS_CLK_PERIOD * 20);

            // Start inference + feed pixels
            btn_start = 1;
            for (i = 0; i < TOTAL_PIXELS; i = i + 1) begin
                hw_pixel_data  = test_pixels[i];
                hw_pixel_valid = 1;
                @(posedge sys_clk);
            end
            hw_pixel_valid = 0;
            hw_pixel_data  = 0;
            btn_start = 0;

            // Wait for result
            wait_cnt = 0;
            while (led_result == 4'b0000 && wait_cnt < MAX_WAIT) begin
                @(posedge sys_clk);
                wait_cnt = wait_cnt + 1;
            end

            // Wait a few more cycles for stability
            #(SYS_CLK_PERIOD * 100);

            // Check result
            result_leds = led_result;
            if (result_leds == 4'b0010) begin
                predicted = 0; // Healthy
                $display("[TB]   LED Result: 2'b0010 (Healthy - 2 LEDs)");
            end else if (result_leds == 4'b0001) begin
                predicted = 1; // Unhealthy
                $display("[TB]   LED Result: 2'b0001 (Unhealthy - 1 LED)");
            end else if (result_leds == 4'b1111) begin
                predicted = 1'bx; // Error
                $display("[TB]   LED Result: 2'b1111 (ERROR/TIMEOUT)");
            end else begin
                predicted = 1'bx;
                $display("[TB]   LED Result: 2'b%04b (UNKNOWN)", result_leds);
            end

            $display("[TB]   Confidence LEDs: 2'b%04b (%0d/4 bars)", led_conf, led_conf);

            // Pass/Fail
            if (predicted === expected_class) begin
                $display("[TB]   *** PASS ***");
                pass_count = pass_count + 1;
            end else begin
                $display("[TB]   *** FAIL *** (expected %0d, got %0d)", expected_class, predicted);
            end

            $display("[TB]   Wait cycles: %0d", wait_cnt);
        end
    endtask

    // ================================================================
    // Main Test Sequence
    // ================================================================
    initial begin
        $display("");
        $display("############################################################");
        $display("#  CNN FPGA TESTBENCH - Plant Health Detector              #");
        $display("#  Testing LED output encoding:                            #");
        $display("#    Healthy   = 2 LEDs (led_result = 4'b0010)             #");
        $display("#    Unhealthy = 1 LED  (led_result = 4'b0001)             #");
        $display("############################################################");
        $display("");

        // ============================================================
        // Test with real pixel data files
        // ============================================================
        // Healthy test images
        run_inference_hw("sim_data/test_healthy_0.txt", 0, "Healthy Image 0");
        run_inference_hw("sim_data/test_healthy_4.txt", 0, "Healthy Image 4");
        run_inference_hw("sim_data/test_healthy_8.txt", 0, "Healthy Image 8");

        // Unhealthy test images
        run_inference_hw("sim_data/test_unhealthy_0.txt", 1, "Unhealthy Image 0");
        run_inference_hw("sim_data/test_unhealthy_4.txt", 1, "Unhealthy Image 4");
        run_inference_hw("sim_data/test_unhealthy_8.txt", 1, "Unhealthy Image 8");

        // ============================================================
        // Summary
        // ============================================================
        $display("");
        $display("############################################################");
        $display("[TB] TEST SUMMARY: %0d / %0d passed", pass_count, total_tests);
        $display("############################################################");
        $display("");
        $display("LED Encoding Reference:");
        $display("  Healthy   = LED pattern 0010 (2 LEDs: bit1=1, bit0=0)");
        $display("  Unhealthy = LED pattern 0001 (1 LED:  bit0=1)");
        $display("  Error     = LED pattern 1111 (4 LEDs: all on)");
        $display("  Idle      = LED pattern 0000 (0 LEDs: all off)");
        $display("");
        $display("Confidence Bar Graph (led_conf[3:0]):");
        $display("  Very High = 1111 (4 bars)");
        $display("  High      = 0111 (3 bars)");
        $display("  Medium    = 0011 (2 bars)");
        $display("  Low       = 0001 (1 bar)");
        $display("  Very Low  = 0000 (0 bars)");
        $display("############################################################");

        $finish;
    end

    // ================================================================
    // Waveform Dump
    // ================================================================
    initial begin
        $dumpfile("tb_cnn_fpga.vcd");
        $dumpvars(0, tb_cnn_fpga);
    end

endmodule
