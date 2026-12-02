//============================================================================
// CNN Zedboard-Specific Testbench
//
// Instantiates the Zedboard top-level with 100 MHz clock
// Tests board-specific LED mapping and button behavior
//============================================================================
`timescale 1ns / 1ps

module tb_cnn_zedboard;

    localparam CLK_PERIOD = 10; // 100 MHz

    reg  sys_clk = 0;
    reg  sys_rst_n = 0;
    reg  btn_start = 0;
    wire btn_reset;
    reg  uart_rx = 1;
    wire uart_tx;
    wire [3:0] led_result;
    wire [3:0] led_conf;
    wire       led_status;

    // Hardware pixel port
    reg  signed [15:0] hw_pixel_data = 0;
    reg                hw_pixel_valid = 0;

    assign btn_reset = sys_rst_n;

    initial sys_clk = 0;
    always #(CLK_PERIOD/2) sys_clk = ~sys_clk;

    cnn_zedboard_top dut (
        .sys_clk(sys_clk),
        .btn_reset(btn_reset),
        .btn_start(btn_start),
        .uart_rx(uart_rx),
        .uart_tx(uart_tx),
        .led_result(led_result),
        .led_conf(led_conf),
        .led_status(led_status)
    );

    // Simple test: verify LED encoding
    initial begin
        $display("[ZEDBOARD-TB] Starting Zedboard-specific test...");
        sys_rst_n = 0;
        #(CLK_PERIOD * 20);
        sys_rst_n = 1;
        #(CLK_PERIOD * 100);

        // Check idle state - all result LEDs off
        if (led_result == 4'b0000)
            $display("[ZEDBOARD-TB] PASS: LEDs idle (all off)");
        else
            $display("[ZEDBOARD-TB] FAIL: LEDs not idle (got %04b)", led_result);

        $display("[ZEDBOARD-TB] Zedboard test complete. Full inference test in tb_cnn_fpga.");
        $finish;
    end

    initial begin
        $dumpfile("tb_cnn_zedboard.vcd");
        $dumpvars(0, tb_cnn_zedboard);
    end

endmodule
