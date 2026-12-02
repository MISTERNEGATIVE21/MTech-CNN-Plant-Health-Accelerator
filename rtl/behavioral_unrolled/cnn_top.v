//============================================================================
// Behavioral CNN Model - Real Inference with Trained Weights
// Architecture: Conv1(3->8) -> ReLU -> Pool -> Conv2(8->16) -> ReLU -> Pool
//               -> Flatten -> FC1(4096->64) -> ReLU -> FC2(64->2) -> Argmax
//
// Fixed-point: Activations Q7.8 (16-bit), Weights Q0.7 (8-bit)
// Weight files loaded via $readmemh from verilog/mem/ directory
//============================================================================
`timescale 1ns / 1ps

module cnn_top #(
    parameter DATA_W = 16,
    parameter WEIGHT_W = 8,
    parameter ACC_W  = 32,
    parameter NUM_CLASSES = 2,
    parameter IMG_W = 64,
    parameter IMG_H = 64
)(
    input  wire clk, rst_n, start_inference,
    output reg  inference_done, result_valid,
    output reg  dut_ready,
    input  wire signed [DATA_W-1:0] pixel_data,
    input  wire pixel_valid,
    output reg  signed [ACC_W-1:0]  class_scores [0:NUM_CLASSES-1],
    output reg  [7:0] predicted_class,
    output reg  [15:0] confidence
);

    // ================================================================
    // Parameters
    // ================================================================
    localparam TOTAL_PIXELS = IMG_W * IMG_H * 3;  // 12288
    localparam WEIGHT_FRAC  = 7;   // Q0.7 weight fractional bits
    localparam ACT_FRAC     = 8;   // Q7.8 activation fractional bits

    // Conv1: 3->8, 3x3
    localparam CONV1_IC = 3;
    localparam CONV1_OC = 8;
    localparam CONV1_K  = 3;
    localparam CONV1_IH = 64;
    localparam CONV1_IW = 64;
    localparam CONV1_OH = 64;  // padding=1, stride=1
    localparam CONV1_OW = 64;
    localparam CONV1_WEIGHT_COUNT = 216;   // 8*3*3*3
    localparam CONV1_BIAS_COUNT   = 8;

    // Pool1: 2x2 -> 32x32
    localparam POOL1_OH = 32;
    localparam POOL1_OW = 32;

    // Conv2: 8->16, 3x3
    localparam CONV2_IC = 8;
    localparam CONV2_OC = 16;
    localparam CONV2_K  = 3;
    localparam CONV2_IH = 32;
    localparam CONV2_IW = 32;
    localparam CONV2_OH = 32;
    localparam CONV2_OW = 32;
    localparam CONV2_WEIGHT_COUNT = 1152;  // 16*8*3*3
    localparam CONV2_BIAS_COUNT   = 16;

    // Pool2: 2x2 -> 16x16
    localparam POOL2_OH = 16;
    localparam POOL2_OW = 16;

    // FC1: 4096->64
    localparam FC1_IN  = 4096;  // 16*16*16
    localparam FC1_OUT = 64;
    localparam FC1_WEIGHT_COUNT = 262144;  // 4096*64
    localparam FC1_BIAS_COUNT   = 64;

    // FC2: 64->2
    localparam FC2_IN  = 64;
    localparam FC2_OUT = 2;
    localparam FC2_WEIGHT_COUNT = 128;     // 64*2
    localparam FC2_BIAS_COUNT   = 2;

    // ================================================================
    // FSM States
    // ================================================================
    localparam S_IDLE       = 4'd0;
    localparam S_LOAD_PIX   = 4'd1;
    localparam S_CONV1      = 4'd2;
    localparam S_RELU1_POOL = 4'd3;
    localparam S_CONV2      = 4'd4;
    localparam S_RELU2_POOL = 4'd5;
    localparam S_FC1        = 4'd6;
    localparam S_RELU3      = 4'd7;
    localparam S_FC2        = 4'd8;
    localparam S_OUTPUT     = 4'd9;

    reg [3:0] state;
    reg [31:0] pixel_count;

    // ================================================================
    // Weight & Bias Storage (loaded from .mem files)
    // ================================================================
    // Weights are 8-bit signed (stored as unsigned in hex, sign-extend)
    reg [WEIGHT_W-1:0] conv1_weights [0:CONV1_WEIGHT_COUNT-1];
    reg [DATA_W-1:0]   conv1_biases  [0:CONV1_BIAS_COUNT-1];
    reg [WEIGHT_W-1:0] conv2_weights [0:CONV2_WEIGHT_COUNT-1];
    reg [DATA_W-1:0]   conv2_biases  [0:CONV2_BIAS_COUNT-1];
    reg [WEIGHT_W-1:0] fc1_weights   [0:FC1_WEIGHT_COUNT-1];
    reg [DATA_W-1:0]   fc1_biases    [0:FC1_BIAS_COUNT-1];
    reg [WEIGHT_W-1:0] fc2_weights   [0:FC2_WEIGHT_COUNT-1];
    reg [DATA_W-1:0]   fc2_biases    [0:FC2_BIAS_COUNT-1];

    // ================================================================
    // Activation Buffers
    // ================================================================
    // Input image buffer: CHW format
    reg signed [DATA_W-1:0] input_buf [0:TOTAL_PIXELS-1];

    // Conv1 output: 8 x 64 x 64
    reg signed [DATA_W-1:0] conv1_out [0:CONV1_OC*CONV1_OH*CONV1_OW-1];

    // Pool1 output (also ReLU'd): 8 x 32 x 32
    reg signed [DATA_W-1:0] pool1_out [0:CONV1_OC*POOL1_OH*POOL1_OW-1];

    // Conv2 output: 16 x 32 x 32
    reg signed [DATA_W-1:0] conv2_out [0:CONV2_OC*CONV2_OH*CONV2_OW-1];

    // Pool2 output (also ReLU'd): 16 x 16 x 16
    reg signed [DATA_W-1:0] pool2_out [0:CONV2_OC*POOL2_OH*POOL2_OW-1];

    // FC1 output: 64
    reg signed [DATA_W-1:0] fc1_out [0:FC1_OUT-1];

    // FC2 output: 2
    reg signed [ACC_W-1:0] fc2_out [0:FC2_OUT-1];

    // ================================================================
    // Load Weights at Simulation Start
    // ================================================================
    initial begin
        $readmemh("conv1_weights.mem", conv1_weights);
        $readmemh("conv1_biases.mem",  conv1_biases);
        $readmemh("conv2_weights.mem", conv2_weights);
        $readmemh("conv2_biases.mem",  conv2_biases);
        $readmemh("fc1_weights.mem",   fc1_weights);
        $readmemh("fc1_biases.mem",    fc1_biases);
        $readmemh("fc2_weights.mem",   fc2_weights);
        $readmemh("fc2_biases.mem",    fc2_biases);

        $display("[CNN] Weights loaded from .mem files");
        $display("[CNN]   Conv1: %0d weights, %0d biases", CONV1_WEIGHT_COUNT, CONV1_BIAS_COUNT);
        $display("[CNN]   Conv2: %0d weights, %0d biases", CONV2_WEIGHT_COUNT, CONV2_BIAS_COUNT);
        $display("[CNN]   FC1:   %0d weights, %0d biases", FC1_WEIGHT_COUNT, FC1_BIAS_COUNT);
        $display("[CNN]   FC2:   %0d weights, %0d biases", FC2_WEIGHT_COUNT, FC2_BIAS_COUNT);

        // Verify a few weights loaded correctly
        $display("[CNN]   Conv1 weight[0] = 0x%02h (signed=%0d)", conv1_weights[0], $signed(conv1_weights[0]));
        $display("[CNN]   Conv1 weight[1] = 0x%02h (signed=%0d)", conv1_weights[1], $signed(conv1_weights[1]));
        $display("[CNN]   FC2 weight[0]   = 0x%02h (signed=%0d)", fc2_weights[0], $signed(fc2_weights[0]));
        $display("[CNN]   FC2 bias[0]     = 0x%04h (signed=%0d)", fc2_biases[0], $signed(fc2_biases[0]));
        $display("[CNN]   FC2 bias[1]     = 0x%04h (signed=%0d)", fc2_biases[1], $signed(fc2_biases[1]));
    end

    // ================================================================
    // Helper function: sign-extend 8-bit weight to 32-bit
    // ================================================================
    function signed [ACC_W-1:0] sext_w;
        input [WEIGHT_W-1:0] w;
        reg signed [WEIGHT_W-1:0] ws;
        begin
            ws = w;
            sext_w = {{(ACC_W-WEIGHT_W){ws[WEIGHT_W-1]}}, ws};
        end
    endfunction

    // Helper: sign-extend 16-bit activation to 32-bit
    function signed [ACC_W-1:0] sext_a;
        input signed [DATA_W-1:0] a;
        begin
            sext_a = {{(ACC_W-DATA_W){a[DATA_W-1]}}, a};
        end
    endfunction

    // Helper: clamp 32-bit to 16-bit signed range
    function signed [DATA_W-1:0] clamp16;
        input signed [ACC_W-1:0] val;
        begin
            if (val > 32767)
                clamp16 = 16'sd32767;
            else if (val < -32768)
                clamp16 = -16'sd32768;
            else
                clamp16 = val[DATA_W-1:0];
        end
    endfunction

    // ================================================================
    // Main FSM
    // ================================================================
    // Computation variables (used in always block)
    integer oc, ic, oh, ow, kh, kw, ih_idx, iw_idx;
    integer w_idx, out_idx, in_idx;
    integer o_n, i_n;
    reg signed [ACC_W-1:0] mac_acc;
    reg signed [ACC_W-1:0] shifted;
    reg signed [DATA_W-1:0] padded_val;
    reg signed [DATA_W-1:0] max_val, v00, v01, v10, v11;
    integer h2, w2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            inference_done <= 0;
            result_valid <= 0;
            dut_ready <= 1;
            pixel_count <= 0;
            predicted_class <= 0;
            confidence <= 0;
            class_scores[0] <= 0;
            class_scores[1] <= 0;
        end else begin
            case (state)
                // --------------------------------------------------------
                S_IDLE: begin
                    inference_done <= 0;
                    result_valid <= 0;
                    if (start_inference) begin
                        state <= S_LOAD_PIX;
                        dut_ready <= 0;
                        pixel_count <= 0;
                        $display("[CNN] Inference started - loading pixels...");
                    end
                end

                // --------------------------------------------------------
                S_LOAD_PIX: begin
                    if (pixel_valid) begin
                        input_buf[pixel_count] <= pixel_data;
                        pixel_count <= pixel_count + 1;
                    end
                    if (pixel_count >= TOTAL_PIXELS) begin
                        $display("[CNN] All %0d pixels loaded. Starting Conv1...", TOTAL_PIXELS);
                        state <= S_CONV1;
                    end
                end

                // --------------------------------------------------------
                // CONV1: 3->8, 3x3, pad=1, stride=1
                // Input: input_buf[c*64*64 + h*64 + w]  (3x64x64)
                // Output: conv1_out[oc*64*64 + oh*64 + ow]  (8x64x64)
                // --------------------------------------------------------
                S_CONV1: begin
                    $display("[CNN] Computing Conv1 (3->8, 3x3)...");
                    for (oc = 0; oc < CONV1_OC; oc = oc + 1) begin
                        for (oh = 0; oh < CONV1_OH; oh = oh + 1) begin
                            for (ow = 0; ow < CONV1_OW; ow = ow + 1) begin
                                mac_acc = 0;
                                for (ic = 0; ic < CONV1_IC; ic = ic + 1) begin
                                    for (kh = 0; kh < CONV1_K; kh = kh + 1) begin
                                        for (kw = 0; kw < CONV1_K; kw = kw + 1) begin
                                            ih_idx = oh + kh - 1;  // padding=1
                                            iw_idx = ow + kw - 1;
                                            if (ih_idx >= 0 && ih_idx < CONV1_IH &&
                                                iw_idx >= 0 && iw_idx < CONV1_IW) begin
                                                padded_val = input_buf[ic*CONV1_IH*CONV1_IW + ih_idx*CONV1_IW + iw_idx];
                                            end else begin
                                                padded_val = 0;  // zero-padding
                                            end
                                            w_idx = oc*(CONV1_IC*CONV1_K*CONV1_K) + ic*(CONV1_K*CONV1_K) + kh*CONV1_K + kw;
                                            mac_acc = mac_acc + sext_a(padded_val) * sext_w(conv1_weights[w_idx]);
                                        end
                                    end
                                end
                                // Right-shift by WEIGHT_FRAC to maintain Q7.8
                                shifted = mac_acc >>> WEIGHT_FRAC;
                                // Add bias (already in Q7.8)
                                shifted = shifted + sext_a($signed(conv1_biases[oc]));
                                out_idx = oc*CONV1_OH*CONV1_OW + oh*CONV1_OW + ow;
                                conv1_out[out_idx] = clamp16(shifted);
                            end
                        end
                    end
                    $display("[CNN] Conv1 done. Sample: conv1_out[0]=%0d, conv1_out[100]=%0d",
                             $signed(conv1_out[0]), $signed(conv1_out[100]));
                    state <= S_RELU1_POOL;
                end

                // --------------------------------------------------------
                // RELU1 + MAXPOOL1: 8x64x64 -> 8x32x32
                // --------------------------------------------------------
                S_RELU1_POOL: begin
                    $display("[CNN] Computing ReLU1 + MaxPool1 (2x2)...");
                    for (oc = 0; oc < CONV1_OC; oc = oc + 1) begin
                        for (oh = 0; oh < POOL1_OH; oh = oh + 1) begin
                            for (ow = 0; ow < POOL1_OW; ow = ow + 1) begin
                                // 2x2 max pool with ReLU
                                h2 = oh * 2;
                                w2 = ow * 2;
                                v00 = conv1_out[oc*CONV1_OH*CONV1_OW + h2*CONV1_OW + w2];
                                v01 = conv1_out[oc*CONV1_OH*CONV1_OW + h2*CONV1_OW + (w2+1)];
                                v10 = conv1_out[oc*CONV1_OH*CONV1_OW + (h2+1)*CONV1_OW + w2];
                                v11 = conv1_out[oc*CONV1_OH*CONV1_OW + (h2+1)*CONV1_OW + (w2+1)];
                                // ReLU first
                                if (v00 < 0) v00 = 0;
                                if (v01 < 0) v01 = 0;
                                if (v10 < 0) v10 = 0;
                                if (v11 < 0) v11 = 0;
                                // Max pool
                                max_val = v00;
                                if (v01 > max_val) max_val = v01;
                                if (v10 > max_val) max_val = v10;
                                if (v11 > max_val) max_val = v11;
                                pool1_out[oc*POOL1_OH*POOL1_OW + oh*POOL1_OW + ow] = max_val;
                            end
                        end
                    end
                    $display("[CNN] ReLU1+Pool1 done. pool1_out[0]=%0d", $signed(pool1_out[0]));
                    state <= S_CONV2;
                end

                // --------------------------------------------------------
                // CONV2: 8->16, 3x3, pad=1, stride=1
                // Input: pool1_out[ic*32*32 + h*32 + w]  (8x32x32)
                // Output: conv2_out[oc*32*32 + oh*32 + ow]  (16x32x32)
                // --------------------------------------------------------
                S_CONV2: begin
                    $display("[CNN] Computing Conv2 (8->16, 3x3)...");
                    for (oc = 0; oc < CONV2_OC; oc = oc + 1) begin
                        for (oh = 0; oh < CONV2_OH; oh = oh + 1) begin
                            for (ow = 0; ow < CONV2_OW; ow = ow + 1) begin
                                mac_acc = 0;
                                for (ic = 0; ic < CONV2_IC; ic = ic + 1) begin
                                    for (kh = 0; kh < CONV2_K; kh = kh + 1) begin
                                        for (kw = 0; kw < CONV2_K; kw = kw + 1) begin
                                            ih_idx = oh + kh - 1;
                                            iw_idx = ow + kw - 1;
                                            if (ih_idx >= 0 && ih_idx < CONV2_IH &&
                                                iw_idx >= 0 && iw_idx < CONV2_IW) begin
                                                padded_val = pool1_out[ic*CONV2_IH*CONV2_IW + ih_idx*CONV2_IW + iw_idx];
                                            end else begin
                                                padded_val = 0;
                                            end
                                            w_idx = oc*(CONV2_IC*CONV2_K*CONV2_K) + ic*(CONV2_K*CONV2_K) + kh*CONV2_K + kw;
                                            mac_acc = mac_acc + sext_a(padded_val) * sext_w(conv2_weights[w_idx]);
                                        end
                                    end
                                end
                                shifted = mac_acc >>> WEIGHT_FRAC;
                                shifted = shifted + sext_a($signed(conv2_biases[oc]));
                                out_idx = oc*CONV2_OH*CONV2_OW + oh*CONV2_OW + ow;
                                conv2_out[out_idx] = clamp16(shifted);
                            end
                        end
                    end
                    $display("[CNN] Conv2 done. Sample: conv2_out[0]=%0d", $signed(conv2_out[0]));
                    state <= S_RELU2_POOL;
                end

                // --------------------------------------------------------
                // RELU2 + MAXPOOL2: 16x32x32 -> 16x16x16
                // --------------------------------------------------------
                S_RELU2_POOL: begin
                    $display("[CNN] Computing ReLU2 + MaxPool2 (2x2)...");
                    for (oc = 0; oc < CONV2_OC; oc = oc + 1) begin
                        for (oh = 0; oh < POOL2_OH; oh = oh + 1) begin
                            for (ow = 0; ow < POOL2_OW; ow = ow + 1) begin
                                h2 = oh * 2;
                                w2 = ow * 2;
                                v00 = conv2_out[oc*CONV2_OH*CONV2_OW + h2*CONV2_OW + w2];
                                v01 = conv2_out[oc*CONV2_OH*CONV2_OW + h2*CONV2_OW + (w2+1)];
                                v10 = conv2_out[oc*CONV2_OH*CONV2_OW + (h2+1)*CONV2_OW + w2];
                                v11 = conv2_out[oc*CONV2_OH*CONV2_OW + (h2+1)*CONV2_OW + (w2+1)];
                                if (v00 < 0) v00 = 0;
                                if (v01 < 0) v01 = 0;
                                if (v10 < 0) v10 = 0;
                                if (v11 < 0) v11 = 0;
                                max_val = v00;
                                if (v01 > max_val) max_val = v01;
                                if (v10 > max_val) max_val = v10;
                                if (v11 > max_val) max_val = v11;
                                pool2_out[oc*POOL2_OH*POOL2_OW + oh*POOL2_OW + ow] = max_val;
                            end
                        end
                    end
                    $display("[CNN] ReLU2+Pool2 done. pool2_out[0]=%0d", $signed(pool2_out[0]));
                    state <= S_FC1;
                end

                // --------------------------------------------------------
                // FC1: 4096 -> 64
                // Input: pool2_out (flattened, 16*16*16 = 4096)
                // Output: fc1_out[64]
                // --------------------------------------------------------
                S_FC1: begin
                    $display("[CNN] Computing FC1 (4096->64)...");
                    for (o_n = 0; o_n < FC1_OUT; o_n = o_n + 1) begin
                        mac_acc = 0;
                        for (i_n = 0; i_n < FC1_IN; i_n = i_n + 1) begin
                            mac_acc = mac_acc + sext_a(pool2_out[i_n]) * sext_w(fc1_weights[o_n * FC1_IN + i_n]);
                        end
                        shifted = mac_acc >>> WEIGHT_FRAC;
                        shifted = shifted + sext_a($signed(fc1_biases[o_n]));
                        fc1_out[o_n] = clamp16(shifted);
                    end
                    $display("[CNN] FC1 done. fc1_out[0]=%0d, fc1_out[1]=%0d",
                             $signed(fc1_out[0]), $signed(fc1_out[1]));
                    state <= S_RELU3;
                end

                // --------------------------------------------------------
                // RELU3: apply ReLU to FC1 output
                // --------------------------------------------------------
                S_RELU3: begin
                    $display("[CNN] Computing ReLU3...");
                    for (o_n = 0; o_n < FC1_OUT; o_n = o_n + 1) begin
                        if (fc1_out[o_n] < 0) fc1_out[o_n] = 0;
                    end
                    state <= S_FC2;
                end

                // --------------------------------------------------------
                // FC2: 64 -> 2
                // --------------------------------------------------------
                S_FC2: begin
                    $display("[CNN] Computing FC2 (64->2)...");
                    for (o_n = 0; o_n < FC2_OUT; o_n = o_n + 1) begin
                        mac_acc = 0;
                        for (i_n = 0; i_n < FC2_IN; i_n = i_n + 1) begin
                            mac_acc = mac_acc + sext_a(fc1_out[i_n]) * sext_w(fc2_weights[o_n * FC2_IN + i_n]);
                        end
                        shifted = mac_acc >>> WEIGHT_FRAC;
                        shifted = shifted + sext_a($signed(fc2_biases[o_n]));
                        fc2_out[o_n] = shifted;
                    end
                    $display("[CNN] FC2 done.");
                    $display("[CNN]   Score[0] (Healthy)   = %0d", fc2_out[0]);
                    $display("[CNN]   Score[1] (Unhealthy) = %0d", fc2_out[1]);
                    state <= S_OUTPUT;
                end

                // --------------------------------------------------------
                // OUTPUT: argmax + confidence
                // --------------------------------------------------------
                S_OUTPUT: begin
                    class_scores[0] <= fc2_out[0];
                    class_scores[1] <= fc2_out[1];

                    if (fc2_out[0] >= fc2_out[1]) begin
                        predicted_class <= 8'd0;
                        $display("[CNN] Prediction: Healthy (class 0)");
                    end else begin
                        predicted_class <= 8'd1;
                        $display("[CNN] Prediction: Unhealthy (class 1)");
                    end

                    // Confidence: approximate as sigmoid of score difference
                    // For simplicity, use a fixed high confidence since the
                    // actual softmax is computed in the testbench/host
                    if (fc2_out[0] > fc2_out[1])
                        confidence <= (fc2_out[0] - fc2_out[1]) > 256 ? 16'h7000 : 16'h5000;
                    else
                        confidence <= (fc2_out[1] - fc2_out[0]) > 256 ? 16'h7000 : 16'h5000;

                    inference_done <= 1;
                    result_valid <= 1;
                    dut_ready <= 1;
                    state <= S_IDLE;
                    $display("[CNN] Inference complete!");
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
