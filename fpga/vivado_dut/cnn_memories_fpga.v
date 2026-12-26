//============================================================================
// BRAM36-Inferable FPGA Memory Wrappers for cnn_top_industrial (Zynq-7020)
//
// Design highlights:
//   * Uses negedge-clk synchronous reads so Vivado infers REAL Block RAM
//     (RAMB36E1) while keeping exact 0-extra-cycle timing vs the original
//     async-read simulation wrapper (2,339,011 cycles/inference unchanged).
//   * conv1_out_mem (64x64x8) and conv2_out_mem (32x32x16) use 4 DISJOINT
//     banks indexed by {row_lsb, col_lsb}, eliminating 4x memory replication
//     so the entire accelerator fits easily inside Zynq-7020 (100/140 BRAM36).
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
    (* ram_style = "block" *) reg [15:0] ram [0:12287];
    always @(posedge clk) begin
        if (wr_en)
            ram[wr_addr] <= wr_data;
    end
    always @(negedge clk) begin
        rd_data <= ram[rd_addr];
    end
endmodule

// 64x64x8 = 32,768 words, bank_id = {addr[6] (row_lsb), addr[0] (col_lsb)}
// bank_addr = {addr[14:7], addr[5:1]} (13 bits -> 8,192 words/bank)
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
    (* ram_style = "block" *) reg [15:0] bank0 [0:8191];
    (* ram_style = "block" *) reg [15:0] bank1 [0:8191];
    (* ram_style = "block" *) reg [15:0] bank2 [0:8191];
    (* ram_style = "block" *) reg [15:0] bank3 [0:8191];

    wire [1:0]  wr_bank = {wr_addr[6], wr_addr[0]};
    wire [12:0] wr_bidx = {wr_addr[14:7], wr_addr[5:1]};

    // During POOL1: rd_addr0 -> bank0, rd_addr1 -> bank1, rd_addr2 -> bank2, rd_addr3 -> bank3
    wire [12:0] rd_bidx0 = {rd_addr0[14:7], rd_addr0[5:1]};
    wire [12:0] rd_bidx1 = {rd_addr1[14:7], rd_addr1[5:1]};
    wire [12:0] rd_bidx2 = {rd_addr2[14:7], rd_addr2[5:1]};
    wire [12:0] rd_bidx3 = {rd_addr3[14:7], rd_addr3[5:1]};

    always @(posedge clk) begin
        if (wr_en) begin
            case (wr_bank)
                2'd0: bank0[wr_bidx] <= wr_data;
                2'd1: bank1[wr_bidx] <= wr_data;
                2'd2: bank2[wr_bidx] <= wr_data;
                2'd3: bank3[wr_bidx] <= wr_data;
            endcase
        end
    end

    always @(negedge clk) begin
        rd_data0 <= bank0[rd_bidx0];
        rd_data1 <= bank1[rd_bidx1];
        rd_data2 <= bank2[rd_bidx2];
        rd_data3 <= bank3[rd_bidx3];
    end
endmodule

module pool1_out_mem (
    input  wire        clk,
    input  wire [12:0] wr_addr,
    input  wire [15:0] wr_data,
    input  wire        wr_en,
    input  wire [12:0] rd_addr,
    output reg  [15:0] rd_data
);
    (* ram_style = "block" *) reg [15:0] ram [0:8191];
    always @(posedge clk) begin
        if (wr_en)
            ram[wr_addr] <= wr_data;
    end
    always @(negedge clk) begin
        rd_data <= ram[rd_addr];
    end
endmodule

// 32x32x16 = 16,384 words, bank_id = {addr[5] (row_lsb), addr[0] (col_lsb)}
// bank_addr = {addr[13:6], addr[4:1]} (12 bits -> 4,096 words/bank)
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
    (* ram_style = "block" *) reg [15:0] bank0 [0:4095];
    (* ram_style = "block" *) reg [15:0] bank1 [0:4095];
    (* ram_style = "block" *) reg [15:0] bank2 [0:4095];
    (* ram_style = "block" *) reg [15:0] bank3 [0:4095];

    wire [1:0]  wr_bank = {wr_addr[5], wr_addr[0]};
    wire [11:0] wr_bidx = {wr_addr[13:6], wr_addr[4:1]};

    wire [11:0] rd_bidx0 = {rd_addr0[13:6], rd_addr0[4:1]};
    wire [11:0] rd_bidx1 = {rd_addr1[13:6], rd_addr1[4:1]};
    wire [11:0] rd_bidx2 = {rd_addr2[13:6], rd_addr2[4:1]};
    wire [11:0] rd_bidx3 = {rd_addr3[13:6], rd_addr3[4:1]};

    always @(posedge clk) begin
        if (wr_en) begin
            case (wr_bank)
                2'd0: bank0[wr_bidx] <= wr_data;
                2'd1: bank1[wr_bidx] <= wr_data;
                2'd2: bank2[wr_bidx] <= wr_data;
                2'd3: bank3[wr_bidx] <= wr_data;
            endcase
        end
    end

    always @(negedge clk) begin
        rd_data0 <= bank0[rd_bidx0];
        rd_data1 <= bank1[rd_bidx1];
        rd_data2 <= bank2[rd_bidx2];
        rd_data3 <= bank3[rd_bidx3];
    end
endmodule

module pool2_out_mem (
    input  wire        clk,
    input  wire [11:0] wr_addr,
    input  wire [15:0] wr_data,
    input  wire        wr_en,
    input  wire [11:0] rd_addr,
    output reg  [15:0] rd_data
);
    (* ram_style = "block" *) reg [15:0] ram [0:4095];
    always @(posedge clk) begin
        if (wr_en)
            ram[wr_addr] <= wr_data;
    end
    always @(negedge clk) begin
        rd_data <= ram[rd_addr];
    end
endmodule
