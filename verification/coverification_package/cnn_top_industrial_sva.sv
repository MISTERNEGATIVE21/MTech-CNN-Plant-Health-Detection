//============================================================================
// cnn_top_industrial_sva.sv
//
// Concurrent SystemVerilog Assertions checker for cnn_top_industrial.
// Uses a bind into the DUT scope so assertions can observe internal
// FSM/counters/datapath signals directly.
//
// Engine support:
//   - Verilator  : verilator --binary --assert ... (open-source run)
//   - VCS        : vcs -sverilog ...
//   - Questa     : vlog -sv ...
//   - Xcelium    : xrun -sv ...
//   - Icarus     : NOT supported (no concurrent assertions). The portable
//                  immediate-assertion equivalents live in
//                  tb_cnn_top_coverification.sv and run on Icarus instead.
//
// Assertion taxonomy:
//   a_*  = assert property (protocol / functional correctness)
//   c_*  = cover property  (SVA-level functional coverage -> coverage.dat)
//============================================================================
`timescale 1ns / 1ps

`ifndef CLK_PERIOD
 `define CLK_PERIOD 20
`endif

module cnn_top_industrial_sva (
    input                  clk,
    input                  rst_n,
    input                  start,
    input                  done,
    input [7:0]            class_out,
    input [31:0]           score_0,
    input [31:0]           score_1,
    input [13:0]           pixel_addr_in,
    input signed [15:0]    pixel_data_in,
    input                  pixel_we,
    // DUT-internal observation ports (connected via bind)
    input [3:0]            state,
    input [3:0]            oc_cnt,
    input [3:0]            ic_cnt,
    input [5:0]            oh_cnt,
    input [5:0]            ow_cnt,
    input [1:0]            kh_cnt,
    input [1:0]            kw_cnt,
    input [12:0]           fc_i_cnt,
    input [5:0]            fc_n_cnt,
    input [4:0]            pool_ch_cnt,
    input [4:0]            pool_oh_cnt,
    input [4:0]            pool_ow_cnt,
    input signed [31:0]    mac_acc,
    input signed [15:0]    padded_pixel,
    input signed [15:0]    padded_pool1
);

    localparam [3:0] S_IDLE   = 4'd0;
    localparam [3:0] S_CONV1  = 4'd1;
    localparam [3:0] S_POOL1  = 4'd2;
    localparam [3:0] S_CONV2  = 4'd3;
    localparam [3:0] S_POOL2  = 4'd4;
    localparam [3:0] S_FC1    = 4'd5;
    localparam [3:0] S_FC2    = 4'd6;
    localparam [3:0] S_ARGMAX = 4'd7;
    localparam [3:0] S_DONE   = 4'd8;

    // legal FSM arc decoder (0 = illegal)
    function fsm_legal; input [3:0] p; input [3:0] n; begin
        case (p)
            S_IDLE   : fsm_legal = (n == S_IDLE)   || (n == S_CONV1);
            S_CONV1  : fsm_legal = (n == S_CONV1)  || (n == S_POOL1);
            S_POOL1  : fsm_legal = (n == S_POOL1)  || (n == S_CONV2);
            S_CONV2  : fsm_legal = (n == S_CONV2)  || (n == S_POOL2);
            S_POOL2  : fsm_legal = (n == S_POOL2)  || (n == S_FC1);
            S_FC1    : fsm_legal = (n == S_FC1)    || (n == S_FC2);
            S_FC2    : fsm_legal = (n == S_FC2)    || (n == S_ARGMAX);
            S_ARGMAX : fsm_legal = (n == S_DONE);
            S_DONE   : fsm_legal = (n == S_IDLE);
            default  : fsm_legal = 1'b0;
        endcase
    end endfunction

    // signed conv-window coordinates (mirrors the RTL's signed pix_ih_expr
    // wires: unsigned counter arithmetic is first evaluated as 32-bit
    // bit patterns, then re-interpreted as signed on the integer return)
    function integer win_h; input [5:0] oh; input [1:0] kh;
        begin win_h = oh + kh - 1; end endfunction
    function integer win_w; input [5:0] ow; input [1:0] kw;
        begin win_w = ow + kw - 1; end endfunction

    // ------------------------------------------------------------------
    // Interface protocol assertions
    // ------------------------------------------------------------------
    property p_no_x_outputs;
        @(posedge clk) disable iff (!rst_n)
        !$isunknown({done, class_out, score_0, score_1});
    endproperty
    a_no_x_outputs: assert property (p_no_x_outputs)
        else $error("[SVA] A1: X/XZ on observable outputs");

    property p_done_pulse_1cyc;
        @(posedge clk) disable iff (!rst_n)
        done |=> !done;
    endproperty
    a_done_pulse_1cyc: assert property (p_done_pulse_1cyc)
        else $error("[SVA] A2a: done wider than one cycle");

    property p_done_in_idle;
        @(posedge clk) disable iff (!rst_n)
        done |-> (state == S_IDLE);
    endproperty
    a_done_in_idle: assert property (p_done_in_idle)
        else $error("[SVA] A2b: done observed while FSM not in S_IDLE");

    property p_start_accept_in_idle;
        @(posedge clk) disable iff (!rst_n)
        ($past(start) && $past(state) == S_IDLE) |-> (state == S_CONV1);
    endproperty
    a_start_accept_in_idle: assert property (p_start_accept_in_idle)
        else $error("[SVA] A6a: start accepted in S_IDLE did not launch S_CONV1");

    property p_busy_start_ignored;
        @(posedge clk) disable iff (!rst_n)
        ($past(start) && $past(state) != S_IDLE && $past(state) != S_DONE)
        |-> (state == $past(state));
    endproperty
    a_busy_start_ignored: assert property (p_busy_start_ignored)
        else $error("[SVA] A6b: start while busy disturbed the FSM");

    property p_pixel_we_idle_only;
        @(posedge clk) disable iff (!rst_n)
        pixel_we |-> (state == S_IDLE);
    endproperty
    a_pixel_we_idle_only: assert property (p_pixel_we_idle_only)
        else $error("[SVA] A12: pixel write while compute engine is busy");

    property p_pixel_payload_legal;
        @(posedge clk) disable iff (!rst_n)
        pixel_we |-> (pixel_addr_in <= 14'd12287) && !$isunknown(pixel_data_in);
    endproperty
    a_pixel_payload_legal: assert property (p_pixel_payload_legal)
        else $error("[SVA] A13: pixel write payload out of range or X");

    // ------------------------------------------------------------------
    // FSM / control assertions
    // ------------------------------------------------------------------
    property p_fsm_legal_arcs;
        @(posedge clk) disable iff (!rst_n)
        fsm_legal($past(state), state);
    endproperty
    a_fsm_legal_arcs: assert property (p_fsm_legal_arcs)
        else $error("[SVA] A5: illegal FSM transition %0d -> %0d", $past(state), state);

    property p_conv1_counters;
        @(posedge clk) disable iff (!rst_n)
        (state == S_CONV1) |-> (oc_cnt < 8 && oh_cnt < 64 && ow_cnt < 64 &&
                                ic_cnt < 3 && kh_cnt < 3 && kw_cnt < 3);
    endproperty
    a_conv1_counters: assert property (p_conv1_counters)
        else $error("[SVA] A7: CONV1 counter out of architectural range");

    property p_pool1_counters;
        @(posedge clk) disable iff (!rst_n)
        (state == S_POOL1) |-> (pool_ch_cnt < 8 && pool_oh_cnt < 32 && pool_ow_cnt < 32);
    endproperty
    a_pool1_counters: assert property (p_pool1_counters)
        else $error("[SVA] A7: POOL1 counter out of architectural range");

    property p_conv2_counters;
        @(posedge clk) disable iff (!rst_n)
        (state == S_CONV2) |-> (oc_cnt < 16 && oh_cnt < 32 && ow_cnt < 32 &&
                                ic_cnt < 8 && kh_cnt < 3 && kw_cnt < 3);
    endproperty
    a_conv2_counters: assert property (p_conv2_counters)
        else $error("[SVA] A7: CONV2 counter out of architectural range");

    property p_pool2_counters;
        @(posedge clk) disable iff (!rst_n)
        (state == S_POOL2) |-> (pool_ch_cnt < 16 && pool_oh_cnt < 16 && pool_ow_cnt < 16);
    endproperty
    a_pool2_counters: assert property (p_pool2_counters)
        else $error("[SVA] A7: POOL2 counter out of architectural range");

    property p_fc1_counters;
        @(posedge clk) disable iff (!rst_n)
        (state == S_FC1) |-> (fc_n_cnt < 64 && fc_i_cnt <= 4096);
    endproperty
    a_fc1_counters: assert property (p_fc1_counters)
        else $error("[SVA] A7: FC1 counter out of architectural range");

    property p_fc2_counters;
        @(posedge clk) disable iff (!rst_n)
        (state == S_FC2) |-> (fc_n_cnt < 2 && fc_i_cnt <= 64);
    endproperty
    a_fc2_counters: assert property (p_fc2_counters)
        else $error("[SVA] A7: FC2 counter out of architectural range");

    property p_mac_clean_layer_entry;
        @(posedge clk) disable iff (!rst_n)
        ((state == S_CONV2 && $past(state) == S_POOL1) ||
         (state == S_FC1   && $past(state) == S_POOL2) ||
         (state == S_FC2   && $past(state) == S_FC1))
        |-> (mac_acc == 32'sd0);
    endproperty
    a_mac_clean_layer_entry: assert property (p_mac_clean_layer_entry)
        else $error("[SVA] A11: MAC accumulator dirty on layer-entry arc");

    // ------------------------------------------------------------------
    // Datapath assertions
    // ------------------------------------------------------------------
    property p_conv1_padding_gate;
        @(posedge clk) disable iff (!rst_n)
        ((state == S_CONV1) &&
         ((win_h(oh_cnt, kh_cnt) < 0) || (win_h(oh_cnt, kh_cnt) > 63) ||
          (win_w(ow_cnt, kw_cnt) < 0) || (win_w(ow_cnt, kw_cnt) > 63)))
        |-> (padded_pixel == 16'sd0);
    endproperty
    a_conv1_padding_gate: assert property (p_conv1_padding_gate)
        else $error("[SVA] A8: CONV1 zero-padding gate leaked non-zero data");

    property p_conv2_padding_gate;
        @(posedge clk) disable iff (!rst_n)
        ((state == S_CONV2) &&
         ((win_h(oh_cnt, kh_cnt) < 0) || (win_h(oh_cnt, kh_cnt) > 31) ||
          (win_w(ow_cnt, kw_cnt) < 0) || (win_w(ow_cnt, kw_cnt) > 31)))
        |-> (padded_pool1 == 16'sd0);
    endproperty
    a_conv2_padding_gate: assert property (p_conv2_padding_gate)
        else $error("[SVA] A9: CONV2 zero-padding gate leaked non-zero data");

    property p_mac_no_x;
        @(posedge clk) disable iff (!rst_n)
        ((state == S_CONV1) || (state == S_CONV2) ||
         (state == S_FC1)   || (state == S_FC2))
        |-> (!$isunknown(mac_acc));
    endproperty
    a_mac_no_x: assert property (p_mac_no_x)
        else $error("[SVA] A10: MAC accumulator went X inside a MAC state");

    // NOTE on sampling: at the tick where $past(state)==S_ARGMAX, the CURRENT
    // class_out/score_0/score_1 are the just-recomputed values (all three were
    // updated by the same NBA at the ARGMAX->DONE edge). Comparing current vs
    // current keeps the triple consistent; mixing $past() scores with current
    // class_out would compare the PREVIOUS inference's scores by mistake.
    property p_argmax_consistency;
        @(posedge clk) disable iff (!rst_n)
        ($past(state) == S_ARGMAX) |->
        (class_out == (($signed(score_0) >= $signed(score_1)) ? 8'd0 : 8'd1));
    endproperty
    a_argmax_consistency: assert property (p_argmax_consistency)
        else $error("[SVA] A3: argmax class_out inconsistent with final scores (signed Q7.8 compare)");

    property p_outputs_hold;
        @(posedge clk) disable iff (!rst_n)
        (($past(state) != S_ARGMAX) && (state != S_ARGMAX))
        |-> (score_0 == $past(score_0)) && (score_1 == $past(score_1)) &&
            (class_out == $past(class_out));
    endproperty
    a_outputs_hold: assert property (p_outputs_hold)
        else $error("[SVA] A4: outputs glitched outside the ARGMAX recompute edge");

    // ------------------------------------------------------------------
    // SVA-level functional coverage (cover property -> coverage.dat)
    // ------------------------------------------------------------------
    property p_cov_done;
        @(posedge clk) disable iff (!rst_n) done;
    endproperty
    c_done: cover property (p_cov_done);

    property p_cov_argmax;
        @(posedge clk) disable iff (!rst_n) (state == S_ARGMAX);
    endproperty
    c_argmax_state: cover property (p_cov_argmax);

    property p_cov_busy_start;
        @(posedge clk) disable iff (!rst_n) (start && state != S_IDLE && state != S_DONE);
    endproperty
    c_busy_start: cover property (p_cov_busy_start);

    property p_cov_conv1_last_mac;
        @(posedge clk) disable iff (!rst_n)
        (state == S_CONV1 && oc_cnt == 7 && oh_cnt == 63 && ow_cnt == 63 &&
         ic_cnt == 2 && kh_cnt == 2 && kw_cnt == 2);
    endproperty
    c_conv1_last_mac: cover property (p_cov_conv1_last_mac);

    property p_cov_fc1_last_mac;
        @(posedge clk) disable iff (!rst_n)
        (state == S_FC1 && fc_n_cnt == 63 && fc_i_cnt == 4096);
    endproperty
    c_fc1_last_mac: cover property (p_cov_fc1_last_mac);

    property p_cov_class0;
        @(posedge clk) disable iff (!rst_n) ($past(state) == S_ARGMAX && class_out == 8'd0);
    endproperty
    c_class0_predicted: cover property (p_cov_class0);

    property p_cov_class1;
        @(posedge clk) disable iff (!rst_n) ($past(state) == S_ARGMAX && class_out == 8'd1);
    endproperty
    c_class1_predicted: cover property (p_cov_class1);

    property p_cov_argmax_tie;
        @(posedge clk) disable iff (!rst_n) ($past(state) == S_ARGMAX && score_0 == score_1);
    endproperty
    c_argmax_tie: cover property (p_cov_argmax_tie);

endmodule

// bind the checker into every instance of the DUT
bind cnn_top_industrial cnn_top_industrial_sva u_cnn_top_sva (
    .clk           (clk),
    .rst_n         (rst_n),
    .start         (start),
    .done          (done),
    .class_out     (class_out),
    .score_0       (score_0),
    .score_1       (score_1),
    .pixel_addr_in (pixel_addr_in),
    .pixel_data_in (pixel_data_in),
    .pixel_we      (pixel_we),
    .state         (state),
    .oc_cnt        (oc_cnt),
    .ic_cnt        (ic_cnt),
    .oh_cnt        (oh_cnt),
    .ow_cnt        (ow_cnt),
    .kh_cnt        (kh_cnt),
    .kw_cnt        (kw_cnt),
    .fc_i_cnt      (fc_i_cnt),
    .fc_n_cnt      (fc_n_cnt),
    .pool_ch_cnt   (pool_ch_cnt),
    .pool_oh_cnt   (pool_oh_cnt),
    .pool_ow_cnt   (pool_ow_cnt),
    .mac_acc       (mac_acc),
    .padded_pixel  (padded_pixel),
    .padded_pool1  (padded_pool1)
);
