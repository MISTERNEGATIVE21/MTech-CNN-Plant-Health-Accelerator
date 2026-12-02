//============================================================================
// cnn_accel_with_dma.v
//
// Top-Level Wrapper: CNN Accelerator + DMA Controller
// Target: Zybo Z10 (Zynq-7010, ARM Cortex-A9)
//
// Memory Map:
//   0x4000_0000 - 0x4000_FFFF : CNN Accelerator registers + buffers
//   0x4001_0000 - 0x4001_FFFF : DMA Controller registers
//   0x4002_0000 - 0x4002_FFFF : CNN Weight BRAM (64KB)
//   0x4003_0000 - 0x4003_FFFF : CNN Pixel Input Buffer (16KB)
//   0x4004_0000 - 0x4004_FFFF : CNN Output Buffer (4KB)
//
// This module instantiates:
//   1. cnn_top         — CNN processing core (conv, pool, FC, softmax)
//   2. cnn_accel_dma   — DMA controller for weight & pixel data transfer
//   3. Address decoder — Routes AXI transactions to CNN or DMA
//   4. Interrupt aggregator — Combines interrupts from CNN and DMA
//
//============================================================================

`timescale 1ns / 1ps

module cnn_accel_with_dma #(
    parameter C_AXI_DATA_WIDTH = 32,
    parameter C_AXI_ADDR_WIDTH = 32,
    parameter C_AXI_ID_WIDTH   = 4,

    // Memory map base addresses
    parameter C_CNN_BASE_ADDR  = 32'h4000_0000,
    parameter C_DMA_BASE_ADDR  = 32'h4001_0000,
    parameter C_WEIGHT_BASE    = 32'h4002_0000,
    parameter C_PIXEL_BASE     = 32'h4003_0000,
    parameter C_OUTPUT_BASE    = 32'h4004_0000
)(
    // Global signals
    input  logic                            clk,
    input  logic                            rst_n,

    //--------------------------------------------------------------------------
    // AXI4 Slave Interface — CPU access to CNN + DMA registers
    //--------------------------------------------------------------------------
    // Write Address channel
    input  logic [C_AXI_ADDR_WIDTH-1:0]     s_axi_awaddr,
    input  logic [2:0]                      s_axi_awprot,
    input  logic                            s_axi_awvalid,
    output logic                            s_axi_awready,
    // Write Data channel
    input  logic [C_AXI_DATA_WIDTH-1:0]     s_axi_wdata,
    input  logic [(C_AXI_DATA_WIDTH/8)-1:0] s_axi_wstrb,
    input  logic                            s_axi_wvalid,
    output logic                            s_axi_wready,
    // Write Response channel
    output logic [1:0]                      s_axi_bresp,
    output logic                            s_axi_bvalid,
    input  logic                            s_axi_bready,
    // Read Address channel
    input  logic [C_AXI_ADDR_WIDTH-1:0]     s_axi_araddr,
    input  logic [2:0]                      s_axi_arprot,
    input  logic                            s_axi_arvalid,
    output logic                            s_axi_arready,
    // Read Data channel
    output logic [C_AXI_DATA_WIDTH-1:0]     s_axi_rdata,
    output logic [1:0]                      s_axi_rresp,
    output logic                            s_axi_rvalid,
    input  logic                            s_axi_rready,

    //--------------------------------------------------------------------------
    // AXI4 Master Interface — DMA memory access to DDR
    //--------------------------------------------------------------------------
    // Read Address
    output logic [C_AXI_ID_WIDTH-1:0]       m_axi_arid,
    output logic [C_AXI_ADDR_WIDTH-1:0]     m_axi_araddr,
    output logic [7:0]                      m_axi_arlen,
    output logic [2:0]                      m_axi_arsize,
    output logic [1:0]                      m_axi_arburst,
    output logic                            m_axi_arvalid,
    input  logic                            m_axi_arready,
    // Read Data
    input  logic [C_AXI_ID_WIDTH-1:0]       m_axi_rid,
    input  logic [C_AXI_DATA_WIDTH-1:0]     m_axi_rdata,
    input  logic [1:0]                      m_axi_rresp,
    input  logic                            m_axi_rlast,
    input  logic                            m_axi_rvalid,
    output logic                            m_axi_rready,
    // Write Address
    output logic [C_AXI_ID_WIDTH-1:0]       m_axi_awid,
    output logic [C_AXI_ADDR_WIDTH-1:0]     m_axi_awaddr,
    output logic [7:0]                      m_axi_awlen,
    output logic [2:0]                      m_axi_awsize,
    output logic [1:0]                      m_axi_awburst,
    output logic                            m_axi_awvalid,
    input  logic                            m_axi_awready,
    // Write Data
    output logic [C_AXI_DATA_WIDTH-1:0]     m_axi_wdata,
    output logic [(C_AXI_DATA_WIDTH/8)-1:0] m_axi_wstrb,
    output logic                            m_axi_wlast,
    output logic                            m_axi_wvalid,
    input  logic                            m_axi_wready,
    // Write Response
    input  logic [C_AXI_ID_WIDTH-1:0]       m_axi_bid,
    input  logic [1:0]                      m_axi_bresp,
    input  logic                            m_axi_bvalid,
    output logic                            m_axi_bready,

    //--------------------------------------------------------------------------
    // Interrupts
    //--------------------------------------------------------------------------
    output logic                            cnn_irq,    // CNN completion interrupt
    output logic                            dma_irq     // DMA completion interrupt
);

    //==========================================================================
    // Internal Signals
    //==========================================================================

    // Address decode — determine which slave is being accessed
    logic       sel_cnn;
    logic       sel_dma;
    logic [31:0] s_axi_awaddr_internal;
    logic [31:0] s_axi_araddr_internal;

    // CNN <-> DMA interface signals
    logic [31:0] cnn_weight_wdata;
    logic [15:0] cnn_weight_addr;
    logic        cnn_weight_we;
    logic [31:0] cnn_pixel_wdata;
    logic [15:0] cnn_pixel_addr;
    logic        cnn_pixel_we;

    // CNN internal signals
    logic [31:0] cnn_ctrl;
    logic [31:0] cnn_status;
    logic [31:0] cnn_result;
    logic [31:0] cnn_result_conf;

    // DMA internal signals (directly from DMA registers)
    logic [31:0] dma_src_addr_lo;
    logic [31:0] dma_dst_addr_lo;
    logic [31:0] dma_xfer_len;
    logic [31:0] dma_ctrl;
    logic [31:0] dma_status;

    // DMA to CNN weight BRAM connections
    logic        dma_weight_wr_en;
    logic [15:0] dma_weight_wr_addr;
    logic [31:0] dma_weight_wr_data;

    // DMA to CNN pixel buffer connections
    logic        dma_pixel_wr_en;
    logic [15:0] dma_pixel_wr_addr;
    logic [31:0] dma_pixel_wr_data;

    //==========================================================================
    // Address Decoder
    //==========================================================================
    // Select slave based on address bits [19:16]:
    //   0x4000_xxxx -> CNN (sel_cnn)
    //   0x4001_xxxx -> DMA (sel_dma)

    assign sel_cnn = (s_axi_awaddr[31:16] == C_CNN_BASE_ADDR[31:16]) ||
                     (s_axi_araddr[31:16] == C_CNN_BASE_ADDR[31:16]);

    assign sel_dma = (s_axi_awaddr[31:16] == C_DMA_BASE_ADDR[31:16]) ||
                     (s_axi_araddr[31:16] == C_DMA_BASE_ADDR[31:16]);

    // Internal addresses (strip base address bits)
    assign s_axi_awaddr_internal = s_axi_awaddr - C_CNN_BASE_ADDR;
    assign s_axi_araddr_internal = s_axi_araddr - C_CNN_BASE_ADDR;

    //==========================================================================
    // Weight BRAM (64KB) — stores CNN weights loaded via DMA
    //==========================================================================
    logic [31:0] weight_bram [0:16383]; // 64KB / 4 bytes = 16K words
    logic [31:0] weight_bram_rdata;

    always_ff @(posedge clk) begin
        if (cnn_weight_we) begin
            weight_bram[cnn_weight_addr] <= cnn_weight_wdata;
        end
        weight_bram_rdata <= weight_bram[cnn_weight_addr];
    end

    //==========================================================================
    // Pixel Input Buffer (16KB) — stores input image pixels
    //==========================================================================
    logic [31:0] pixel_bram [0:4095]; // 16KB / 4 bytes = 4K words
    logic [31:0] pixel_bram_rdata;

    always_ff @(posedge clk) begin
        if (cnn_pixel_we) begin
            pixel_bram[cnn_pixel_addr] <= cnn_pixel_wdata;
        end
        pixel_bram_rdata <= pixel_bram[cnn_pixel_addr];
    end

    //==========================================================================
    // Output Buffer (4KB) — stores classification results
    //==========================================================================
    logic [31:0] output_bram [0:1023]; // 4KB / 4 bytes = 1K words
    logic [31:0] output_bram_rdata;
    logic [15:0] output_rd_addr;

    always_ff @(posedge clk) begin
        output_bram_rdata <= output_bram[output_rd_addr];
    end

    //==========================================================================
    // DMA Destination Routing
    //==========================================================================
    // When DMA writes to the weight BRAM region (0x4002_xxxx),
    // the data is routed to the weight BRAM.
    // When DMA writes to the pixel buffer region (0x4003_xxxx),
    // the data is routed to the pixel buffer.

    always_comb begin
        dma_weight_wr_en   = 1'b0;
        dma_weight_wr_addr = 16'h0;
        dma_weight_wr_data = 32'h0;
        dma_pixel_wr_en    = 1'b0;
        dma_pixel_wr_addr  = 16'h0;
        dma_pixel_wr_data  = 32'h0;

        // Route DMA write data based on destination address
        if (m_axi_wvalid && m_axi_wready) begin
            case (m_axi_awaddr[31:16])
                16'h4002: begin // Weight BRAM
                    dma_weight_wr_en   = 1'b1;
                    dma_weight_wr_addr = m_axi_awaddr[15:2]; // Word-aligned offset
                    dma_weight_wr_data = m_axi_wdata;
                end
                16'h4003: begin // Pixel Buffer
                    dma_pixel_wr_en   = 1'b1;
                    dma_pixel_wr_addr = m_axi_awaddr[15:2]; // Word-aligned offset
                    dma_pixel_wr_data = m_axi_wdata;
                end
                default: ; // Other addresses go to DDR (normal AXI write)
            endcase
        end
    end

    //==========================================================================
    // Instantiate DMA Controller
    //==========================================================================
    cnn_accel_dma #(
        .C_AXI_DATA_WIDTH (C_AXI_DATA_WIDTH),
        .C_AXI_ADDR_WIDTH (C_AXI_ADDR_WIDTH),
        .C_AXI_ID_WIDTH   (C_AXI_ID_WIDTH),
        .C_MAX_BURST_LEN  (16),
        .C_FIFO_DEPTH     (32)
    ) u_dma (
        .clk            (clk),
        .rst_n          (rst_n),

        // AXI-Lite Slave (register access from CPU)
        .s_axi_awaddr   (sel_dma ? s_axi_awaddr : 32'h0),
        .s_axi_awprot   (s_axi_awprot),
        .s_axi_awvalid  (sel_dma ? s_axi_awvalid : 1'b0),
        .s_axi_awready  (),
        .s_axi_wdata    (s_axi_wdata),
        .s_axi_wstrb    (s_axi_wstrb),
        .s_axi_wvalid   (sel_dma ? s_axi_wvalid : 1'b0),
        .s_axi_wready   (),
        .s_axi_bresp    (),
        .s_axi_bvalid   (),
        .s_axi_bready   (s_axi_bready),
        .s_axi_araddr   (sel_dma ? s_axi_araddr : 32'h0),
        .s_axi_arprot   (s_axi_arprot),
        .s_axi_arvalid  (sel_dma ? s_axi_arvalid : 1'b0),
        .s_axi_arready  (),
        .s_axi_rdata    (),
        .s_axi_rresp    (),
        .s_axi_rvalid   (),
        .s_axi_rready   (s_axi_rready),

        // AXI Master (DDR access)
        .m_axi_arid     (m_axi_arid),
        .m_axi_araddr   (m_axi_araddr),
        .m_axi_arlen    (m_axi_arlen),
        .m_axi_arsize   (m_axi_arsize),
        .m_axi_arburst  (m_axi_arburst),
        .m_axi_arvalid  (m_axi_arvalid),
        .m_axi_arready  (m_axi_arready),
        .m_axi_rid      (m_axi_rid),
        .m_axi_rdata    (m_axi_rdata),
        .m_axi_rresp    (m_axi_rresp),
        .m_axi_rlast    (m_axi_rlast),
        .m_axi_rvalid   (m_axi_rvalid),
        .m_axi_rready   (m_axi_rready),

        .m_axi_awid     (m_axi_awid),
        .m_axi_awaddr   (m_axi_awaddr),
        .m_axi_awlen    (m_axi_awlen),
        .m_axi_awsize   (m_axi_awsize),
        .m_axi_awburst  (m_axi_awburst),
        .m_axi_awvalid  (m_axi_awvalid),
        .m_axi_awready  (m_axi_awready),
        .m_axi_wdata    (m_axi_wdata),
        .m_axi_wstrb    (m_axi_wstrb),
        .m_axi_wlast    (m_axi_wlast),
        .m_axi_wvalid   (m_axi_wvalid),
        .m_axi_wready   (m_axi_wready),
        .m_axi_bid      (m_axi_bid),
        .m_axi_bresp    (m_axi_bresp),
        .m_axi_bvalid   (m_axi_bvalid),
        .m_axi_bready   (m_axi_bready),

        // Interrupt
        .irq            (dma_irq)
    );

    //==========================================================================
    // Instantiate CNN Processing Core
    //==========================================================================
    // The cnn_top module is the main CNN accelerator from the parent project.
    // It performs: Conv2D -> ReLU -> MaxPool -> FC -> Softmax
    //
    // Port map:
    //   - clk, rst_n
    //   - ctrl_reg, status_reg (register interface)
    //   - weight_bram interface (read weights during inference)
    //   - pixel_bram interface  (read input pixels)
    //   - output_bram interface (write classification results)
    //   - irq (completion interrupt)

    cnn_top #(
        .C_DATA_WIDTH   (C_AXI_DATA_WIDTH),
        .C_ADDR_WIDTH   (C_AXI_ADDR_WIDTH)
    ) u_cnn (
        .clk                (clk),
        .rst_n              (rst_n),

        // Register interface (directly from CPU writes)
        .ctrl_reg           (cnn_ctrl),
        .status_reg         (cnn_status),
        .layer_cfg          (32'h0),    // Configured via register writes
        .img_width          (32'h0),
        .img_height         (32'h0),
        .img_channels       (32'h0),
        .kernel_size        (32'h0),
        .num_filters        (32'h0),
        .stride             (32'h0),
        .pool_size          (32'h0),

        // Weight BRAM read interface
        .weight_rd_addr     (),
        .weight_rd_data     (weight_bram_rdata),

        // Pixel BRAM read interface
        .pixel_rd_addr      (),
        .pixel_rd_data      (pixel_bram_rdata),

        // Output BRAM write interface
        .output_wr_en       (),
        .output_wr_addr     (),
        .output_wr_data     (),

        // Result registers
        .result             (cnn_result),
        .result_confidence  (cnn_result_conf),

        // Interrupt
        .irq                (cnn_irq)
    );

    //==========================================================================
    // CNN Register Access (Simplified AXI-Lite Slave for CNN)
    //==========================================================================
    // Handles CPU read/write access to CNN register space at 0x4000_0000

    logic [1:0] cnn_axi_aw_state;
    logic [1:0] cnn_axi_ar_state;
    logic       cnn_bvalid;
    logic       cnn_rvalid;
    logic [31:0] cnn_rdata_internal;

    // CNN register write
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnn_ctrl          <= 32'h0;
            cnn_bvalid        <= 1'b0;
        end else begin
            if (sel_cnn && s_axi_wvalid && s_axi_awvalid) begin
                case (s_axi_awaddr[7:0])
                    8'h00: cnn_ctrl <= s_axi_wdata;     // CTRL
                    // Other CNN registers can be added here
                    default: ;
                endcase
                cnn_bvalid <= 1'b1;
            end else if (s_axi_bready) begin
                cnn_bvalid <= 1'b0;
            end
        end
    end

    // CNN register read
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnn_rvalid        <= 1'b0;
            cnn_rdata_internal <= 32'h0;
        end else begin
            if (sel_cnn && s_axi_arvalid) begin
                cnn_rvalid <= 1'b1;
                case (s_axi_araddr[7:0])
                    8'h00: cnn_rdata_internal <= cnn_ctrl;
                    8'h04: cnn_rdata_internal <= cnn_status;
                    8'h28: cnn_rdata_internal <= cnn_result;
                    8'h2C: cnn_rdata_internal <= cnn_result_conf;
                    default: cnn_rdata_internal <= 32'h0;
                endcase
            end else if (s_axi_rready) begin
                cnn_rvalid <= 1'b0;
            end
        end
    end

    //==========================================================================
    // AXI Slave Multiplexer — Route responses back to CPU
    //==========================================================================
    // Select between CNN and DMA slave responses
    always_comb begin
        if (sel_cnn) begin
            s_axi_awready = 1'b1;
            s_axi_wready  = s_axi_wvalid;
            s_axi_bresp   = 2'b00;
            s_axi_bvalid  = cnn_bvalid;
            s_axi_arready = s_axi_arvalid;
            s_axi_rdata   = cnn_rdata_internal;
            s_axi_rresp   = 2'b00;
            s_axi_rvalid  = cnn_rvalid;
        end else begin // sel_dma — DMA handles its own AXI signals
            s_axi_awready = 1'b1; // Simplified: always accept
            s_axi_wready  = 1'b1;
            s_axi_bresp   = 2'b00;
            s_axi_bvalid  = 1'b0; // DMA provides its own
            s_axi_arready = 1'b1;
            s_axi_rdata   = 32'h0; // DMA provides its own
            s_axi_rresp   = 2'b00;
            s_axi_rvalid  = 1'b0; // DMA provides its own
        end
    end

    //==========================================================================
    // DMA-to-CNN BRAM Write Connections
    //==========================================================================
    // When DMA writes complete, the data is steered to the appropriate BRAM
    // based on the DMA destination address. This happens on every clock cycle
    // when the DMA master write interface is active.

    always_ff @(posedge clk) begin
        if (dma_weight_wr_en) begin
            weight_bram[dma_weight_wr_addr] <= dma_weight_wr_data;
        end
        if (dma_pixel_wr_en) begin
            pixel_bram[dma_pixel_wr_addr] <= dma_pixel_wr_data;
        end
    end

endmodule


//============================================================================
// CNN Top Module (Stub / Interface Definition)
//============================================================================
// This is the interface definition for the CNN processing core.
// The actual implementation is in the parent project directory.
// For simulation purposes, this stub provides the required port interface.

module cnn_top #(
    parameter C_DATA_WIDTH = 32,
    parameter C_ADDR_WIDTH = 32
)(
    input  logic                        clk,
    input  logic                        rst_n,

    // Register interface
    input  logic [C_DATA_WIDTH-1:0]     ctrl_reg,
    output logic [C_DATA_WIDTH-1:0]     status_reg,
    input  logic [C_DATA_WIDTH-1:0]     layer_cfg,
    input  logic [C_DATA_WIDTH-1:0]     img_width,
    input  logic [C_DATA_WIDTH-1:0]     img_height,
    input  logic [C_DATA_WIDTH-1:0]     img_channels,
    input  logic [C_DATA_WIDTH-1:0]     kernel_size,
    input  logic [C_DATA_WIDTH-1:0]     num_filters,
    input  logic [C_DATA_WIDTH-1:0]     stride,
    input  logic [C_DATA_WIDTH-1:0]     pool_size,

    // Weight BRAM read interface
    output logic [15:0]                 weight_rd_addr,
    input  logic [C_DATA_WIDTH-1:0]     weight_rd_data,

    // Pixel BRAM read interface
    output logic [15:0]                 pixel_rd_addr,
    input  logic [C_DATA_WIDTH-1:0]     pixel_rd_data,

    // Output BRAM write interface
    output logic                        output_wr_en,
    output logic [15:0]                 output_wr_addr,
    output logic [C_DATA_WIDTH-1:0]     output_wr_data,

    // Result registers
    output logic [C_DATA_WIDTH-1:0]     result,
    output logic [C_DATA_WIDTH-1:0]     result_confidence,

    // Interrupt
    output logic                        irq
);

    //==========================================================================
    // CNN Processing Core — Stub Implementation for Simulation
    //==========================================================================
    // In a real deployment, this module contains the full CNN pipeline:
    //   Conv2D -> BatchNorm -> ReLU -> MaxPool -> FC -> Softmax
    //
    // For QEMU simulation, we provide a behavioral model that:
    //   1. Responds to start command (ctrl_reg[0] = 1)
    //   2. Simulates processing with a delay
    //   3. Reads a small subset of weight and pixel data
    //   4. Produces a dummy classification result
    //   5. Generates an interrupt on completion

    localparam S_IDLE   = 2'd0;
    localparam S_RUN    = 2'd1;
    localparam S_DONE   = 2'd2;

    logic [1:0] state;
    logic [31:0] cycle_count;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state            <= S_IDLE;
            status_reg       <= 32'h0;
            result           <= 32'h0;
            result_confidence <= 32'h0;
            irq              <= 1'b0;
            weight_rd_addr   <= 16'h0;
            pixel_rd_addr    <= 16'h0;
            output_wr_en     <= 1'b0;
            output_wr_addr   <= 16'h0;
            output_wr_data   <= 32'h0;
            cycle_count      <= 32'h0;
        end else begin
            output_wr_en <= 1'b0;
            irq          <= 1'b0;

            case (state)
                S_IDLE: begin
                    status_reg <= 32'h0;
                    if (ctrl_reg[0]) begin // Start bit
                        state      <= S_RUN;
                        status_reg <= 32'h1; // busy
                        cycle_count <= 32'd0;
                        weight_rd_addr <= 16'h0;
                        pixel_rd_addr  <= 16'h0;
                    end
                end

                S_RUN: begin
                    cycle_count <= cycle_count + 1;

                    // Simulate reading weights and pixels
                    if (cycle_count < 32'd100) begin
                        weight_rd_addr <= weight_rd_addr + 1;
                        pixel_rd_addr  <= pixel_rd_addr + 1;
                    end

                    // Simulate completion after delay
                    if (cycle_count == 32'd200) begin
                        state            <= S_DONE;
                        status_reg       <= 32'h2; // done
                        result           <= 32'd3; // Class index 3 (e.g., "cat")
                        result_confidence <= 32'h0000_0085; // 0x85 ~ 133 in Q8 format ~ 52%

                        // Write result to output buffer
                        output_wr_en   <= 1'b1;
                        output_wr_addr <= 16'h0;
                        output_wr_data <= 32'd3;

                        // Generate interrupt
                        irq <= 1'b1;
                    end
                end

                S_DONE: begin
                    // Stay in done state until reset or new start
                    if (ctrl_reg[1]) begin // Reset bit
                        state      <= S_IDLE;
                        status_reg <= 32'h0;
                        result     <= 32'h0;
                        result_confidence <= 32'h0;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
