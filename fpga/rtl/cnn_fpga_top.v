//============================================================================
// CNN FPGA Top Module - Board-Agnostic Wrapper
//
// Wraps the behavioral CNN model with:
//   - Clock divider for system clock -> CNN clock
//   - Pixel input via UART serial (115200 baud)
//   - LED outputs for classification result
//   - 7-segment display for confidence level
//   - Button controls (start inference, reset)
//
// LED Encoding:
//   Healthy   = LED[1:0] = 2'b10  (2 LEDs lit: LED1 on, LED0 off)
//   Unhealthy = LED[1:0] = 2'b01  (1 LED lit:  LED0 on, LED1 off)
//   Idle      = LED[1:0] = 2'b00
//   Error     = LED[1:0] = 2'b11  (both on = error/timeout)
//
// Confidence on 4 LEDs (bar graph):
//   LED[5:2] shows confidence magnitude (0-4 LEDs lit)
//============================================================================
`timescale 1ns / 1ps

module cnn_fpga_top #(
    parameter SYS_CLK_FREQ = 125000000,  // 125 MHz default
    parameter CNN_CLK_DIV  = 4,          // Divide sys clock by this for CNN
    parameter BAUD_RATE    = 115200,
    parameter IMG_W        = 64,
    parameter IMG_H        = 64,
    parameter DATA_W       = 16,
    parameter ACC_W        = 32
)(
    // System
    input  wire sys_clk,          // System clock (125 MHz typical)
    input  wire sys_rst_n,        // Active-low reset (button)

    // UART for pixel data input
    input  wire uart_rx,          // UART receive (pixel data from PC)

    // User controls
    input  wire btn_start,        // Start inference button
    input  wire btn_reset,        // Manual reset button

    // LED outputs
    output wire [3:0] led_result,  // Classification result LEDs
    output wire [3:0] led_conf,    // Confidence bar-graph LEDs
    output wire       led_status,  // Status LED (heartbeat/idle)

    // UART status output (optional debug)
    output wire uart_tx,           // UART transmit (result back to PC)

    // Direct pixel port (for hardware testing, optional)
    input  wire signed [DATA_W-1:0] hw_pixel_data,
    input  wire                      hw_pixel_valid
);

    // ================================================================
    // Clock Generation - Simple clock divider
    // ================================================================
    reg cnn_clk_reg = 0;
    reg [$clog2(CNN_CLK_DIV)-1:0] clk_div_cnt = 0;

    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            clk_div_cnt <= 0;
            cnn_clk_reg <= 0;
        end else begin
            if (clk_div_cnt >= (CNN_CLK_DIV/2 - 1)) begin
                clk_div_cnt <= 0;
                cnn_clk_reg <= ~cnn_clk_reg;
            end else begin
                clk_div_cnt <= clk_div_cnt + 1;
            end
        end
    end

    wire cnn_clk = cnn_clk_reg;

    // ================================================================
    // Reset Synchronizer
    // ================================================================
    reg rst_sync1 = 0, rst_sync2 = 0;
    always @(posedge cnn_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            rst_sync1 <= 0;
            rst_sync2 <= 0;
        end else begin
            rst_sync1 <= 1;
            rst_sync2 <= rst_sync1;
        end
    end
    wire cnn_rst_n = rst_sync2 & sys_rst_n;

    // ================================================================
    // Button Debouncer
    // ================================================================
    reg [19:0] btn_start_cnt = 0;
    reg       btn_start_sync1 = 0, btn_start_sync2 = 0, btn_start_sync3 = 0;
    reg       btn_start_edge = 0;

    always @(posedge cnn_clk or negedge cnn_rst_n) begin
        if (!cnn_rst_n) begin
            btn_start_sync1 <= 0;
            btn_start_sync2 <= 0;
            btn_start_sync3 <= 0;
            btn_start_edge <= 0;
            btn_start_cnt  <= 0;
        end else begin
            btn_start_sync1 <= btn_start;
            btn_start_sync2 <= btn_start_sync1;
            btn_start_sync3 <= btn_start_sync2;
            btn_start_edge  <= btn_start_sync2 & ~btn_start_sync3;
        end
    end

    // ================================================================
    // UART Receiver - 8N1 @ BAUD_RATE
    // ================================================================
    localparam UART_CLK_DIV = SYS_CLK_FREQ / BAUD_RATE;

    reg [31:0] uart_cnt = 0;
    reg [3:0]  uart_bit_idx = 0;
    reg [7:0]  uart_shift = 0;
    reg        uart_receiving = 0;
    reg        uart_data_valid = 0;
    reg [7:0]  uart_data_out = 0;

    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            uart_receiving  <= 0;
            uart_data_valid <= 0;
            uart_cnt        <= 0;
            uart_bit_idx    <= 0;
            uart_shift      <= 0;
            uart_data_out   <= 0;
        end else begin
            uart_data_valid <= 0;
            if (!uart_receiving) begin
                // Wait for start bit (low)
                if (uart_rx == 0) begin
                    uart_receiving <= 1;
                    uart_cnt       <= UART_CLK_DIV / 2; // Sample at mid-bit
                    uart_bit_idx   <= 0;
                end
            end else begin
                if (uart_cnt > 0) begin
                    uart_cnt <= uart_cnt - 1;
                end else begin
                    if (uart_bit_idx < 8) begin
                        uart_shift[uart_bit_idx] <= uart_rx;
                        uart_bit_idx <= uart_bit_idx + 1;
                        uart_cnt <= UART_CLK_DIV - 1;
                    end else begin
                        // Stop bit
                        uart_receiving  <= 0;
                        uart_data_out   <= uart_shift;
                        uart_data_valid <= 1;
                    end
                end
            end
        end
    end

    // ================================================================
    // Pixel Data Accumulator (2 UART bytes -> 1 16-bit pixel)
    // ================================================================
    localparam TOTAL_PIXELS = IMG_W * IMG_H * 3; // 12288

    reg signed [DATA_W-1:0] pixel_buffer [0:TOTAL_PIXELS-1];
    reg [31:0] pixel_count = 0;
    reg        pixel_lo_ready = 0;
    reg [7:0]  pixel_lo_byte = 0;

    // Store high byte first, then low byte
    always @(posedge cnn_clk or negedge cnn_rst_n) begin
        if (!cnn_rst_n) begin
            pixel_count    <= 0;
            pixel_lo_ready <= 0;
            pixel_lo_byte  <= 0;
        end else if (uart_data_valid) begin
            if (!pixel_lo_ready) begin
                // High byte received
                pixel_lo_byte  <= uart_data_out;
                pixel_lo_ready <= 1;
            end else begin
                // Low byte received - combine and store
                if (pixel_count < TOTAL_PIXELS) begin
                    pixel_buffer[pixel_count] <= {pixel_lo_byte, uart_data_out};
                    pixel_count <= pixel_count + 1;
                end
                pixel_lo_ready <= 0;
            end
        end
    end

    // ================================================================
    // UART Transmitter - Send result back to PC
    // ================================================================
    reg [31:0] tx_cnt = 0;
    reg [3:0]  tx_bit_idx = 0;
    reg        tx_busy = 0;
    reg [7:0]  tx_shift = 0;
    reg        tx_start = 0;
    reg [7:0]  tx_byte = 0;
    reg        uart_tx_reg = 1;

    assign uart_tx = uart_tx_reg;

    // TX FIFO - stores result bytes to send
    reg [7:0]  tx_fifo [0:15];
    reg [3:0]  tx_fifo_wr = 0, tx_fifo_rd = 0;
    reg [4:0]  tx_fifo_count = 0;

    // ================================================================
    // Inference Control FSM
    // ================================================================
    localparam S_IDLE     = 3'd0;
    localparam S_LOADING  = 3'd1;
    localparam S_RUNNING  = 3'd2;
    localparam S_DONE     = 3'd3;
    localparam S_SENDING  = 3'd4;

    reg [2:0] infra_state = S_IDLE;
    reg        cnn_start = 0;
    reg        cnn_pixel_valid = 0;
    reg signed [DATA_W-1:0] cnn_pixel_data = 0;
    reg [31:0] feed_count = 0;
    reg [31:0] wait_cycles = 0;
    reg        use_uart_input = 1; // 1=UART, 0=hardware port

    // Result storage
    reg signed [ACC_W-1:0] result_score_0 = 0;
    reg signed [ACC_W-1:0] result_score_1 = 0;
    reg [7:0]  result_class = 0;
    reg [15:0] result_conf = 0;
    reg        result_ready = 0;

    // CNN Core interface wires (declared before FSM usage for IEEE-1364/iverilog compliance)
    wire cnn_inference_done;
    wire cnn_result_valid;
    wire cnn_dut_ready;
    wire signed [ACC_W-1:0] cnn_class_score_0;
    wire signed [ACC_W-1:0] cnn_class_score_1;
    wire [7:0]  cnn_predicted_class;
    wire [15:0] cnn_confidence;

    always @(posedge cnn_clk or negedge cnn_rst_n) begin
        if (!cnn_rst_n) begin
            infra_state     <= S_IDLE;
            cnn_start       <= 0;
            cnn_pixel_valid <= 0;
            cnn_pixel_data  <= 0;
            feed_count      <= 0;
            wait_cycles     <= 0;
            result_ready    <= 0;
            use_uart_input  <= 1;
        end else begin
            cnn_start       <= 0;
            cnn_pixel_valid <= 0;

            case (infra_state)
                S_IDLE: begin
                    result_ready <= 0;
                    // Auto-start when all pixels received via UART
                    if (use_uart_input && pixel_count >= TOTAL_PIXELS) begin
                        infra_state <= S_RUNNING;
                        cnn_start   <= 1;
                        feed_count  <= 0;
                    end
                    // Or start on button press with hardware pixels
                    else if (!use_uart_input && btn_start_edge) begin
                        infra_state <= S_LOADING;
                        feed_count  <= 0;
                        cnn_start   <= 1;
                    end
                end

                S_LOADING: begin
                    // Feed pixels from hardware port one per clock
                    if (hw_pixel_valid && feed_count < TOTAL_PIXELS) begin
                        cnn_pixel_data  <= hw_pixel_data;
                        cnn_pixel_valid <= 1;
                        feed_count      <= feed_count + 1;
                    end
                    if (feed_count >= TOTAL_PIXELS) begin
                        infra_state <= S_RUNNING;
                    end
                end

                S_RUNNING: begin
                    // Feed pixels from UART buffer
                    if (use_uart_input && feed_count < TOTAL_PIXELS) begin
                        cnn_pixel_data  <= pixel_buffer[feed_count];
                        cnn_pixel_valid <= 1;
                        feed_count      <= feed_count + 1;
                    end
                    // Wait for CNN to finish
                    if (cnn_inference_done) begin
                        infra_state    <= S_DONE;
                        result_score_0 <= cnn_class_score_0;
                        result_score_1 <= cnn_class_score_1;
                        result_class   <= cnn_predicted_class;
                        result_conf    <= cnn_confidence;
                        result_ready   <= 1;
                    end
                    // Timeout safety
                    else if (wait_cycles > 5000000) begin
                        infra_state  <= S_DONE;
                        result_class <= 8'hFF; // Error code
                        result_ready <= 1;
                    end else begin
                        wait_cycles <= wait_cycles + 1;
                    end
                end

                S_DONE: begin
                    // Hold result for display, return to idle
                    infra_state <= S_IDLE;
                    pixel_count <= 0;
                    wait_cycles <= 0;
                end

                default: infra_state <= S_IDLE;
            endcase
        end
    end

    // ================================================================
    // CNN Instance
    // ================================================================
    cnn_top_vl #(
        .DATA_W(DATA_W),
        .WEIGHT_W(8),
        .ACC_W(ACC_W),
        .NUM_CLASSES(2),
        .IMG_W(IMG_W),
        .IMG_H(IMG_H)
    ) cnn_inst (
        .clk(cnn_clk),
        .rst_n(cnn_rst_n),
        .start_inference(cnn_start),
        .inference_done(cnn_inference_done),
        .result_valid(cnn_result_valid),
        .dut_ready(cnn_dut_ready),
        .pixel_data(cnn_pixel_data),
        .pixel_valid(cnn_pixel_valid),
        .class_score_0(cnn_class_score_0),
        .class_score_1(cnn_class_score_1),
        .predicted_class(cnn_predicted_class),
        .confidence(cnn_confidence)
    );

    // ================================================================
    // LED Output Logic
    // ================================================================
    // Result LEDs:
    //   Healthy   = 2 LEDs lit: led_result[1]=1, led_result[0]=0  => 4'b0010
    //   Unhealthy = 1 LED lit:  led_result[1]=0, led_result[0]=1  => 4'b0001
    //   Idle      = all off:    4'b0000
    //   Error     = all on:     4'b1111

    reg [3:0] led_result_reg = 0;
    reg [3:0] led_conf_reg = 0;
    reg       led_status_reg = 0;

    // Confidence bar graph: map 16-bit confidence to 4 LEDs
    // confidence ranges: 0x0000-0x7000, divide into 4 levels
    always @(*) begin
        if (result_ready) begin
            case (result_class)
                8'd0: led_result_reg = 4'b0010; // Healthy: 2 LEDs
                8'd1: led_result_reg = 4'b0001; // Unhealthy: 1 LED
                8'hFF: led_result_reg = 4'b1111; // Error: all on
                default: led_result_reg = 4'b1111;
            endcase

            // Confidence bar graph (4 LEDs)
            if (result_conf >= 16'h5800)      led_conf_reg = 4'b1111; // Very high
            else if (result_conf >= 16'h4000) led_conf_reg = 4'b0111; // High
            else if (result_conf >= 16'h2800) led_conf_reg = 4'b0011; // Medium
            else if (result_conf >= 16'h1000) led_conf_reg = 4'b0001; // Low
            else                              led_conf_reg = 4'b0000; // Very low
        end else begin
            led_result_reg = 4'b0000; // Idle
            led_conf_reg   = 4'b0000;
        end
    end

    // Heartbeat / status LED (blinks at ~2 Hz when idle, solid when running)
    reg [26:0] heartbeat_cnt = 0;
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            heartbeat_cnt <= 0;
            led_status_reg <= 0;
        end else begin
            heartbeat_cnt <= heartbeat_cnt + 1;
            if (infra_state == S_RUNNING)
                led_status_reg <= 1; // Solid on during inference
            else
                led_status_reg <= heartbeat_cnt[24]; // Blink at ~3.7 Hz
        end
    end

    assign led_result = led_result_reg;
    assign led_conf   = led_conf_reg;
    assign led_status = led_status_reg;

endmodule
