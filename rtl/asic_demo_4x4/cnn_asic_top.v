//============================================================================
// Minimal ASIC-Synthesizable CNN Accelerator for Plant Health Detection
// Tiny design for RTL-to-GDS2 demonstration on Sky130
//
// Architecture: Conv1(3->4,3x3) -> ReLU -> MaxPool2x2 -> 
//               FC1(16->8) -> ReLU -> FC2(8->2) -> Argmax
// Input: 4x4x3 (48 values), Output: 2 classes
//
// All weights stored in flip-flops (synthesizable). Sequential MAC.
//============================================================================
`timescale 1ns / 1ps

module cnn_asic_top (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    output reg         done,
    output reg  [7:0]  class_out,
    output reg  [15:0] score_0,
    output reg  [15:0] score_1,
    // Pixel input interface
    input  wire [3:0]  pixel_addr_in,
    input  wire signed [15:0] pixel_data_in,
    input  wire        pixel_we
);

    // ================================================================
    // Parameters
    // ================================================================
    localparam IMG_SIZE   = 4;
    localparam NUM_CH     = 3;
    localparam TOTAL_PIX  = IMG_SIZE * IMG_SIZE * NUM_CH; // 48
    localparam CONV1_OC   = 4;
    localparam CONV1_IC   = 3;
    localparam CONV1_K    = 3;
    localparam CONV1_OH   = IMG_SIZE;  // pad=1, stride=1
    localparam CONV1_OW   = IMG_SIZE;
    localparam POOL1_SIZE = IMG_SIZE / 2; // 2
    localparam FC1_IN     = CONV1_OC * POOL1_SIZE * POOL1_SIZE; // 4*2*2=16
    localparam FC1_OUT    = 8;
    localparam FC2_IN     = FC1_OUT;
    localparam FC2_OUT    = 2;

    // ================================================================
    // FSM States
    // ================================================================
    localparam [3:0] S_IDLE   = 4'd0;
    localparam [3:0] S_CONV1  = 4'd1;
    localparam [3:0] S_POOL1  = 4'd2;
    localparam [3:0] S_FC1    = 4'd3;
    localparam [3:0] S_RELU3  = 4'd4;
    localparam [3:0] S_FC2    = 4'd5;
    localparam [3:0] S_ARGMAX = 4'd6;
    localparam [3:0] S_DONE   = 4'd7;

    reg [3:0] state;

    // Counters
    reg [3:0] oc_cnt, ic_cnt, oh_cnt, ow_cnt, kh_cnt, kw_cnt;
    reg [3:0] fc_n_cnt, fc_i_cnt;
    reg [3:0] pool_oh_cnt, pool_ow_cnt, pool_ch_cnt;

    // MAC accumulator
    reg signed [31:0] mac_acc;
    reg signed [31:0] shifted;

    // ================================================================
    // Input pixel buffer (48 x 16-bit)
    // ================================================================
    reg signed [15:0] input_buf [0:TOTAL_PIX-1];
    
    always @(posedge clk) begin
        if (pixel_we)
            input_buf[pixel_addr_in] <= pixel_data_in;
    end

    // ================================================================
    // Conv1 weights: 4 output ch x 3 input ch x 3x3 = 108 weights (8-bit)
    // Conv1 biases: 4 x 16-bit
    // ================================================================
    reg [7:0] conv1_weights [0:107]; // 4*3*3*3 = 108
    reg signed [15:0] conv1_biases [0:3];

    // Initialize with small random-ish values for synthesis
    integer i;
    initial begin
        for (i = 0; i < 108; i = i + 1) conv1_weights[i] = 8'h01;
        conv1_biases[0] = 16'sd0;
        conv1_biases[1] = 16'sd0;
        conv1_biases[2] = 16'sd0;
        conv1_biases[3] = 16'sd0;
    end

    // ================================================================
    // Conv1 output buffer: 4 x 4 x 4 = 64 values
    // ================================================================
    reg signed [15:0] conv1_out [0:63];
    reg signed [15:0] pool1_out [0:15]; // 4*2*2=16

    // ================================================================
    // FC1 weights: 8 neurons x 16 inputs = 128 weights (8-bit)
    // FC1 biases: 8 x 16-bit
    // ================================================================
    reg [7:0] fc1_weights [0:127];
    reg signed [15:0] fc1_biases [0:7];

    initial begin
        for (i = 0; i < 128; i = i + 1) fc1_weights[i] = 8'h01;
        for (i = 0; i < 8; i = i + 1) fc1_biases[i] = 16'sd0;
    end

    // FC1 output
    reg signed [15:0] fc1_out [0:7];

    // ================================================================
    // FC2 weights: 2 neurons x 8 inputs = 16 weights (8-bit)
    // ================================================================
    reg [7:0] fc2_weights [0:15];
    reg signed [15:0] fc2_biases [0:1];

    initial begin
        for (i = 0; i < 16; i = i + 1) fc2_weights[i] = 8'h01;
        fc2_biases[0] = 16'sd0;
        fc2_biases[1] = 16'sd0;
    end

    // FC2 output
    reg signed [31:0] fc2_out [0:1];

    // ================================================================
    // Helper functions
    // ================================================================
    function signed [31:0] sext8;
        input [7:0] w;
        reg signed [7:0] ws;
        begin
            ws = w;
            sext8 = {{24{ws[7]}}, ws};
        end
    endfunction

    function signed [31:0] sext16;
        input signed [15:0] a;
        begin
            sext16 = {{16{a[15]}}, a};
        end
    endfunction

    function signed [15:0] clamp16;
        input signed [31:0] val;
        begin
            if (val > 32'sd32767)
                clamp16 = 16'sd32767;
            else if (val < -32'sd32768)
                clamp16 = -16'sd32768;
            else
                clamp16 = val[15:0];
        end
    endfunction

    function signed [15:0] relu16;
        input signed [15:0] val;
        begin
            relu16 = val[15] ? 16'sd0 : val;
        end
    endfunction

    // ================================================================
    // Combinational index calculations
    // ================================================================
    reg signed [15:0] padded_pixel;
    reg [6:0] conv1_w_idx, conv1_out_idx;
    reg [6:0] fc1_w_idx, fc2_w_idx;
    integer pix_ih, pix_iw;

    always @(*) begin
        pix_ih = oh_cnt + kh_cnt - 1;
        pix_iw = ow_cnt + kw_cnt - 1;
        
        if (pix_ih >= 0 && pix_ih < IMG_SIZE && pix_iw >= 0 && pix_iw < IMG_SIZE)
            padded_pixel = input_buf[ic_cnt * IMG_SIZE * IMG_SIZE + pix_ih * IMG_SIZE + pix_iw];
        else
            padded_pixel = 16'sd0;

        conv1_w_idx = oc_cnt * 27 + ic_cnt * 9 + kh_cnt * 3 + kw_cnt;
        conv1_out_idx = oc_cnt * 16 + oh_cnt * 4 + ow_cnt;
        fc1_w_idx = fc_n_cnt * 16 + fc_i_cnt;
        fc2_w_idx = fc_n_cnt * 8 + fc_i_cnt;
    end

    // ================================================================
    // Main Sequential FSM
    // ================================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            done <= 1'b0;
            class_out <= 8'd0;
            score_0 <= 16'd0;
            score_1 <= 16'd0;
            mac_acc <= 32'sd0;
        end else begin
            case (state)
                S_IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        state <= S_CONV1;
                        oc_cnt <= 0; oh_cnt <= 0; ow_cnt <= 0;
                        ic_cnt <= 0; kh_cnt <= 0; kw_cnt <= 0;
                        mac_acc <= 32'sd0;
                    end
                end

                // CONV1: one MAC per cycle
                S_CONV1: begin
                    if (kh_cnt > 0 || kw_cnt > 0 || ic_cnt > 0)
                        mac_acc <= mac_acc + sext16(padded_pixel) * sext8(conv1_weights[conv1_w_idx]);
                    else
                        mac_acc <= sext16(padded_pixel) * sext8(conv1_weights[conv1_w_idx]);

                    if (kw_cnt < 2)
                        kw_cnt <= kw_cnt + 1;
                    else if (kh_cnt < 2) begin
                        kh_cnt <= kh_cnt + 1; kw_cnt <= 0;
                    end else if (ic_cnt < 2) begin
                        ic_cnt <= ic_cnt + 1; kh_cnt <= 0; kw_cnt <= 0;
                    end else begin
                        // Position done - write output
                        shifted = (mac_acc + sext16(padded_pixel) * sext8(conv1_weights[conv1_w_idx])) >>> 7;
                        shifted = shifted + sext16(conv1_biases[oc_cnt]);
                        conv1_out[conv1_out_idx] <= clamp16(shifted);
                        mac_acc <= 32'sd0;
                        ic_cnt <= 0; kh_cnt <= 0; kw_cnt <= 0;
                        
                        if (ow_cnt < 3)
                            ow_cnt <= ow_cnt + 1;
                        else if (oh_cnt < 3) begin
                            oh_cnt <= oh_cnt + 1; ow_cnt <= 0;
                        end else if (oc_cnt < 3) begin
                            oc_cnt <= oc_cnt + 1; oh_cnt <= 0; ow_cnt <= 0;
                        end else begin
                            state <= S_POOL1;
                            pool_ch_cnt <= 0; pool_oh_cnt <= 0; pool_ow_cnt <= 0;
                        end
                    end
                end

                // RELU1 + MAXPOOL1
                S_POOL1: begin
                    begin : pool1_block
                        reg signed [15:0] pv00, pv01, pv10, pv11;
                        reg signed [15:0] pm1, pm2, pm;
                        pv00 = relu16(conv1_out[pool_ch_cnt*16 + pool_oh_cnt*2*4 + pool_ow_cnt*2]);
                        pv01 = relu16(conv1_out[pool_ch_cnt*16 + pool_oh_cnt*2*4 + pool_ow_cnt*2+1]);
                        pv10 = relu16(conv1_out[pool_ch_cnt*16 + (pool_oh_cnt*2+1)*4 + pool_ow_cnt*2]);
                        pv11 = relu16(conv1_out[pool_ch_cnt*16 + (pool_oh_cnt*2+1)*4 + pool_ow_cnt*2+1]);
                        pm1 = (pv00 > pv01) ? pv00 : pv01;
                        pm2 = (pv10 > pv11) ? pv10 : pv11;
                        pm = (pm1 > pm2) ? pm1 : pm2;
                        pool1_out[pool_ch_cnt*4 + pool_oh_cnt*2 + pool_ow_cnt] <= pm;
                    end

                    if (pool_ow_cnt < 1)
                        pool_ow_cnt <= pool_ow_cnt + 1;
                    else if (pool_oh_cnt < 1) begin
                        pool_oh_cnt <= pool_oh_cnt + 1; pool_ow_cnt <= 0;
                    end else if (pool_ch_cnt < 3) begin
                        pool_ch_cnt <= pool_ch_cnt + 1; pool_oh_cnt <= 0; pool_ow_cnt <= 0;
                    end else begin
                        state <= S_FC1;
                        fc_n_cnt <= 0; fc_i_cnt <= 0; mac_acc <= 32'sd0;
                    end
                end

                // FC1: Sequential dot product
                S_FC1: begin
                    if (fc_i_cnt > 0)
                        mac_acc <= mac_acc + sext16(pool1_out[fc_i_cnt]) * sext8(fc1_weights[fc1_w_idx]);
                    else
                        mac_acc <= sext16(pool1_out[fc_i_cnt]) * sext8(fc1_weights[fc1_w_idx]);

                    if (fc_i_cnt < 15)
                        fc_i_cnt <= fc_i_cnt + 1;
                    else begin
                        shifted = (mac_acc + sext16(pool1_out[fc_i_cnt]) * sext8(fc1_weights[fc1_w_idx])) >>> 7;
                        shifted = shifted + sext16(fc1_biases[fc_n_cnt]);
                        fc1_out[fc_n_cnt] <= clamp16(shifted);
                        mac_acc <= 32'sd0;
                        if (fc_n_cnt < 7) begin
                            fc_n_cnt <= fc_n_cnt + 1; fc_i_cnt <= 0;
                        end else begin
                            state <= S_RELU3;
                            fc_n_cnt <= 0;
                        end
                    end
                end

                // RELU3
                S_RELU3: begin
                    fc1_out[fc_n_cnt] <= relu16(fc1_out[fc_n_cnt]);
                    if (fc_n_cnt < 7)
                        fc_n_cnt <= fc_n_cnt + 1;
                    else begin
                        state <= S_FC2;
                        fc_n_cnt <= 0; fc_i_cnt <= 0; mac_acc <= 32'sd0;
                    end
                end

                // FC2: Sequential dot product (8 -> 2)
                S_FC2: begin
                    if (fc_i_cnt > 0)
                        mac_acc <= mac_acc + sext16(fc1_out[fc_i_cnt]) * sext8(fc2_weights[fc2_w_idx]);
                    else
                        mac_acc <= sext16(fc1_out[fc_i_cnt]) * sext8(fc2_weights[fc2_w_idx]);

                    if (fc_i_cnt < 7)
                        fc_i_cnt <= fc_i_cnt + 1;
                    else begin
                        fc2_out[fc_n_cnt] <= (mac_acc + sext16(fc1_out[fc_i_cnt]) * sext8(fc2_weights[fc2_w_idx])) >>> 7;
                        fc2_out[fc_n_cnt] <= fc2_out[fc_n_cnt] + sext16(fc2_biases[fc_n_cnt]);
                        mac_acc <= 32'sd0;
                        if (fc_n_cnt < 1) begin
                            fc_n_cnt <= fc_n_cnt + 1; fc_i_cnt <= 0;
                        end else begin
                            state <= S_ARGMAX;
                        end
                    end
                end

                // ARGMAX
                S_ARGMAX: begin
                    if (fc2_out[0] >= fc2_out[1]) begin
                        class_out <= 8'd0;
                        score_0 <= fc2_out[0][15:0];
                        score_1 <= fc2_out[1][15:0];
                    end else begin
                        class_out <= 8'd1;
                        score_0 <= fc2_out[0][15:0];
                        score_1 <= fc2_out[1][15:0];
                    end
                    state <= S_DONE;
                end

                S_DONE: begin
                    done <= 1'b1;
                    state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
