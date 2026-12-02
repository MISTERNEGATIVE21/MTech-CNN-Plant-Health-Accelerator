//============================================================================
// V-Compat CNN Top Module Wrapper
//
// Changes from original cnn_top.v for V-compat:
//   1. Replaced unpacked array port class_scores[0:1] with two scalar ports
//   2. Added verilator lint_off pragmas
//   3. Changed $display to be optional via VERILATOR define
//   4. Same behavioral model, same fixed-point arithmetic
//============================================================================
`timescale 1ns / 1ps

module cnn_top_vl #(
    parameter DATA_W = 16,
    parameter WEIGHT_W = 8,
    parameter ACC_W  = 32,
    parameter NUM_CLASSES = 2,
    parameter IMG_W = 64,
    parameter IMG_H = 64
)(
    input  wire clk,
    input  wire rst_n,
    input  wire start_inference,
    output reg  inference_done,
    output reg  result_valid,
    output reg  dut_ready,
    input  wire signed [DATA_W-1:0] pixel_data,
    input  wire pixel_valid,
    // V-tool: unpacked array port replaced with individual signals
    output reg  signed [ACC_W-1:0]  class_score_0,  // Healthy score
    output reg  signed [ACC_W-1:0]  class_score_1,  // Unhealthy score
    output reg  [7:0] predicted_class,
    output reg  [15:0] confidence
);

    /* verilator lint_off WIDTHEXPAND */
    /* verilator lint_off UNUSEDSIGNAL */
    /* verilator lint_off UNUSEDLOOP */
    /* verilator lint_off BLKSEQ */
    /* verilator lint_off UNDRIVEN */
    /* verilator lint_off UNOPTFLAT */
    /* verilator lint_off VARHIDDEN */
    /* verilator lint_off WIDTHTRUNC */
    /* verilator lint_off CASEINCOMPLETE */
    /* verilator lint_off INITIALDLY */
    /* verilator lint_off STMTDLY */
    /* verilator lint_off SYNCASYNCNET */

    // ================================================================
    // Parameters
    // ================================================================
    localparam TOTAL_PIXELS = IMG_W * IMG_H * 3;  // 12288
    localparam WEIGHT_FRAC  = 7;
    localparam ACT_FRAC     = 8;

    localparam CONV1_IC = 3;
    localparam CONV1_OC = 8;
    localparam CONV1_K  = 3;
    localparam CONV1_IH = 64;
    localparam CONV1_IW = 64;
    localparam CONV1_OH = 64;
    localparam CONV1_OW = 64;
    localparam CONV1_WEIGHT_COUNT = 216;
    localparam CONV1_BIAS_COUNT   = 8;

    localparam POOL1_OH = 32;
    localparam POOL1_OW = 32;

    localparam CONV2_IC = 8;
    localparam CONV2_OC = 16;
    localparam CONV2_K  = 3;
    localparam CONV2_IH = 32;
    localparam CONV2_IW = 32;
    localparam CONV2_OH = 32;
    localparam CONV2_OW = 32;
    localparam CONV2_WEIGHT_COUNT = 1152;
    localparam CONV2_BIAS_COUNT   = 16;

    localparam POOL2_OH = 16;
    localparam POOL2_OW = 16;

    localparam FC1_IN  = 4096;
    localparam FC1_OUT = 64;
    localparam FC1_WEIGHT_COUNT = 262144;
    localparam FC1_BIAS_COUNT   = 64;

    localparam FC2_IN  = 64;
    localparam FC2_OUT = 2;
    localparam FC2_WEIGHT_COUNT = 128;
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
    // Weight & Bias Storage
    // ================================================================
    reg [WEIGHT_W-1:0] conv1_weights [0:CONV1_WEIGHT_COUNT-1];
    reg [DATA_W-1:0]   conv1_biases  [0:CONV1_BIAS_COUNT-1];
    reg [WEIGHT_W-1:0] conv2_weights [0:CONV2_WEIGHT_COUNT-1];
    reg [DATA_W-1:0]   conv2_biases  [0:CONV2_BIAS_COUNT-1];
    /* verilator lint_off LITENDIAN */
    reg [WEIGHT_W-1:0] fc1_weights   [0:FC1_WEIGHT_COUNT-1];
    /* verilator lint_on LITENDIAN */
    reg [DATA_W-1:0]   fc1_biases    [0:FC1_BIAS_COUNT-1];
    reg [WEIGHT_W-1:0] fc2_weights   [0:FC2_WEIGHT_COUNT-1];
    reg [DATA_W-1:0]   fc2_biases    [0:FC2_BIAS_COUNT-1];

    // ================================================================
    // Activation Buffers
    // ================================================================
    reg signed [DATA_W-1:0] input_buf [0:TOTAL_PIXELS-1];
    reg signed [DATA_W-1:0] conv1_out [0:CONV1_OC*CONV1_OH*CONV1_OW-1];
    reg signed [DATA_W-1:0] pool1_out [0:CONV1_OC*POOL1_OH*POOL1_OW-1];
    reg signed [DATA_W-1:0] conv2_out [0:CONV2_OC*CONV2_OH*CONV2_OW-1];
    reg signed [DATA_W-1:0] pool2_out [0:CONV2_OC*POOL2_OH*POOL2_OW-1];
    reg signed [DATA_W-1:0] fc1_out   [0:FC1_OUT-1];
    reg signed [ACC_W-1:0]  fc2_out   [0:FC2_OUT-1];

    // ================================================================
    // Load Weights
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
    end

    // ================================================================
    // Helper Functions
    // ================================================================
    function signed [ACC_W-1:0] sext_w;
        input [WEIGHT_W-1:0] w;
        reg signed [WEIGHT_W-1:0] ws;
        begin
            ws = w;
            sext_w = {{(ACC_W-WEIGHT_W){ws[WEIGHT_W-1]}}, ws};
        end
    endfunction

    function signed [ACC_W-1:0] sext_a;
        input signed [DATA_W-1:0] a;
        begin
            sext_a = {{(ACC_W-DATA_W){a[DATA_W-1]}}, a};
        end
    endfunction

    function signed [DATA_W-1:0] clamp16;
        input signed [ACC_W-1:0] val;
        begin
            if (val > 32'sd32767)
                clamp16 = 16'sd32767;
            else if (val < -32'sd32768)
                clamp16 = -16'sd32768;
            else
                clamp16 = val[DATA_W-1:0];
        end
    endfunction

    // ================================================================
    // Main FSM
    // ================================================================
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
            class_score_0 <= 0;
            class_score_1 <= 0;
        end else begin
            case (state)
                S_IDLE: begin
                    inference_done <= 0;
                    result_valid <= 0;
                    if (start_inference) begin
                        state <= S_LOAD_PIX;
                        dut_ready <= 0;
                        pixel_count <= 0;
                    end
                end

                S_LOAD_PIX: begin
                    if (pixel_valid) begin
                        input_buf[pixel_count] <= pixel_data;
                        pixel_count <= pixel_count + 1;
                    end
                    if (pixel_count >= TOTAL_PIXELS) begin
                        state <= S_CONV1;
                    end
                end

                S_CONV1: begin
                    for (oc = 0; oc < CONV1_OC; oc = oc + 1) begin
                        for (oh = 0; oh < CONV1_OH; oh = oh + 1) begin
                            for (ow = 0; ow < CONV1_OW; ow = ow + 1) begin
                                mac_acc = 0;
                                for (ic = 0; ic < CONV1_IC; ic = ic + 1) begin
                                    for (kh = 0; kh < CONV1_K; kh = kh + 1) begin
                                        for (kw = 0; kw < CONV1_K; kw = kw + 1) begin
                                            ih_idx = oh + kh - 1;
                                            iw_idx = ow + kw - 1;
                                            if (ih_idx >= 0 && ih_idx < CONV1_IH &&
                                                iw_idx >= 0 && iw_idx < CONV1_IW) begin
                                                padded_val = input_buf[ic*CONV1_IH*CONV1_IW + ih_idx*CONV1_IW + iw_idx];
                                            end else begin
                                                padded_val = 0;
                                            end
                                            w_idx = oc*(CONV1_IC*CONV1_K*CONV1_K) + ic*(CONV1_K*CONV1_K) + kh*CONV1_K + kw;
                                            mac_acc = mac_acc + sext_a(padded_val) * sext_w(conv1_weights[w_idx]);
                                        end
                                    end
                                end
                                shifted = mac_acc >>> WEIGHT_FRAC;
                                shifted = shifted + sext_a($signed(conv1_biases[oc]));
                                out_idx = oc*CONV1_OH*CONV1_OW + oh*CONV1_OW + ow;
                                conv1_out[out_idx] = clamp16(shifted);
                            end
                        end
                    end
                    state <= S_RELU1_POOL;
                end

                S_RELU1_POOL: begin
                    for (oc = 0; oc < CONV1_OC; oc = oc + 1) begin
                        for (oh = 0; oh < POOL1_OH; oh = oh + 1) begin
                            for (ow = 0; ow < POOL1_OW; ow = ow + 1) begin
                                h2 = oh * 2;
                                w2 = ow * 2;
                                v00 = conv1_out[oc*CONV1_OH*CONV1_OW + h2*CONV1_OW + w2];
                                v01 = conv1_out[oc*CONV1_OH*CONV1_OW + h2*CONV1_OW + (w2+1)];
                                v10 = conv1_out[oc*CONV1_OH*CONV1_OW + (h2+1)*CONV1_OW + w2];
                                v11 = conv1_out[oc*CONV1_OH*CONV1_OW + (h2+1)*CONV1_OW + (w2+1)];
                                if (v00 < 0) v00 = 0;
                                if (v01 < 0) v01 = 0;
                                if (v10 < 0) v10 = 0;
                                if (v11 < 0) v11 = 0;
                                max_val = v00;
                                if (v01 > max_val) max_val = v01;
                                if (v10 > max_val) max_val = v10;
                                if (v11 > max_val) max_val = v11;
                                pool1_out[oc*POOL1_OH*POOL1_OW + oh*POOL1_OW + ow] = max_val;
                            end
                        end
                    end
                    state <= S_CONV2;
                end

                S_CONV2: begin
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
                    state <= S_RELU2_POOL;
                end

                S_RELU2_POOL: begin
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
                    state <= S_FC1;
                end

                S_FC1: begin
                    for (o_n = 0; o_n < FC1_OUT; o_n = o_n + 1) begin
                        mac_acc = 0;
                        for (i_n = 0; i_n < FC1_IN; i_n = i_n + 1) begin
                            mac_acc = mac_acc + sext_a(pool2_out[i_n]) * sext_w(fc1_weights[o_n * FC1_IN + i_n]);
                        end
                        shifted = mac_acc >>> WEIGHT_FRAC;
                        shifted = shifted + sext_a($signed(fc1_biases[o_n]));
                        fc1_out[o_n] = clamp16(shifted);
                    end
                    state <= S_RELU3;
                end

                S_RELU3: begin
                    for (o_n = 0; o_n < FC1_OUT; o_n = o_n + 1) begin
                        if (fc1_out[o_n] < 0) fc1_out[o_n] = 0;
                    end
                    state <= S_FC2;
                end

                S_FC2: begin
                    for (o_n = 0; o_n < FC2_OUT; o_n = o_n + 1) begin
                        mac_acc = 0;
                        for (i_n = 0; i_n < FC2_IN; i_n = i_n + 1) begin
                            mac_acc = mac_acc + sext_a(fc1_out[i_n]) * sext_w(fc2_weights[o_n * FC2_IN + i_n]);
                        end
                        shifted = mac_acc >>> WEIGHT_FRAC;
                        shifted = shifted + sext_a($signed(fc2_biases[o_n]));
                        fc2_out[o_n] = shifted;
                    end
                    state <= S_OUTPUT;
                end

                S_OUTPUT: begin
                    class_score_0 <= fc2_out[0];
                    class_score_1 <= fc2_out[1];

                    if (fc2_out[0] >= fc2_out[1]) begin
                        predicted_class <= 8'd0;
                    end else begin
                        predicted_class <= 8'd1;
                    end

                    if (fc2_out[0] > fc2_out[1])
                        confidence <= (fc2_out[0] - fc2_out[1]) > 256 ? 16'h7000 : 16'h5000;
                    else
                        confidence <= (fc2_out[1] - fc2_out[0]) > 256 ? 16'h7000 : 16'h5000;

                    inference_done <= 1;
                    result_valid <= 1;
                    dut_ready <= 1;
                    state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
