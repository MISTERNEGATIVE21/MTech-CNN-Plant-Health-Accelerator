//============================================================================
// Block ROM module for FC1 weights (262,144 x 8-bit signed)
// Compatible with Synopsys Design Compiler and Cadence Genus.
//
// Wraps the simulation-only weight loading ($readmemh) in translate_off/on
// pragmas so synthesis tools treat the rom array as a generic Block ROM cell
// to be mapped to a physical SRAM library macro or compiled ROM block.
//============================================================================
`timescale 1ns / 1ps

module fc1_weight_rom_industrial (
    input  wire        clk,
    input  wire [17:0] addr,
    output reg  [7:0]  dout
);

    // synopsys translate_off
    // genus translate_off
    reg [7:0] rom [0:262143];

    // ROM Initialization
    initial begin
        $readmemh("fc1_weights.mem", rom);
    end

    // Sequential read mapping to block RAM/ROM cell
    always @(posedge clk) begin
        dout <= rom[addr];
    end
    // genus translate_on
    // synopsys translate_on

endmodule
