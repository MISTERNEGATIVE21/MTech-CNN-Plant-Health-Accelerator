//============================================================================
// Block ROM module for FC1 weights (262,144 x 8-bit signed)
// Declared as a separate module accessed sequentially through a single port
// to allow synthesis tools to infer Block ROM (rather than individual flip-flops).
//============================================================================
`timescale 1ns / 1ps

module fc1_weight_rom (
    input  wire        clk,
    input  wire [17:0] addr,
    output reg  [7:0]  dout
);

    reg [7:0] rom [0:262143];

    // Load weights at startup from hex file
    // The hex file path is relative to Yosys run directory (usually verilog/mem)
    initial begin
        $readmemh("fc1_weights.mem", rom);
    end

    // Sequential read mapping to block RAM/ROM cell
    always @(posedge clk) begin
        dout <= rom[addr];
    end

endmodule
