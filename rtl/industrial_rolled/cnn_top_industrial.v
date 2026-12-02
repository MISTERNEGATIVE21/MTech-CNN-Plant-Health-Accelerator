//============================================================================
// Synopsys Design Compiler & Cadence Genus Compatible CNN Accelerator (Full Model)
//
// Computes Conv1(3->8) -> MaxPool1 -> Conv2(8->16) -> MaxPool2 ->
//            FC1(4096->64) -> FC2(64->2) -> Argmax
// Input: 64x64x3 (12288 pixels), Output: 2 classes
//
// Industry Synthesis Compatibility Features:
//   1. Uses standard // synopsys translate_off / translate_on pragmas.
//   2. Uses standard // genus translate_off / translate_on pragmas.
//   3. No multidimensional array ports (Verilog-2001 compatible).
//   4. Mapped block RAM/ROM memory ports suitable for memory compiler macros.
//   5. Fully sequential scheduling (rolled FSM, single MAC engine).
//============================================================================
`timescale 1ns / 1ps

module cnn_top_industrial (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    output reg         done,
    output reg  [7:0]  class_out,
    output reg  [31:0] score_0,
    output reg  [31:0] score_1,
    
    // Pixel input interface (from off-chip memory or controller)
    input  wire [13:0] pixel_addr_in,
    input  wire signed [15:0] pixel_data_in,
    input  wire        pixel_we
);

    // ================================================================
    // Dimensions & Parameters
    // ================================================================
    parameter DATA_W       = 16;
    parameter WEIGHT_W     = 8;
    parameter ACC_W        = 32;
    
    localparam IMG_SIZE   = 64;
    localparam TOTAL_PIX  = 12288; // 64*64*3
    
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
    
    localparam FC1_IN     = 4096;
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

    // Control Counters
    reg [3:0]  oc_cnt; 
    reg [3:0]  ic_cnt; 
    reg [5:0]  oh_cnt, ow_cnt; 
    reg [1:0]  kh_cnt, kw_cnt; 
    reg [12:0] fc_i_cnt; 
    reg [5:0]  fc_n_cnt; 
    reg [4:0]  pool_ch_cnt; 
    reg [4:0]  pool_oh_cnt, pool_ow_cnt; 

    // MAC Registers
    reg signed [ACC_W-1:0] mac_acc;
    reg signed [ACC_W-1:0] shifted;

    // ================================================================
    // On-Chip Weights
    // ================================================================
    reg [WEIGHT_W-1:0] conv1_weights [0:215];
    reg signed [DATA_W-1:0] conv1_biases [0:7];
    
    reg [WEIGHT_W-1:0] conv2_weights [0:1151];
    reg signed [DATA_W-1:0] conv2_biases [0:15];
    
    reg [WEIGHT_W-1:0] fc2_weights [0:127];
    reg signed [DATA_W-1:0] fc2_biases [0:1];

    reg signed [DATA_W-1:0] fc1_biases [0:63];

    // ROM Initialization
    // synopsys translate_off
    // genus translate_off
    initial begin
        $readmemh("conv1_weights.mem", conv1_weights);
        $readmemh("conv1_biases.mem",  conv1_biases);
        $readmemh("conv2_weights.mem", conv2_weights);
        $readmemh("conv2_biases.mem",  conv2_biases);
        $readmemh("fc1_biases.mem",    fc1_biases);
        $readmemh("fc2_weights.mem",   fc2_weights);
        $readmemh("fc2_biases.mem",    fc2_biases);
    end
    // genus translate_on
    // synopsys translate_on

    // ROM Interface for giant FC1 weight (262,144 bytes)
    wire [17:0] fc1_rom_addr = fc_n_cnt * 4096 + fc_i_cnt;
    wire [7:0]  fc1_rom_dout;
    
    fc1_weight_rom_industrial fc1_rom_inst (
        .clk(clk),
        .addr(fc1_rom_addr),
        .dout(fc1_rom_dout)
    );

    // ================================================================
    // Helper Math Functions
    // ================================================================
    function signed [ACC_W-1:0] sext8;
        input [WEIGHT_W-1:0] w;
        reg signed [WEIGHT_W-1:0] ws;
        begin
            ws = w;
            sext8 = {{(ACC_W-WEIGHT_W){ws[WEIGHT_W-1]}}, ws};
        end
    endfunction

    function signed [ACC_W-1:0] sext16;
        input signed [DATA_W-1:0] a;
        begin
            sext16 = {{(ACC_W-DATA_W){a[DATA_W-1]}}, a};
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

    function signed [DATA_W-1:0] relu16;
        input signed [DATA_W-1:0] val;
        begin
            relu16 = val[DATA_W-1] ? 16'sd0 : val;
        end
    endfunction

    // ================================================================
    // On-Chip Memory Read/Write Address & Data Declarations
    // ================================================================
    // input_buf
    wire signed [DATA_W-1:0] input_buf_rd_data;
    wire signed [31:0] pix_ih_expr = oh_cnt + kh_cnt - 32'sd1;
    wire signed [31:0] pix_iw_expr = ow_cnt + kw_cnt - 32'sd1;
    wire [13:0] input_buf_rd_addr = ic_cnt * 4096 + pix_ih_expr[11:0] * 64 + pix_iw_expr[11:0];
    wire [13:0] input_buf_wr_addr = pixel_addr_in;
    wire [15:0] input_buf_wr_data = pixel_data_in;
    wire        input_buf_we      = pixel_we;

    // conv1_out
    wire signed [DATA_W-1:0] conv1_out_rd_data0;
    wire signed [DATA_W-1:0] conv1_out_rd_data1;
    wire signed [DATA_W-1:0] conv1_out_rd_data2;
    wire signed [DATA_W-1:0] conv1_out_rd_data3;
    wire [14:0] conv1_out_rd_addr0 = pool_ch_cnt*4096 + pool_oh_cnt*2*64 + pool_ow_cnt*2;
    wire [14:0] conv1_out_rd_addr1 = pool_ch_cnt*4096 + pool_oh_cnt*2*64 + pool_ow_cnt*2 + 1;
    wire [14:0] conv1_out_rd_addr2 = pool_ch_cnt*4096 + (pool_oh_cnt*2+1)*64 + pool_ow_cnt*2;
    wire [14:0] conv1_out_rd_addr3 = pool_ch_cnt*4096 + (pool_oh_cnt*2+1)*64 + pool_ow_cnt*2 + 1;

    // pool1_out
    wire signed [DATA_W-1:0] pool1_out_rd_data;
    wire [12:0] pool1_out_rd_addr = ic_cnt * 1024 + pix_ih_expr[11:0] * 32 + pix_iw_expr[11:0];

    // conv2_out
    wire signed [DATA_W-1:0] conv2_out_rd_data0;
    wire signed [DATA_W-1:0] conv2_out_rd_data1;
    wire signed [DATA_W-1:0] conv2_out_rd_data2;
    wire signed [DATA_W-1:0] conv2_out_rd_data3;
    wire [13:0] conv2_out_rd_addr0 = pool_ch_cnt*1024 + pool_oh_cnt*2*32 + pool_ow_cnt*2;
    wire [13:0] conv2_out_rd_addr1 = pool_ch_cnt*1024 + pool_oh_cnt*2*32 + pool_ow_cnt*2 + 1;
    wire [13:0] conv2_out_rd_addr2 = pool_ch_cnt*1024 + (pool_oh_cnt*2+1)*32 + pool_ow_cnt*2;
    wire [13:0] conv2_out_rd_addr3 = pool_ch_cnt*1024 + (pool_oh_cnt*2+1)*32 + pool_ow_cnt*2 + 1;

    // pool2_out
    wire signed [DATA_W-1:0] pool2_out_rd_data;
    wire [11:0] pool2_out_rd_addr = (fc_i_cnt == 0) ? 12'd0 : (fc_i_cnt - 1);

    // ================================================================
    // Index Mapping Logic
    // ================================================================
    reg signed [DATA_W-1:0] padded_pixel;
    reg signed [DATA_W-1:0] padded_pool1;
    reg [7:0] conv1_w_idx;
    reg [14:0] conv1_out_idx;
    reg [10:0] conv2_w_idx;
    reg [13:0] conv2_out_idx;
    integer pix_ih, pix_iw;

    always @(*) begin
        pix_ih = oh_cnt + kh_cnt - 1;
        pix_iw = ow_cnt + kw_cnt - 1;
        if (pix_ih >= 0 && pix_ih < IMG_SIZE && pix_iw >= 0 && pix_iw < IMG_SIZE)
            padded_pixel = input_buf_rd_data;
        else
            padded_pixel = 16'sd0;

        conv1_w_idx = oc_cnt * 27 + ic_cnt * 9 + kh_cnt * 3 + kw_cnt;
        conv1_out_idx = oc_cnt * 4096 + oh_cnt * 64 + ow_cnt;

        pix_ih = oh_cnt + kh_cnt - 1;
        pix_iw = ow_cnt + kw_cnt - 1;
        if (pix_ih >= 0 && pix_ih < 32 && pix_iw >= 0 && pix_iw < 32)
            padded_pool1 = pool1_out_rd_data;
        else
            padded_pool1 = 16'sd0;

        conv2_w_idx = oc_cnt * 72 + ic_cnt * 9 + kh_cnt * 3 + kw_cnt;
        conv2_out_idx = oc_cnt * 1024 + oh_cnt * 32 + ow_cnt;
    end

    // ================================================================
    // Combinational Write Control
    // ================================================================
    wire         conv1_out_we = (state == S_CONV1 && kw_cnt == 2 && kh_cnt == 2 && ic_cnt == 2);
    wire  [14:0] conv1_out_wr_addr = conv1_out_idx;
    wire signed [ACC_W-1:0] conv1_mac_sum = mac_acc + sext16(padded_pixel) * sext8(conv1_weights[conv1_w_idx]);
    wire signed [ACC_W-1:0] conv1_shifted_val = (conv1_mac_sum >>> 7) + sext16(conv1_biases[oc_cnt]);
    wire  [15:0] conv1_out_wr_data = clamp16(conv1_shifted_val);

    wire         pool1_out_we = (state == S_POOL1);
    wire  [12:0] pool1_out_wr_addr = pool_ch_cnt*1024 + pool_oh_cnt*32 + pool_ow_cnt;
    wire signed [DATA_W-1:0] pool1_pv00 = relu16(conv1_out_rd_data0);
    wire signed [DATA_W-1:0] pool1_pv01 = relu16(conv1_out_rd_data1);
    wire signed [DATA_W-1:0] pool1_pv10 = relu16(conv1_out_rd_data2);
    wire signed [DATA_W-1:0] pool1_pv11 = relu16(conv1_out_rd_data3);
    wire signed [DATA_W-1:0] pool1_pm1 = (pool1_pv00 > pool1_pv01) ? pool1_pv00 : pool1_pv01;
    wire signed [DATA_W-1:0] pool1_pm2 = (pool1_pv10 > pool1_pv11) ? pool1_pv10 : pool1_pv11;
    wire signed [DATA_W-1:0] pool1_pm  = (pool1_pm1 > pool1_pm2) ? pool1_pm1 : pool1_pm2;
    wire  [15:0] pool1_out_wr_data = pool1_pm;

    wire         conv2_out_we = (state == S_CONV2 && kw_cnt == 2 && kh_cnt == 2 && ic_cnt == 7);
    wire  [13:0] conv2_out_wr_addr = conv2_out_idx;
    wire signed [ACC_W-1:0] conv2_mac_sum = mac_acc + sext16(padded_pool1) * sext8(conv2_weights[conv2_w_idx]);
    wire signed [ACC_W-1:0] conv2_shifted_val = (conv2_mac_sum >>> 7) + sext16(conv2_biases[oc_cnt]);
    wire  [15:0] conv2_out_wr_data = clamp16(conv2_shifted_val);

    wire         pool2_out_we = (state == S_POOL2);
    wire  [11:0] pool2_out_wr_addr = pool_ch_cnt*256 + pool_oh_cnt*16 + pool_ow_cnt;
    wire signed [DATA_W-1:0] pool2_pv00 = relu16(conv2_out_rd_data0);
    wire signed [DATA_W-1:0] pool2_pv01 = relu16(conv2_out_rd_data1);
    wire signed [DATA_W-1:0] pool2_pv10 = relu16(conv2_out_rd_data2);
    wire signed [DATA_W-1:0] pool2_pv11 = relu16(conv2_out_rd_data3);
    wire signed [DATA_W-1:0] pool2_pm1 = (pool2_pv00 > pool2_pv01) ? pool2_pv00 : pool2_pv01;
    wire signed [DATA_W-1:0] pool2_pm2 = (pool2_pv10 > pool2_pv11) ? pool2_pv10 : pool2_pv11;
    wire signed [DATA_W-1:0] pool2_pm  = (pool2_pm1 > pool2_pm2) ? pool2_pm1 : pool2_pm2;
    wire  [15:0] pool2_out_wr_data = pool2_pm;

    // Small on-chip memories kept as register arrays for direct synthesis
    reg signed [DATA_W-1:0] fc1_out   [0:FC1_OUT-1]; 
    reg signed [ACC_W-1:0]  fc2_out   [0:FC2_OUT-1];

    // ================================================================
    // Sequential Scheduling
    // ================================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            done <= 1'b0;
            class_out <= 8'd0;
            score_0 <= 32'd0;
            score_1 <= 32'd0;
            mac_acc <= 32'sd0;
            // Memory write control registers removed for direct combinational drives
        end else begin
            // Memory write enables driven combinationally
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
                        shifted = (mac_acc + sext16(padded_pixel) * sext8(conv1_weights[conv1_w_idx])) >>> 7;
                        shifted = shifted + sext16(conv1_biases[oc_cnt]);
                        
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

                S_POOL1: begin
                    // pool1_out is written combinationally driven by pool1_out_we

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

                S_CONV2: begin
                    if (kh_cnt > 0 || kw_cnt > 0 || ic_cnt > 0)
                        mac_acc <= mac_acc + sext16(padded_pool1) * sext8(conv2_weights[conv2_w_idx]);
                    else
                        mac_acc <= sext16(padded_pool1) * sext8(conv2_weights[conv2_w_idx]);

                    if (kw_cnt < 2)
                        kw_cnt <= kw_cnt + 1;
                    else if (kh_cnt < 2) begin
                        kh_cnt <= kh_cnt + 1; kw_cnt <= 0;
                    end else if (ic_cnt < 7) begin
                        ic_cnt <= ic_cnt + 1; kh_cnt <= 0; kw_cnt <= 0;
                    end else begin
                        shifted = (mac_acc + sext16(padded_pool1) * sext8(conv2_weights[conv2_w_idx])) >>> 7;
                        shifted = shifted + sext16(conv2_biases[oc_cnt]);
                        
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

                S_POOL2: begin
                    // pool2_out is written combinationally driven by pool2_out_we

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

                S_FC1: begin
                    if (fc_i_cnt > 0)
                        mac_acc <= mac_acc + sext16(pool2_out_rd_data) * sext8(fc1_rom_dout);

                    if (fc_i_cnt < 4096) begin
                        fc_i_cnt <= fc_i_cnt + 1;
                    end else begin
                        shifted = (mac_acc + sext16(pool2_out_rd_data) * sext8(fc1_rom_dout)) >>> 7;
                        shifted = shifted + sext16(fc1_biases[fc_n_cnt]);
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

                S_FC2: begin
                    if (fc_i_cnt > 0)
                        mac_acc <= mac_acc + sext16(fc1_out[fc_i_cnt-1]) * sext8(fc2_weights[fc_n_cnt*64 + (fc_i_cnt-1)]);

                    if (fc_i_cnt < 64) begin
                        fc_i_cnt <= fc_i_cnt + 1;
                    end else begin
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

                S_ARGMAX: begin
                    score_0 <= fc2_out[0];
                    score_1 <= fc2_out[1];
                    if (fc2_out[0] >= fc2_out[1])
                        class_out <= 8'd0;
                    else
                        class_out <= 8'd1;
                        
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

    // ================================================================
    // Memory Module Instantiations
    // ================================================================
    input_buf_mem input_buf_inst (
        .clk(clk),
        .wr_addr(input_buf_wr_addr),
        .wr_data(input_buf_wr_data),
        .wr_en(input_buf_we),
        .rd_addr(input_buf_rd_addr),
        .rd_data(input_buf_rd_data)
    );

    conv1_out_mem conv1_out_inst (
        .clk(clk),
        .wr_addr(conv1_out_wr_addr),
        .wr_data(conv1_out_wr_data),
        .wr_en(conv1_out_we),
        .rd_addr0(conv1_out_rd_addr0),
        .rd_data0(conv1_out_rd_data0),
        .rd_addr1(conv1_out_rd_addr1),
        .rd_data1(conv1_out_rd_data1),
        .rd_addr2(conv1_out_rd_addr2),
        .rd_data2(conv1_out_rd_data2),
        .rd_addr3(conv1_out_rd_addr3),
        .rd_data3(conv1_out_rd_data3)
    );

    pool1_out_mem pool1_out_inst (
        .clk(clk),
        .wr_addr(pool1_out_wr_addr),
        .wr_data(pool1_out_wr_data),
        .wr_en(pool1_out_we),
        .rd_addr(pool1_out_rd_addr),
        .rd_data(pool1_out_rd_data)
    );

    conv2_out_mem conv2_out_inst (
        .clk(clk),
        .wr_addr(conv2_out_wr_addr),
        .wr_data(conv2_out_wr_data),
        .wr_en(conv2_out_we),
        .rd_addr0(conv2_out_rd_addr0),
        .rd_data0(conv2_out_rd_data0),
        .rd_addr1(conv2_out_rd_addr1),
        .rd_data1(conv2_out_rd_data1),
        .rd_addr2(conv2_out_rd_addr2),
        .rd_data2(conv2_out_rd_data2),
        .rd_addr3(conv2_out_rd_addr3),
        .rd_data3(conv2_out_rd_data3)
    );

    pool2_out_mem pool2_out_inst (
        .clk(clk),
        .wr_addr(pool2_out_wr_addr),
        .wr_data(pool2_out_wr_data),
        .wr_en(pool2_out_we),
        .rd_addr(pool2_out_rd_addr),
        .rd_data(pool2_out_rd_data)
    );

    // synopsys translate_off
    // genus translate_off
    always @(posedge clk) begin
        if (state == S_CONV1 && ow_cnt == 0 && oh_cnt == 0 && oc_cnt == 0) begin
            $display("[DEBUG CONV1 STEP] kh=%0d, kw=%0d, ic=%0d: raddr=%0d, rdata=%h, padded=%h, w=%h, mac=%h", 
                     kh_cnt, kw_cnt, ic_cnt, input_buf_rd_addr, input_buf_rd_data, padded_pixel, conv1_weights[conv1_w_idx], mac_acc);
        end
        if (state == S_POOL1 && pool_ow_cnt == 0 && pool_oh_cnt == 0 && pool_ch_cnt == 0) begin
            $display("[DEBUG POOL1] rdata0=%h, rdata1=%h, rdata2=%h, rdata3=%h, pm=%h", 
                     conv1_out_rd_data0, conv1_out_rd_data1, conv1_out_rd_data2, conv1_out_rd_data3, pool1_out_wr_data);
        end
        if (state == S_CONV2 && kw_cnt == 2 && kh_cnt == 2 && ic_cnt == 7) begin
            $display("[DEBUG CONV2] ow=%0d, oh=%0d, oc=%0d: mac=%0d, shifted=%0d, wr_data=%0d", 
                     ow_cnt, oh_cnt, oc_cnt, mac_acc, conv2_shifted_val, conv2_out_wr_data);
        end
        if (state == S_POOL2 && pool_ow_cnt == 0 && pool_oh_cnt == 0 && pool_ch_cnt == 0) begin
            $display("[DEBUG POOL2] rdata0=%h, rdata1=%h, rdata2=%h, rdata3=%h, pm=%h", 
                     conv2_out_rd_data0, conv2_out_rd_data1, conv2_out_rd_data2, conv2_out_rd_data3, pool2_out_wr_data);
        end
        if (state == S_FC1 && fc_i_cnt == 1) begin
            $display("[DEBUG FC1] n=%0d: rdata=%h, rom=%h, mac=%0d", 
                     fc_n_cnt, pool2_out_rd_data, fc1_rom_dout, mac_acc);
        end
        if (state == S_FC2 && fc_i_cnt == 1) begin
            $display("[DEBUG FC2] n=%0d: fc1_out_0=%h, weight=%h, bias=%h, mac=%0d", 
                     fc_n_cnt, fc1_out[0], fc2_weights[fc_n_cnt*64], fc2_biases[fc_n_cnt], mac_acc);
        end
    end
    // genus translate_on
    // synopsys translate_on

endmodule
