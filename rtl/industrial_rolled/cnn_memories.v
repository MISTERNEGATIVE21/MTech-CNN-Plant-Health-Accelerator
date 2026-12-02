//============================================================================
// Memory Wrapper Modules for CNN Plant Health Detector Accelerator
// Designed for remote synthesis with Cadence Genus and Synopsys DC.
//
// These wrapper modules encapsulate the large memory arrays so that they
// can be blackboxed during logic synthesis (preventing gate explosion of
// millions of registers and multi-port multiplexers) while remaining
// fully functional during cycle-accurate simulations.
//============================================================================
`timescale 1ns / 1ps

module input_buf_mem (
    input  wire        clk,
    input  wire [13:0] wr_addr,
    input  wire [15:0] wr_data,
    input  wire        wr_en,
    input  wire [13:0] rd_addr,
    output reg  [15:0] rd_data
);
    // synopsys translate_off
    // genus translate_off
    reg [15:0] ram [0:12287];
    always @(posedge clk) begin
        if (wr_en)
            ram[wr_addr] <= wr_data;
    end
    always @(*) begin
        rd_data = ram[rd_addr];
    end
    // genus translate_on
    // synopsys translate_on
endmodule


module conv1_out_mem (
    input  wire        clk,
    input  wire [14:0] wr_addr,
    input  wire [15:0] wr_data,
    input  wire        wr_en,
    input  wire [14:0] rd_addr0,
    output reg  [15:0] rd_data0,
    input  wire [14:0] rd_addr1,
    output reg  [15:0] rd_data1,
    input  wire [14:0] rd_addr2,
    output reg  [15:0] rd_data2,
    input  wire [14:0] rd_addr3,
    output reg  [15:0] rd_data3
);
    // synopsys translate_off
    // genus translate_off
    reg [15:0] ram [0:32767];
    always @(posedge clk) begin
        if (wr_en)
            ram[wr_addr] <= wr_data;
    end
    always @(*) begin
        rd_data0 = ram[rd_addr0];
        rd_data1 = ram[rd_addr1];
        rd_data2 = ram[rd_addr2];
        rd_data3 = ram[rd_addr3];
    end
    // genus translate_on
    // synopsys translate_on
endmodule


module pool1_out_mem (
    input  wire        clk,
    input  wire [12:0] wr_addr,
    input  wire [15:0] wr_data,
    input  wire        wr_en,
    input  wire [12:0] rd_addr,
    output reg  [15:0] rd_data
);
    // synopsys translate_off
    // genus translate_off
    reg [15:0] ram [0:8191];
    always @(posedge clk) begin
        if (wr_en)
            ram[wr_addr] <= wr_data;
    end
    always @(*) begin
        rd_data = ram[rd_addr];
    end
    // genus translate_on
    // synopsys translate_on
endmodule


module conv2_out_mem (
    input  wire        clk,
    input  wire [13:0] wr_addr,
    input  wire [15:0] wr_data,
    input  wire        wr_en,
    input  wire [13:0] rd_addr0,
    output reg  [15:0] rd_data0,
    input  wire [13:0] rd_addr1,
    output reg  [15:0] rd_data1,
    input  wire [13:0] rd_addr2,
    output reg  [15:0] rd_data2,
    input  wire [13:0] rd_addr3,
    output reg  [15:0] rd_data3
);
    // synopsys translate_off
    // genus translate_off
    reg [15:0] ram [0:16383];
    always @(posedge clk) begin
        if (wr_en)
            ram[wr_addr] <= wr_data;
    end
    always @(*) begin
        rd_data0 = ram[rd_addr0];
        rd_data1 = ram[rd_addr1];
        rd_data2 = ram[rd_addr2];
        rd_data3 = ram[rd_addr3];
    end
    // genus translate_on
    // synopsys translate_on
endmodule


module pool2_out_mem (
    input  wire        clk,
    input  wire [11:0] wr_addr,
    input  wire [15:0] wr_data,
    input  wire        wr_en,
    input  wire [11:0] rd_addr,
    output reg  [15:0] rd_data
);
    // synopsys translate_off
    // genus translate_off
    reg [15:0] ram [0:4095];
    always @(posedge clk) begin
        if (wr_en)
            ram[wr_addr] <= wr_data;
    end
    always @(*) begin
        rd_data = ram[rd_addr];
    end
    // genus translate_on
    // synopsys translate_on
endmodule
