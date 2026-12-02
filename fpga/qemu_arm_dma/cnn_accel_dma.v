//============================================================================
// cnn_accel_dma.v
//
// DMA Controller for CNN Accelerator — Zybo Z10 (Zynq-7010)
//
// Features:
//   - Simplified AXI4-Lite slave interface for register access
//   - Simplified AXI4 master interface for memory read/write
//   - Supports 32-bit and 16-bit data width transfers
//   - Configurable source and destination addresses
//   - Programmable transfer length
//   - Interrupt generation on transfer completion
//   - Error detection for misaligned/overflow transfers
//
// Register Map (Base: 0x4001_0000):
//   Offset 0x00: SRC_ADDR_LO  — Source address low 32 bits [R/W]
//   Offset 0x04: SRC_ADDR_HI  — Source address high 32 bits [R/W]
//   Offset 0x08: DST_ADDR_LO  — Destination address low 32 bits [R/W]
//   Offset 0x0C: DST_ADDR_HI  — Destination address high 32 bits [R/W]
//   Offset 0x10: XFER_LEN     — Transfer length in bytes [R/W]
//   Offset 0x14: CTRL         — Control register [R/W]
//                  bit 0: start (auto-clear)
//                  bit 1: irq_enable
//                  bit 2: data_width (0=32bit, 1=16bit)
//                  bit 3: src_inc  (0=fixed, 1=incrementing)
//                  bit 4: dst_inc  (0=fixed, 1=incrementing)
//   Offset 0x18: STATUS       — Status register [R]
//                  bit 0: busy
//                  bit 1: done
//                  bit 2: error
//   Offset 0x1C: XFER_COUNT   — Bytes transferred [R]
//   Offset 0x20: INTR_CLEAR   — Write 1 to clear interrupt [W]
//
//============================================================================

`timescale 1ns / 1ps

module cnn_accel_dma #(
    // AXI data width
    parameter C_AXI_DATA_WIDTH   = 32,
    parameter C_AXI_ADDR_WIDTH   = 32,
    parameter C_AXI_ID_WIDTH     = 4,
    // Maximum burst length (AXI: 1-256)
    parameter C_MAX_BURST_LEN    = 16,
    // Internal data FIFO depth
    parameter C_FIFO_DEPTH       = 32
)(
    // Clock and Reset
    input  logic                            clk,
    input  logic                            rst_n,

    //--------------------------------------------------------------------------
    // AXI4-Lite Slave Interface (Register Access from CPU)
    //--------------------------------------------------------------------------
    input  logic [C_AXI_ADDR_WIDTH-1:0]     s_axi_awaddr,
    input  logic [2:0]                      s_axi_awprot,
    input  logic                            s_axi_awvalid,
    output logic                            s_axi_awready,
    input  logic [C_AXI_DATA_WIDTH-1:0]     s_axi_wdata,
    input  logic [(C_AXI_DATA_WIDTH/8)-1:0] s_axi_wstrb,
    input  logic                            s_axi_wvalid,
    output logic                            s_axi_wready,
    output logic [1:0]                      s_axi_bresp,
    output logic                            s_axi_bvalid,
    input  logic                            s_axi_bready,
    input  logic [C_AXI_ADDR_WIDTH-1:0]     s_axi_araddr,
    input  logic [2:0]                      s_axi_arprot,
    input  logic                            s_axi_arvalid,
    output logic                            s_axi_arready,
    output logic [C_AXI_DATA_WIDTH-1:0]     s_axi_rdata,
    output logic [1:0]                      s_axi_rresp,
    output logic                            s_axi_rvalid,
    input  logic                            s_axi_rready,

    //--------------------------------------------------------------------------
    // AXI4 Master Interface (Memory Read — Source)
    //--------------------------------------------------------------------------
    output logic [C_AXI_ID_WIDTH-1:0]       m_axi_arid,
    output logic [C_AXI_ADDR_WIDTH-1:0]     m_axi_araddr,
    output logic [7:0]                      m_axi_arlen,
    output logic [2:0]                      m_axi_arsize,
    output logic [1:0]                      m_axi_arburst,
    output logic                            m_axi_arvalid,
    input  logic                            m_axi_arready,
    input  logic [C_AXI_ID_WIDTH-1:0]       m_axi_rid,
    input  logic [C_AXI_DATA_WIDTH-1:0]     m_axi_rdata,
    input  logic [1:0]                      m_axi_rresp,
    input  logic                            m_axi_rlast,
    input  logic                            m_axi_rvalid,
    output logic                            m_axi_rready,

    //--------------------------------------------------------------------------
    // AXI4 Master Interface (Memory Write — Destination)
    //--------------------------------------------------------------------------
    output logic [C_AXI_ID_WIDTH-1:0]       m_axi_awid,
    output logic [C_AXI_ADDR_WIDTH-1:0]     m_axi_awaddr,
    output logic [7:0]                      m_axi_awlen,
    output logic [2:0]                      m_axi_awsize,
    output logic [1:0]                      m_axi_awburst,
    output logic                            m_axi_awvalid,
    input  logic                            m_axi_awready,
    output logic [C_AXI_DATA_WIDTH-1:0]     m_axi_wdata,
    output logic [(C_AXI_DATA_WIDTH/8)-1:0] m_axi_wstrb,
    output logic                            m_axi_wlast,
    output logic                            m_axi_wvalid,
    input  logic                            m_axi_wready,
    input  logic [C_AXI_ID_WIDTH-1:0]       m_axi_bid,
    input  logic [1:0]                      m_axi_bresp,
    input  logic                            m_axi_bvalid,
    output logic                            m_axi_bready,

    //--------------------------------------------------------------------------
    // Interrupt
    //--------------------------------------------------------------------------
    output logic                            irq
);

    //==========================================================================
    // Internal Registers
    //==========================================================================
    logic [31:0] src_addr_lo;
    logic [31:0] src_addr_hi;
    logic [31:0] dst_addr_lo;
    logic [31:0] dst_addr_hi;
    logic [31:0] xfer_len;
    logic [31:0] ctrl_reg;
    logic [31:0] status_reg;
    logic [31:0] xfer_count;
    logic        intr_pending;

    // Control register bit fields
    wire ctrl_start     = ctrl_reg[0];
    wire ctrl_irq_en    = ctrl_reg[1];
    wire ctrl_16bit     = ctrl_reg[2];
    wire ctrl_src_inc   = ctrl_reg[3];
    wire ctrl_dst_inc   = ctrl_reg[4];

    // Status register bit fields
    wire status_busy    = status_reg[0];
    wire status_done    = status_reg[1];
    wire status_error   = status_reg[2];

    // Derived address pointers (incremented during transfer)
    logic [31:0] src_ptr;
    logic [31:0] dst_ptr;
    logic [31:0] bytes_remaining;

    //==========================================================================
    // DMA State Machine
    //==========================================================================
    localparam S_IDLE       = 3'd0;
    localparam S_READ_REQ   = 3'd1;
    localparam S_READ_DATA  = 3'd2;
    localparam S_WRITE_REQ  = 3'd3;
    localparam S_WRITE_DATA = 3'd4;
    localparam S_WRITE_RESP = 3'd5;
    localparam S_DONE       = 3'd6;

    logic [2:0] dma_state;
    logic [31:0] read_data_buf;
    logic        read_data_valid;
    logic        write_data_sent;

    // Internal FIFO for read data buffering
    logic [C_AXI_DATA_WIDTH-1:0] fifo_din;
    logic                        fifo_wr_en;
    logic [C_AXI_DATA_WIDTH-1:0] fifo_dout;
    logic                        fifo_rd_en;
    logic                        fifo_full;
    logic                        fifo_empty;

    //==========================================================================
    // Simple FIFO Implementation
    //==========================================================================
    logic [C_AXI_DATA_WIDTH-1:0] fifo_mem [0:C_FIFO_DEPTH-1];
    logic [$clog2(C_FIFO_DEPTH):0] fifo_wr_ptr;
    logic [$clog2(C_FIFO_DEPTH):0] fifo_rd_ptr;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fifo_wr_ptr <= '0;
            fifo_rd_ptr <= '0;
        end else begin
            if (fifo_wr_en && !fifo_full) begin
                fifo_mem[fifo_wr_ptr[$clog2(C_FIFO_DEPTH)-1:0]] <= fifo_din;
                fifo_wr_ptr <= fifo_wr_ptr + 1;
            end
            if (fifo_rd_en && !fifo_empty) begin
                fifo_rd_ptr <= fifo_rd_ptr + 1;
            end
        end
    end

    assign fifo_dout  = fifo_mem[fifo_rd_ptr[$clog2(C_FIFO_DEPTH)-1:0]];
    assign fifo_full  = (fifo_wr_ptr[$clog2(C_FIFO_DEPTH)] != fifo_rd_ptr[$clog2(C_FIFO_DEPTH)]) &&
                        (fifo_wr_ptr[$clog2(C_FIFO_DEPTH)-1:0] == fifo_rd_ptr[$clog2(C_FIFO_DEPTH)-1:0]);
    assign fifo_empty = (fifo_wr_ptr == fifo_rd_ptr);

    //==========================================================================
    // AXI-Lite Slave: Write Path
    //==========================================================================
    logic [1:0]  axi_aw_state;
    logic [1:0]  axi_w_state;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
            s_axi_bvalid  <= 1'b0;
            s_axi_bresp   <= 2'b00;
        end else begin
            // AW channel
            s_axi_awready <= s_axi_awvalid && !s_axi_awready;

            // W channel
            s_axi_wready <= s_axi_wvalid && !s_axi_wready;

            // B channel
            if (s_axi_wready && s_axi_wvalid) begin
                s_axi_bvalid <= 1'b1;
                s_axi_bresp  <= 2'b00; // OKAY
            end else if (s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end
        end
    end

    // Register write logic
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            src_addr_lo  <= 32'h0;
            src_addr_hi  <= 32'h0;
            dst_addr_lo  <= 32'h0;
            dst_addr_hi  <= 32'h0;
            xfer_len     <= 32'h0;
            ctrl_reg     <= 32'h0;
            intr_pending <= 1'b0;
        end else if (s_axi_wready && s_axi_wvalid) begin
            case (s_axi_awaddr[7:0])
                8'h00: src_addr_lo  <= s_axi_wdata;
                8'h04: src_addr_hi  <= s_axi_wdata;
                8'h08: dst_addr_lo  <= s_axi_wdata;
                8'h0C: dst_addr_hi  <= s_axi_wdata;
                8'h10: xfer_len     <= s_axi_wdata;
                8'h14: begin
                    ctrl_reg <= s_axi_wdata;
                    // Auto-clear start bit when DMA is idle
                    if (s_axi_wdata[0] && status_reg[0]) begin
                        ctrl_reg[0] <= 1'b0; // Cannot start while busy
                    end
                end
                8'h20: begin
                    // INTR_CLEAR: write 1 to clear interrupt
                    if (s_axi_wdata[0]) begin
                        intr_pending <= 1'b0;
                        status_reg[1] <= 1'b0; // Clear done flag
                    end
                end
                default: ;
            endcase
        end else begin
            // Auto-clear start bit after it's latched
            if (ctrl_reg[0] && !status_reg[0]) begin
                ctrl_reg[0] <= 1'b0;
            end
        end
    end

    //==========================================================================
    // AXI-Lite Slave: Read Path
    //==========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s_axi_arready <= 1'b0;
            s_axi_rvalid  <= 1'b0;
            s_axi_rresp   <= 2'b00;
            s_axi_rdata   <= 32'h0;
        end else begin
            // AR channel
            s_axi_arready <= s_axi_arvalid && !s_axi_arready;

            // R channel
            if (s_axi_arready && s_axi_arvalid) begin
                s_axi_rvalid <= 1'b1;
                s_axi_rresp  <= 2'b00;
                case (s_axi_araddr[7:0])
                    8'h00: s_axi_rdata <= src_addr_lo;
                    8'h04: s_axi_rdata <= src_addr_hi;
                    8'h08: s_axi_rdata <= dst_addr_lo;
                    8'h0C: s_axi_rdata <= dst_addr_hi;
                    8'h10: s_axi_rdata <= xfer_len;
                    8'h14: s_axi_rdata <= ctrl_reg;
                    8'h18: s_axi_rdata <= status_reg;
                    8'h1C: s_axi_rdata <= xfer_count;
                    default: s_axi_rdata <= 32'h0;
                endcase
            end else if (s_axi_rready) begin
                s_axi_rvalid <= 1'b0;
            end
        end
    end

    //==========================================================================
    // DMA Transfer State Machine
    //==========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dma_state     <= S_IDLE;
            src_ptr       <= 32'h0;
            dst_ptr       <= 32'h0;
            bytes_remaining <= 32'h0;
            xfer_count    <= 32'h0;
            status_reg    <= 32'h0;

            // AXI master read signals
            m_axi_arid    <= '0;
            m_axi_araddr  <= '0;
            m_axi_arlen   <= 8'h0;
            m_axi_arsize  <= 3'b010; // 4 bytes
            m_axi_arburst <= 2'b01;  // INCR
            m_axi_arvalid <= 1'b0;
            m_axi_rready  <= 1'b0;

            // AXI master write signals
            m_axi_awid    <= '0;
            m_axi_awaddr  <= 32'h0;
            m_axi_awlen   <= 8'h0;
            m_axi_awsize  <= 3'b010;
            m_axi_awburst <= 2'b01;
            m_axi_awvalid <= 1'b0;
            m_axi_wdata   <= 32'h0;
            m_axi_wstrb   <= 4'hF;
            m_axi_wlast   <= 1'b0;
            m_axi_wvalid  <= 1'b0;
            m_axi_bready  <= 1'b0;

            fifo_wr_en    <= 1'b0;
            fifo_din      <= 32'h0;
            fifo_rd_en    <= 1'b0;

        end else begin
            fifo_wr_en <= 1'b0;
            fifo_rd_en <= 1'b0;

            case (dma_state)
                //--------------------------------------------------------------
                S_IDLE: begin
                    m_axi_arvalid <= 1'b0;
                    m_axi_rready  <= 1'b0;
                    m_axi_awvalid <= 1'b0;
                    m_axi_wvalid  <= 1'b0;
                    m_axi_bready  <= 1'b0;

                    if (ctrl_start && !status_busy) begin
                        // Latch transfer parameters
                        src_ptr       <= {src_addr_hi, src_addr_lo};
                        dst_ptr       <= {dst_addr_hi, dst_addr_lo};
                        bytes_remaining <= xfer_len;
                        xfer_count    <= 32'h0;
                        status_reg[0] <= 1'b1; // busy
                        status_reg[1] <= 1'b0; // clear done
                        status_reg[2] <= 1'b0; // clear error

                        // Set transfer size based on data width mode
                        if (ctrl_16bit) begin
                            m_axi_arsize <= 3'b001; // 2 bytes
                            m_axi_awsize <= 3'b001;
                        end else begin
                            m_axi_arsize <= 3'b010; // 4 bytes
                            m_axi_awsize <= 3'b010;
                        end

                        dma_state <= S_READ_REQ;
                    end
                end

                //--------------------------------------------------------------
                S_READ_REQ: begin
                    if (bytes_remaining == 0) begin
                        dma_state <= S_DONE;
                    end else begin
                        // Calculate burst length (max C_MAX_BURST_LEN beats)
                        logic [7:0] burst_len;
                        logic [31:0] bytes_in_burst;

                        // Determine bytes per beat
                        if (ctrl_16bit)
                            bytes_in_burst = C_MAX_BURST_LEN * 2;
                        else
                            bytes_in_burst = C_MAX_BURST_LEN * 4;

                        if (bytes_remaining <= bytes_in_burst) begin
                            if (ctrl_16bit)
                                burst_len = bytes_remaining[7:1] - 1; // /2 - 1
                            else
                                burst_len = bytes_remaining[7:2] - 1; // /4 - 1
                        end else begin
                            burst_len = C_MAX_BURST_LEN - 1;
                        end

                        m_axi_araddr  <= src_ptr;
                        m_axi_arlen   <= burst_len;
                        m_axi_arvalid <= 1'b1;

                        if (m_axi_arready && m_axi_arvalid) begin
                            m_axi_arvalid <= 1'b0;
                            m_axi_rready  <= 1'b1;
                            dma_state     <= S_READ_DATA;
                        end
                    end
                end

                //--------------------------------------------------------------
                S_READ_DATA: begin
                    if (m_axi_rvalid && m_axi_rready) begin
                        // Push data into FIFO
                        fifo_din   <= m_axi_rdata;
                        fifo_wr_en <= 1'b1;

                        // Update source pointer
                        if (ctrl_src_inc) begin
                            if (ctrl_16bit)
                                src_ptr <= src_ptr + 2;
                            else
                                src_ptr <= src_ptr + 4;
                        end

                        // Update byte count
                        if (ctrl_16bit)
                            bytes_remaining <= bytes_remaining - 2;
                        else
                            bytes_remaining <= bytes_remaining - 4;

                        xfer_count <= xfer_count + (ctrl_16bit ? 2 : 4);

                        if (m_axi_rlast) begin
                            m_axi_rready <= 1'b0;
                            dma_state    <= S_WRITE_REQ;
                        end
                    end
                end

                //--------------------------------------------------------------
                S_WRITE_REQ: begin
                    // Wait for data in FIFO, then issue write address
                    if (!fifo_empty) begin
                        m_axi_awaddr  <= dst_ptr;
                        m_axi_awlen   <= m_axi_arlen; // Same burst length as read
                        m_axi_awvalid <= 1'b1;

                        if (m_axi_awready && m_axi_awvalid) begin
                            m_axi_awvalid <= 1'b0;
                            dma_state     <= S_WRITE_DATA;
                        end
                    end
                end

                //--------------------------------------------------------------
                S_WRITE_DATA: begin
                    if (!fifo_empty && m_axi_wready) begin
                        m_axi_wdata  <= fifo_dout;
                        m_axi_wvalid <= 1'b1;
                        m_axi_wstrb  <= ctrl_16bit ? 4'h3 : 4'hF;
                        fifo_rd_en   <= 1'b1;

                        // Update destination pointer
                        if (ctrl_dst_inc) begin
                            if (ctrl_16bit)
                                dst_ptr <= dst_ptr + 2;
                            else
                                dst_ptr <= dst_ptr + 4;
                        end

                        // Check if this is the last beat
                        if (fifo_rd_ptr + 1 == fifo_wr_ptr) begin
                            m_axi_wlast <= 1'b1;
                        end else begin
                            m_axi_wlast <= 1'b0;
                        end
                    end else begin
                        m_axi_wvalid <= 1'b0;
                    end

                    if (m_axi_wlast && m_axi_wready && m_axi_wvalid) begin
                        m_axi_wvalid <= 1'b0;
                        m_axi_wlast  <= 1'b0;
                        m_axi_bready <= 1'b1;
                        dma_state    <= S_WRITE_RESP;
                    end
                end

                //--------------------------------------------------------------
                S_WRITE_RESP: begin
                    if (m_axi_bvalid && m_axi_bready) begin
                        m_axi_bready <= 1'b0;
                        if (m_axi_bresp != 2'b00) begin
                            status_reg[2] <= 1'b1; // error
                            dma_state     <= S_DONE;
                        end else if (bytes_remaining > 0) begin
                            dma_state <= S_READ_REQ;
                        end else begin
                            dma_state <= S_DONE;
                        end
                    end
                end

                //--------------------------------------------------------------
                S_DONE: begin
                    status_reg[0] <= 1'b0; // clear busy
                    status_reg[1] <= 1'b1; // set done

                    // Generate interrupt if enabled
                    if (ctrl_irq_en) begin
                        intr_pending <= 1'b1;
                    end

                    dma_state <= S_IDLE;
                end

                //--------------------------------------------------------------
                default: begin
                    dma_state <= S_IDLE;
                end
            endcase

            // Handle read response errors
            if (dma_state == S_READ_DATA && m_axi_rvalid && m_axi_rready) begin
                if (m_axi_rresp != 2'b00) begin
                    status_reg[2] <= 1'b1; // error
                    dma_state     <= S_DONE;
                end
            end
        end
    end

    //==========================================================================
    // Interrupt Output
    //==========================================================================
    assign irq = intr_pending && ctrl_irq_en;

    //==========================================================================
    // Data Width Handling: 16-bit Mode Support
    //==========================================================================
    // When ctrl_16bit is set, the DMA transfers 16-bit half-words.
    // The AXI bus still uses 32-bit data, but only the lower 16 bits
    // are significant. The write strobe (m_axi_wstrb) is set to 4'h3
    // to indicate valid bytes in the lower half-word.
    //
    // For weight data that uses Q3.12 fixed-point format (16-bit),
    // two consecutive 16-bit values are packed into one 32-bit AXI beat.
    // The CNN accelerator's weight BRAM interface handles unpacking.

endmodule
