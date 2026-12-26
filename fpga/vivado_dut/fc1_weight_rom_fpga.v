//============================================================================
// BRAM36-Inferable FC1 Weight ROM (262,144 x 8-bit) for Vivado FPGA flow
// No translate_off pragmas so Vivado initializes and packs 64 RAMB36E1 blocks.
//============================================================================
`timescale 1ns / 1ps

module fc1_weight_rom_industrial (
    input  wire        clk,
    input  wire [17:0] addr,
    output reg  [7:0]  dout
);
    (* rom_style = "block" *) reg [7:0] rom [0:262143];

    initial begin
        $readmemh("fc1_weights.mem", rom);
    end

    always @(posedge clk) begin
        dout <= rom[addr];
    end
endmodule
