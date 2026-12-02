//============================================================================
// CNN Top-Level for Digilent Zedboard
//
// FPGA: Xilinx Zynq-7020 (XC7Z020-1CLG484)
// Clock: 100 MHz (from GCLK)
//
// LED Mapping:
//   LD0 = Status (heartbeat)
//   LD1 = Result bit 0 (Unhealthy indicator)
//   LD2 = Result bit 1 (Healthy indicator)
//   LD3-LD6 = Confidence bar graph
//============================================================================
`timescale 1ns / 1ps

module cnn_zedboard_top (
    // Clock
    input  wire sys_clk,        // 100 MHz GCLK (Y9)

    // Buttons
    input  wire btn_reset,      // BTNU (T18) - Reset
    input  wire btn_start,      // BTNC (P16) - Start inference

    // UART
    input  wire uart_rx,        // UART RX (Y4)
    output wire uart_tx,        // UART TX (V2)

    // LEDs
    output wire [3:0] led_result, // LD1-LD4
    output wire [3:0] led_conf,   // LD5-LD8
    output wire       led_status  // LD0
);

    cnn_fpga_top #(
        .SYS_CLK_FREQ(100000000),
        .CNN_CLK_DIV(4),
        .BAUD_RATE(115200),
        .IMG_W(64),
        .IMG_H(64)
    ) cnn_core (
        .sys_clk(sys_clk),
        .sys_rst_n(btn_reset),   // Active-low reset
        .uart_rx(uart_rx),
        .uart_tx(uart_tx),
        .btn_start(btn_start),
        .btn_reset(btn_reset),
        .led_result(led_result),
        .led_conf(led_conf),
        .led_status(led_status),
        .hw_pixel_data(16'sd0),   // Not used
        .hw_pixel_valid(1'b0)     // Not used
    );

endmodule
