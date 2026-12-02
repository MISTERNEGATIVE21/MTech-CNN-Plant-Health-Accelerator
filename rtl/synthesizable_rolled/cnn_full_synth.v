//============================================================================
// Rolled, Synthesizable CNN Accelerator for Plant Health Detection (Full Model)
//
// Computes Conv1(3->8) -> MaxPool1 -> Conv2(8->16) -> MaxPool2 ->
//            FC1(4096->64) -> FC2(64->2) -> Argmax
// Input: 64x64x3 (12288 pixels), Output: 2 classes
//
// Designed to be synthesized in Yosys without OOM/DFF explosion by:
//   1. Sequential scheduling (1 MAC per clock cycle via counters, no loop unrolling).
//   2. Mapped memories for activations and large weights (inferred as Block RAM/ROM).
//============================================================================
`timescale 1ns / 1ps

module cnn_full_synth (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    output reg         done,
    output reg  [7:0]  class_out,
    output reg  [31:0] score_0,
    output reg  [31:0] score_1,
    
    // Pixel writing interface (for loading input)
    input  wire [13:0] pixel_addr_in,
    input  wire signed [15:0] pixel_data_in,
    input  wire        pixel_we
);

    // ================================================================
    // Dimensions & Parameters
    // ================================================================
    localparam IMG_SIZE   = 64;
    localparam NUM_CH     = 3;
    localparam TOTAL_PIX  = IMG_SIZE * IMG_SIZE * NUM_CH; // 12288
    
    localparam CONV1_IC   = 3;
    localparam CONV1_OC   = 8;
    localparam CONV1_K    = 3;
    localparam CONV1_OH   = 64;
    localparam CONV1_OW   = 64;
    
    localparam POOL1_H    = 32;
    localparam POOL1_W    = 32;
    
    localparam CONV2_IC   = 8;
    localparam CONV2_OC   = 16;
    localparam CONV2_K    = 3;
    localparam CONV2_OH   = 32;
    localparam CONV2_OW   = 32;
    
    localparam POOL2_H    = 16;
    localparam POOL2_W    = 16;
    
    localparam FC1_IN     = 16 * 16 * 16; // 4096
    localparam FC1_OUT    = 64;
    localparam FC2_IN     = 64;
    localparam FC2_OUT    = 2;

    // ================================================================
    // FSM States
    // ================================================================
    localparam [3:0] S_IDLE   = 4'd0;
    localparam [3:0] S_CONV1  = 4'd1;
    localparam [3:0] S_POOL1  = 4'd2;
    localparam [3:0] S_CONV2  = 4'd3;
    localparam [3:0] S_POOL2  = 4'd4;
    localparam [3:0] S_FC1    = 4'd5;
    localparam [3:0] S_FC2    = 4'd6;
    localparam [3:0] S_ARGMAX = 4'd7;
    localparam [3:0] S_DONE   = 4'd8;

    reg [3:0] state;

    // Counters for loops
    reg [3:0]  oc_cnt; // up to 16
    reg [3:0]  ic_cnt; // up to 8
    reg [5:0]  oh_cnt, ow_cnt; // up to 64
    reg [1:0]  kh_cnt, kw_cnt; // up to 3
    reg [12:0] fc_i_cnt; // up to 4096
    reg [5:0]  fc_n_cnt; // up to 64
    reg [4:0]  pool_ch_cnt; // up to 16
    reg [4:0]  pool_oh_cnt, pool_ow_cnt; // up to 32

    // MAC Arithmetic registers
    reg signed [31:0] mac_acc;
    reg signed [31:0] shifted;

    // ================================================================
    // Buffers (Inferred as Block RAMs by Yosys)
    // ================================================================
    reg signed [15:0] input_buf [0:TOTAL_PIX-1]; // 12288 words
    reg signed [15:0] conv1_out [0:CONV1_OC*CONV1_OH*CONV1_OW-1]; // 32768 words
    reg signed [15:0] pool1_out [0:CONV1_OC*POOL1_H*POOL1_W-1];  // 8192 words
    reg signed [15:0] conv2_out [0:CONV2_OC*CONV2_OH*CONV2_OW-1]; // 16384 words
    reg signed [15:0] pool2_out [0:CONV2_OC*POOL2_H*POOL2_W-1];  // 4096 words
    reg signed [15:0] fc1_out   [0:FC1_OUT-1]; // 64 words
    reg signed [31:0] fc2_out   [0:FC2_OUT-1]; // 2 words (32-bit score)

    // Write input pixel
    always @(posedge clk) begin
        if (pixel_we)
            input_buf[pixel_addr_in] <= pixel_data_in;
    end

    // ================================================================
    // ROM interfaces for weights
    // ================================================================
    // Small weights (Conv1, Conv2, FC2) are stored in small registers/arrays
    // Giant weight (FC1 = 262,144 bytes) is mapped to an external ROM module
    
    reg [7:0] conv1_weights [0:215];
    reg signed [15:0] conv1_biases [0:7];
    
    reg [7:0] conv2_weights [0:1151];
    reg signed [15:0] conv2_biases [0:15];
    
    reg [7:0] fc2_weights [0:127];
    reg signed [15:0] fc2_biases [0:1];

    reg signed [15:0] fc1_biases [0:63];

    // Initialize small weights
    integer i;
    initial begin
        for (i = 0; i < 216; i = i + 1) conv1_weights[i] = 8'h01;
        for (i = 0; i < 8; i = i + 1) conv1_biases[i] = 16'sd0;
        for (i = 0; i < 1152; i = i + 1) conv2_weights[i] = 8'h01;
        for (i = 0; i < 16; i = i + 1) conv2_biases[i] = 16'sd0;
        for (i = 0; i < 128; i = i + 1) fc2_weights[i] = 8'h01;
        for (i = 0; i < 2; i = i + 1) fc2_biases[i] = 16'sd0;
        for (i = 0; i < 64; i = i + 1) fc1_biases[i] = 16'sd0;
    end

    // External ROM for FC1 Weights (262,144 x 8-bit)
    wire [17:0] fc1_rom_addr = fc_n_cnt * 4096 + fc_i_cnt;
    wire [7:0]  fc1_rom_dout;
    
    fc1_weight_rom fc1_rom_inst (
        .clk(clk),
        .addr(fc1_rom_addr),
        .dout(fc1_rom_dout)
    );

    // ================================================================
    // Helper Sign Extension & Clamping Functions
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
    // Combinational Address Indices
    // ================================================================
    reg signed [15:0] padded_pixel;
    reg signed [15:0] padded_pool1;
    reg [7:0] conv1_w_idx;
    reg [14:0] conv1_out_idx;
    reg [10:0] conv2_w_idx;
    reg [13:0] conv2_out_idx;
    integer pix_ih, pix_iw;

    always @(*) begin
        // Conv1 padding and index logic
        pix_ih = oh_cnt + kh_cnt - 1;
        pix_iw = ow_cnt + kw_cnt - 1;
        if (pix_ih >= 0 && pix_ih < IMG_SIZE && pix_iw >= 0 && pix_iw < IMG_SIZE)
            padded_pixel = input_buf[ic_cnt * 4096 + pix_ih * 64 + pix_iw];
        else
            padded_pixel = 16'sd0;

        conv1_w_idx = oc_cnt * 27 + ic_cnt * 9 + kh_cnt * 3 + kw_cnt;
        conv1_out_idx = oc_cnt * 4096 + oh_cnt * 64 + ow_cnt;

        // Conv2 padding and index logic
        pix_ih = oh_cnt + kh_cnt - 1;
        pix_iw = ow_cnt + kw_cnt - 1;
        if (pix_ih >= 0 && pix_ih < 32 && pix_iw >= 0 && pix_iw < 32)
            padded_pool1 = pool1_out[ic_cnt * 1024 + pix_ih * 32 + pix_iw];
        else
            padded_pool1 = 16'sd0;

        conv2_w_idx = oc_cnt * 72 + ic_cnt * 9 + kh_cnt * 3 + kw_cnt;
        conv2_out_idx = oc_cnt * 1024 + oh_cnt * 32 + ow_cnt;
    end

    // ================================================================
    // Rolled Sequential State Machine
    // ================================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            done <= 1'b0;
            class_out <= 8'd0;
            score_0 <= 32'd0;
            score_1 <= 32'd0;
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

                // ----------------------------------------------------
                // CONV1: 3x3 kernel, 3 input ch, 8 output ch
                // ----------------------------------------------------
                S_CONV1: begin
                    if (kh_cnt > 0 || kw_cnt > 0 || ic_cnt > 0)
                        mac_acc <= mac_acc + sext16(padded_pixel) * sext8(conv1_weights[conv1_w_idx]);
                    else
                        mac_acc <= sext16(padded_pixel) * sext8(conv1_weights[conv1_w_idx]);

                    // Counter traversal
                    if (kw_cnt < 2)
                        kw_cnt <= kw_cnt + 1;
                    else if (kh_cnt < 2) begin
                        kh_cnt <= kh_cnt + 1; kw_cnt <= 0;
                    end else if (ic_cnt < 2) begin
                        ic_cnt <= ic_cnt + 1; kh_cnt <= 0; kw_cnt <= 0;
                    end else begin
                        // Pixel position completed - Shift and scale (Q7.8)
                        shifted = (mac_acc + sext16(padded_pixel) * sext8(conv1_weights[conv1_w_idx])) >>> 7;
                        shifted = shifted + sext16(conv1_biases[oc_cnt]);
                        conv1_out[conv1_out_idx] <= clamp16(shifted);
                        
                        mac_acc <= 32'sd0;
                        ic_cnt <= 0; kh_cnt <= 0; kw_cnt <= 0;
                        
                        if (ow_cnt < 63)
                            ow_cnt <= ow_cnt + 1;
                        else if (oh_cnt < 63) begin
                            oh_cnt <= oh_cnt + 1; ow_cnt <= 0;
                        end else if (oc_cnt < 7) begin
                            oc_cnt <= oc_cnt + 1; oh_cnt <= 0; ow_cnt <= 0;
                        end else begin
                            state <= S_POOL1;
                            pool_ch_cnt <= 0; pool_oh_cnt <= 0; pool_ow_cnt <= 0;
                        end
                    end
                end

                // ----------------------------------------------------
                // POOL1: ReLU + MaxPool 2x2 (64x64 -> 32x32)
                // ----------------------------------------------------
                S_POOL1: begin
                    begin : pool1_block
                        reg signed [15:0] pv00, pv01, pv10, pv11;
                        reg signed [15:0] pm1, pm2, pm;
                        // Read 2x2 elements from conv1_out and apply ReLU
                        pv00 = relu16(conv1_out[pool_ch_cnt*4096 + pool_oh_cnt*2*64 + pool_ow_cnt*2]);
                        pv01 = relu16(conv1_out[pool_ch_cnt*4096 + pool_oh_cnt*2*64 + pool_ow_cnt*2+1]);
                        pv10 = relu16(conv1_out[pool_ch_cnt*4096 + (pool_oh_cnt*2+1)*64 + pool_ow_cnt*2]);
                        pv11 = relu16(conv1_out[pool_ch_cnt*4096 + (pool_oh_cnt*2+1)*64 + pool_ow_cnt*2+1]);
                        pm1 = (pv00 > pv01) ? pv00 : pv01;
                        pm2 = (pv10 > pv11) ? pv10 : pv11;
                        pm  = (pm1 > pm2) ? pm1 : pm2;
                        pool1_out[pool_ch_cnt*1024 + pool_oh_cnt*32 + pool_ow_cnt] <= pm;
                    end

                    if (pool_ow_cnt < 31)
                        pool_ow_cnt <= pool_ow_cnt + 1;
                    else if (pool_oh_cnt < 31) begin
                        pool_oh_cnt <= pool_oh_cnt + 1; pool_ow_cnt <= 0;
                    end else if (pool_ch_cnt < 7) begin
                        pool_ch_cnt <= pool_ch_cnt + 1; pool_oh_cnt <= 0; pool_ow_cnt <= 0;
                    end else begin
                        state <= S_CONV2;
                        oc_cnt <= 0; oh_cnt <= 0; ow_cnt <= 0;
                        ic_cnt <= 0; kh_cnt <= 0; kw_cnt <= 0;
                        mac_acc <= 32'sd0;
                    end
                end

                // ----------------------------------------------------
                // CONV2: 3x3 kernel, 8 input ch, 16 output ch
                // ----------------------------------------------------
                S_CONV2: begin
                    if (kh_cnt > 0 || kw_cnt > 0 || ic_cnt > 0)
                        mac_acc <= mac_acc + sext16(padded_pool1) * sext8(conv2_weights[conv2_w_idx]);
                    else
                        mac_acc <= sext16(padded_pool1) * sext8(conv2_weights[conv2_w_idx]);

                    // Counter traversal
                    if (kw_cnt < 2)
                        kw_cnt <= kw_cnt + 1;
                    else if (kh_cnt < 2) begin
                        kh_cnt <= kh_cnt + 1; kw_cnt <= 0;
                    end else if (ic_cnt < 7) begin
                        ic_cnt <= ic_cnt + 1; kh_cnt <= 0; kw_cnt <= 0;
                    end else begin
                        // Pixel position completed - Shift and scale (Q7.8)
                        shifted = (mac_acc + sext16(padded_pool1) * sext8(conv2_weights[conv2_w_idx])) >>> 7;
                        shifted = shifted + sext16(conv2_biases[oc_cnt]);
                        conv2_out[conv2_out_idx] <= clamp16(shifted);
                        
                        mac_acc <= 32'sd0;
                        ic_cnt <= 0; kh_cnt <= 0; kw_cnt <= 0;
                        
                        if (ow_cnt < 31)
                            ow_cnt <= ow_cnt + 1;
                        else if (oh_cnt < 31) begin
                            oh_cnt <= oh_cnt + 1; ow_cnt <= 0;
                        end else if (oc_cnt < 15) begin
                            oc_cnt <= oc_cnt + 1; oh_cnt <= 0; ow_cnt <= 0;
                        end else begin
                            state <= S_POOL2;
                            pool_ch_cnt <= 0; pool_oh_cnt <= 0; pool_ow_cnt <= 0;
                        end
                    end
                end

                // ----------------------------------------------------
                // POOL2: ReLU + MaxPool 2x2 (32x32 -> 16x16)
                // ----------------------------------------------------
                S_POOL2: begin
                    begin : pool2_block
                        reg signed [15:0] pv00, pv01, pv10, pv11;
                        reg signed [15:0] pm1, pm2, pm;
                        // Read 2x2 elements from conv2_out and apply ReLU
                        pv00 = relu16(conv2_out[pool_ch_cnt*1024 + pool_oh_cnt*2*32 + pool_ow_cnt*2]);
                        pv01 = relu16(conv2_out[pool_ch_cnt*1024 + pool_oh_cnt*2*32 + pool_ow_cnt*2+1]);
                        pv10 = relu16(conv2_out[pool_ch_cnt*1024 + (pool_oh_cnt*2+1)*32 + pool_ow_cnt*2]);
                        pv11 = relu16(conv2_out[pool_ch_cnt*1024 + (pool_oh_cnt*2+1)*32 + pool_ow_cnt*2+1]);
                        pm1 = (pv00 > pv01) ? pv00 : pv01;
                        pm2 = (pv10 > pv11) ? pv10 : pv11;
                        pm  = (pm1 > pm2) ? pm1 : pm2;
                        pool2_out[pool_ch_cnt*256 + pool_oh_cnt*16 + pool_ow_cnt] <= pm;
                    end

                    if (pool_ow_cnt < 15)
                        pool_ow_cnt <= pool_ow_cnt + 1;
                    else if (pool_oh_cnt < 15) begin
                        pool_oh_cnt <= pool_oh_cnt + 1; pool_ow_cnt <= 0;
                    end else if (pool_ch_cnt < 15) begin
                        pool_ch_cnt <= pool_ch_cnt + 1; pool_oh_cnt <= 0; pool_ow_cnt <= 0;
                    end else begin
                        state <= S_FC1;
                        fc_n_cnt <= 0; fc_i_cnt <= 0; mac_acc <= 32'sd0;
                    end
                end

                // ----------------------------------------------------
                // FC1: 4096 inputs -> 64 output neurons (sequential)
                // Reads weights from the external fc1_weight_rom
                // ----------------------------------------------------
                S_FC1: begin
                    // Due to 1-cycle ROM read delay, we must accumulate from the previous address
                    if (fc_i_cnt > 0)
                        mac_acc <= mac_acc + sext16(pool2_out[fc_i_cnt-1]) * sext8(fc1_rom_dout);

                    if (fc_i_cnt < 4096) begin
                        fc_i_cnt <= fc_i_cnt + 1;
                    end else begin
                        // Last accumulation (using the value loaded in the last step)
                        shifted = (mac_acc + sext16(pool2_out[4095]) * sext8(fc1_rom_dout)) >>> 7;
                        shifted = shifted + sext16(fc1_biases[fc_n_cnt]);
                        // Write and apply ReLU activation function
                        fc1_out[fc_n_cnt] <= relu16(clamp16(shifted));
                        
                        mac_acc <= 32'sd0;
                        fc_i_cnt <= 0;
                        
                        if (fc_n_cnt < 63)
                            fc_n_cnt <= fc_n_cnt + 1;
                        else begin
                            state <= S_FC2;
                            fc_n_cnt <= 0; fc_i_cnt <= 0; mac_acc <= 32'sd0;
                        end
                    end
                end

                // ----------------------------------------------------
                // FC2: 64 inputs -> 2 output neurons (sequential)
                // ----------------------------------------------------
                S_FC2: begin
                    if (fc_i_cnt > 0)
                        mac_acc <= mac_acc + sext16(fc1_out[fc_i_cnt-1]) * sext8(fc2_weights[fc_n_cnt*64 + (fc_i_cnt-1)]);

                    if (fc_i_cnt < 64) begin
                        fc_i_cnt <= fc_i_cnt + 1;
                    end else begin
                        // Last accumulation
                        shifted = (mac_acc + sext16(fc1_out[63]) * sext8(fc2_weights[fc_n_cnt*64 + 63])) >>> 7;
                        fc2_out[fc_n_cnt] <= shifted + sext16(fc2_biases[fc_n_cnt]);
                        
                        mac_acc <= 32'sd0;
                        fc_i_cnt <= 0;
                        
                        if (fc_n_cnt < 1)
                            fc_n_cnt <= fc_n_cnt + 1;
                        else
                            state <= S_ARGMAX;
                    end
                end

                // ----------------------------------------------------
                // ARGMAX: Compare final classification scores
                // ----------------------------------------------------
                S_ARGMAX: begin
                    score_0 <= fc2_out[0];
                    score_1 <= fc2_out[1];
                    if (fc2_out[0] >= fc2_out[1])
                        class_out <= 8'd0; // Healthy
                    else
                        class_out <= 8'd1; // Unhealthy
                        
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
