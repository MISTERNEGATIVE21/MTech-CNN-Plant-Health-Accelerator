//============================================================================
// CNN Top-Level for Digilent Zybo Z10
//
// FPGA: Xilinx Zynq-7010 (XC7Z010-1CLG400C)
// Clock: 125 MHz (from GCLK)
//
// LED Mapping:
//   LD0 = Status (heartbeat)
//   LD1 = Result bit 0 (Unhealthy indicator)
//   LD2 = Result bit 1 (Healthy indicator)
//   LD3 = Confidence bar MSB
//   LD4-LD6 = Confidence bar [2:0]
//============================================================================
`timescale 1ns / 1ps

module cnn_zybo_z10_top (
    // Clock
    input  wire sys_clk,        // 125 MHz GCLK (H16)

    // Buttons
    input  wire btn_reset,      // BTN0 (G15) - Reset
    input  wire btn_start,      // BTN1 (P15) - Start inference

    // UART
    input  wire uart_rx,        // UART RX (Y6)
    output wire uart_tx,        // UART TX (T10)

    // LEDs
    output wire [3:0] led_result, // LD1-LD4 (result)
    output wire [3:0] led_conf,   // LD5-LD8 (confidence)
    output wire       led_status  // LD0 (status heartbeat)
);

    cnn_fpga_top #(
        .SYS_CLK_FREQ(125000000),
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
