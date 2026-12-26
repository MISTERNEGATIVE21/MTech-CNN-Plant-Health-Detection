//============================================================================
// ZedBoard (xc7z020clg484-1) Top-Level Wrapper for cnn_top_industrial
//
// * Clocking: 100 MHz GCLK (Y9) divided by 4 -> 25 MHz cnn_clk (closes half-cycle BRAM timing)
// * Pixel Loader: 115200-baud UART RX (2 little-endian bytes/pixel -> 12,288 pixels)
// * Start/Reset: BTNC (P16) triggers inference, BTNU (T18) active-high reset
// * Outputs:
//     LD0      (led_status)     : busy / heartbeat indicator
//     LD1..LD4 (led_result[3:0]): [0]=unhealthy, [1]=healthy, [2]=done_latched, [3]=rx_ready
//     LD5..LD8 (led_conf[3:0])  : 4-LED confidence bar graph (|score_0 - score_1|)
//     uart_tx                   : transmits 1 result byte (0x00=Healthy, 0x01=Unhealthy)
//============================================================================
`timescale 1ns / 1ps

module cnn_industrial_zedboard_top (
    input  wire       sys_clk,
    input  wire       btn_reset,
    input  wire       btn_start,
    input  wire       uart_rx,
    output reg        uart_tx,
    output wire [3:0] led_result,
    output wire [3:0] led_conf,
    output wire       led_status
);
    // ---------------------------------------------------------------
    // 100 MHz -> 25 MHz clock divider (2-bit counter MSB, closes negedge BRAM timing)
    // ---------------------------------------------------------------
    reg [1:0] clk_div = 2'b00;
    always @(posedge sys_clk) clk_div <= clk_div + 2'b01;
    wire cnn_clk = clk_div[1];

    // Active-high ZedBoard button -> synchronized active-low rst_n
    reg rst_s1 = 1'b0, rst_s2 = 1'b0;
    always @(posedge cnn_clk) begin
        rst_s1 <= ~btn_reset;
        rst_s2 <= rst_s1;
    end
    wire rst_n = rst_s2;

    // ---------------------------------------------------------------
    // Start button edge detect (synchronized)
    // ---------------------------------------------------------------
    reg bs1, bs2, bs3;
    always @(posedge cnn_clk or negedge rst_n) begin
        if (!rst_n) begin
            bs1 <= 1'b0; bs2 <= 1'b0; bs3 <= 1'b0;
        end else begin
            bs1 <= btn_start;
            bs2 <= bs1;
            bs3 <= bs2;
        end
    end
    wire btn_start_pulse = bs2 & ~bs3;

    // ---------------------------------------------------------------
    // Minimal 115200-baud UART RX (25 MHz / 115200 = 217 clocks/bit)
    // ---------------------------------------------------------------
    localparam integer CLKS_PER_BIT = 217;
    reg [1:0]  urx_sync;
    always @(posedge cnn_clk or negedge rst_n) begin
        if (!rst_n) urx_sync <= 2'b11;
        else        urx_sync <= {urx_sync[0], uart_rx};
    end
    wire rx_bit = urx_sync[1];

    reg [1:0]  rx_state;
    reg [8:0]  rx_clk_cnt;
    reg [2:0]  rx_bit_idx;
    reg [7:0]  rx_shift;
    reg        rx_valid;
    reg [7:0]  rx_byte;

    always @(posedge cnn_clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_state <= 2'd0; rx_clk_cnt <= 9'd0; rx_bit_idx <= 3'd0;
            rx_shift <= 8'd0; rx_valid <= 1'b0; rx_byte <= 8'd0;
        end else begin
            rx_valid <= 1'b0;
            case (rx_state)
                2'd0: if (!rx_bit) begin rx_clk_cnt <= 9'd0; rx_state <= 2'd1; end
                2'd1: if (rx_clk_cnt == (CLKS_PER_BIT/2)) begin
                          if (!rx_bit) begin rx_clk_cnt <= 9'd0; rx_bit_idx <= 3'd0; rx_state <= 2'd2; end
                          else rx_state <= 2'd0;
                      end else rx_clk_cnt <= rx_clk_cnt + 9'd1;
                2'd2: if (rx_clk_cnt == CLKS_PER_BIT-1) begin
                          rx_clk_cnt <= 9'd0;
                          rx_shift[rx_bit_idx] <= rx_bit;
                          if (rx_bit_idx == 3'd7) rx_state <= 2'd3;
                          else rx_bit_idx <= rx_bit_idx + 3'd1;
                      end else rx_clk_cnt <= rx_clk_cnt + 9'd1;
                2'd3: if (rx_clk_cnt == CLKS_PER_BIT-1) begin
                          rx_clk_cnt <= 9'd0;
                          rx_byte <= rx_shift;
                          rx_valid <= 1'b1;
                          rx_state <= 2'd0;
                      end else rx_clk_cnt <= rx_clk_cnt + 9'd1;
            endcase
        end
    end

    // Pack 2 UART bytes -> 16-bit signed pixel; auto-start after 12,288 pixels
    reg        half_sel;
    reg [7:0]  lo_byte;
    reg [13:0] pix_addr;
    reg signed [15:0] pix_data;
    reg        pix_we;
    reg        frame_ready;
    reg        auto_start;

    always @(posedge cnn_clk or negedge rst_n) begin
        if (!rst_n) begin
            half_sel <= 1'b0; lo_byte <= 8'd0; pix_addr <= 14'd0;
            pix_data <= 16'sd0; pix_we <= 1'b0; frame_ready <= 1'b0; auto_start <= 1'b0;
        end else begin
            pix_we <= 1'b0;
            auto_start <= 1'b0;
            if (rx_valid) begin
                if (!half_sel) begin
                    lo_byte  <= rx_byte;
                    half_sel <= 1'b1;
                end else begin
                    pix_data <= {rx_byte, lo_byte};
                    pix_we   <= 1'b1;
                    half_sel <= 1'b0;
                    if (pix_addr == 14'd12287) begin
                        pix_addr    <= 14'd0;
                        frame_ready <= 1'b1;
                        auto_start  <= 1'b1;
                    end else begin
                        pix_addr <= pix_addr + 14'd1;
                    end
                end
            end
        end
    end

    // ---------------------------------------------------------------
    // DUT instantiation (exact cnn_top_industrial core)
    // ---------------------------------------------------------------
    wire        cnn_done;
    wire [7:0]  cnn_class;
    wire [31:0] cnn_score0;
    wire [31:0] cnn_score1;
    wire        cnn_start = btn_start_pulse | auto_start;

    cnn_top_industrial u_dut (
        .clk           (cnn_clk),
        .rst_n         (rst_n),
        .start         (cnn_start),
        .done          (cnn_done),
        .class_out     (cnn_class),
        .score_0       (cnn_score0),
        .score_1       (cnn_score1),
        .pixel_addr_in (pix_addr),
        .pixel_data_in (pix_data),
        .pixel_we      (pix_we)
    );

    // ---------------------------------------------------------------
    // Latch result + UART TX result byte + LEDs
    // ---------------------------------------------------------------
    reg        done_lat;
    reg        busy_lat;
    reg [7:0]  cls_lat;
    reg [31:0] margin_lat;
    reg [24:0] hb_cnt;

    wire signed [31:0] diff_s = $signed(cnn_score0) - $signed(cnn_score1);
    wire [31:0]        abs_d  = diff_s[31] ? (~diff_s + 32'd1) : diff_s;

    // Simple 1-byte UART TX on done
    reg [3:0]  tx_idx;
    reg [8:0]  tx_clk_cnt;
    reg [9:0]  tx_frame;
    reg        tx_active;

    always @(posedge cnn_clk or negedge rst_n) begin
        if (!rst_n) begin
            done_lat <= 1'b0; busy_lat <= 1'b0; cls_lat <= 8'd0; margin_lat <= 32'd0;
            hb_cnt <= 25'd0; uart_tx <= 1'b1; tx_active <= 1'b0; tx_idx <= 4'd0; tx_clk_cnt <= 9'd0;
            tx_frame <= 10'h3FF;
        end else begin
            hb_cnt <= hb_cnt + 25'd1;
            if (cnn_start) busy_lat <= 1'b1;
            if (cnn_done) begin
                busy_lat   <= 1'b0;
                done_lat   <= 1'b1;
                cls_lat    <= cnn_class;
                margin_lat <= abs_d;
                tx_frame   <= {1'b1, cnn_class, 1'b0};
                tx_active  <= 1'b1;
                tx_idx     <= 4'd0;
                tx_clk_cnt <= 9'd0;
            end
            if (tx_active) begin
                uart_tx <= tx_frame[tx_idx];
                if (tx_clk_cnt == CLKS_PER_BIT-1) begin
                    tx_clk_cnt <= 9'd0;
                    if (tx_idx == 4'd9) begin
                        tx_active <= 1'b0;
                        uart_tx   <= 1'b1;
                    end else tx_idx <= tx_idx + 4'd1;
                end else tx_clk_cnt <= tx_clk_cnt + 9'd1;
            end
        end
    end

    assign led_status    = busy_lat ? hb_cnt[22] : hb_cnt[24];
    assign led_result[0] = done_lat & (cls_lat == 8'd1); // Unhealthy
    assign led_result[1] = done_lat & (cls_lat == 8'd0); // Healthy
    assign led_result[2] = done_lat;
    assign led_result[3] = frame_ready;

    assign led_conf[0] = done_lat & (margin_lat > 32'd64);
    assign led_conf[1] = done_lat & (margin_lat > 32'd256);
    assign led_conf[2] = done_lat & (margin_lat > 32'd1024);
    assign led_conf[3] = done_lat & (margin_lat > 32'd2048);
endmodule
