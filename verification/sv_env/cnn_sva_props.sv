//============================================================================
// cnn_sva_props.sv -- SystemVerilog Assertions + functional-coverage
//                     cover properties for the CNN Plant Health Accelerator.
//
// Compiled with: Verilator 5.032 (--assert --coverage) in this environment.
// The identical file can be bound into VCS / Xcelium / Questa with:
//     bind cnn_top_industrial cnn_sva_props u_sva_props();
// (upward hierarchical references resolve to the bound scope)
//
// Concurrent assertions (A01..A12) mirror the procedural checks in
// cnn_checker.sv so that both portable and SVA engines validate the DUT.
// Cover properties (c_*) add SVA-based functional coverage points that are
// recorded into coverage.dat (user coverage) alongside the portable bin
// collector in the testbench.
//============================================================================
`timescale 1ns / 1ps

module cnn_sva_props (
    input wire        clk,
    input wire        rst_n,
    input wire        start,
    input wire        done
);

    // DUT observations via upward XMR into parent scope

    wire [3:0]  state     = dut.state;
    wire [7:0]  class_out = dut.class_out;
    wire [31:0] score_0   = dut.score_0;
    wire [31:0] score_1   = dut.score_1;
    wire [31:0] mac_acc   = dut.mac_acc;
    wire [3:0]  oc_cnt    = dut.oc_cnt;
    wire [3:0]  ic_cnt    = dut.ic_cnt;
    wire [5:0]  oh_cnt    = dut.oh_cnt;
    wire [5:0]  ow_cnt    = dut.ow_cnt;
    wire [1:0]  kh_cnt    = dut.kh_cnt;
    wire [1:0]  kw_cnt    = dut.kw_cnt;
    wire [12:0] fc_i_cnt  = dut.fc_i_cnt;
    wire [5:0]  fc_n_cnt  = dut.fc_n_cnt;

    wire signed [15:0] conv1_out_wr_data = dut.conv1_out_wr_data;
    wire               conv1_out_we      = dut.conv1_out_we;
    wire signed [15:0] conv2_out_wr_data = dut.conv2_out_wr_data;
    wire               conv2_out_we      = dut.conv2_out_we;
    wire signed [15:0] pool1_out_wr_data = dut.pool1_out_wr_data;
    wire               pool1_out_we      = dut.pool1_out_we;
    wire signed [15:0] pool2_out_wr_data = dut.pool2_out_wr_data;
    wire               pool2_out_we      = dut.pool2_out_we;

    // ------------------------------------------------------------------
    // Assertions
    // ------------------------------------------------------------------
    // A01: while reset is asserted, FSM is in IDLE and done is deasserted
    property p_rst_idle;
      @(posedge clk) !rst_n |-> (state == 4'd0 && !done);
    endproperty
    A01_rst_idle: assert property (p_rst_idle) else $error("A01 reset state");

    // A02: done is a single-cycle pulse
    property p_done_pulse;
      @(posedge clk) $rose(done) |=> !done;
    endproperty
    A02_done_pulse: assert property (p_done_pulse) else $error("A02 done width");

    // A03: when done is high the FSM is back in IDLE
    property p_done_idle;
      @(posedge clk) done |-> (state == 4'd0);
    endproperty
    A03_done_idle: assert property (p_done_idle) else $error("A03 done state");

    // A04: S_CONV1 can only be entered from S_IDLE (start-while-busy can
    //      never restart the engine)
    property p_conv1_entry;
      @(posedge clk) $rose(state == 4'd1) |-> ($past(state) == 4'd0);
    endproperty
    A04_conv1_entry: assert property (p_conv1_entry) else $error("A04 conv1 entry");

    // A05: per-state counter bounds (compact form for the conv stages)
    property p_cnt_conv1;
      @(posedge clk) (state == 4'd1) |-> (oc_cnt < 8 && oh_cnt < 64 &&
                                          ow_cnt < 64 && kh_cnt < 3 &&
                                          kw_cnt < 3 && ic_cnt < 3);
    endproperty
    A05_cnt_conv1: assert property (p_cnt_conv1) else $error("A05 conv1 counters");

    property p_cnt_conv2;
      @(posedge clk) (state == 4'd3) |-> (oc_cnt < 16 && oh_cnt < 32 &&
                                          ow_cnt < 32 && ic_cnt < 8);
    endproperty
    A06_cnt_conv2: assert property (p_cnt_conv2) else $error("A06 conv2 counters");

    property p_cnt_fc1;
      @(posedge clk) (state == 4'd5) |-> (fc_i_cnt <= 4096 && fc_n_cnt < 64);
    endproperty
    A07_cnt_fc1: assert property (p_cnt_fc1) else
        $display("[SVA][A07 FAIL] state=%b fc_i_cnt=%0d fc_n_cnt=%0d mac_acc=%h",
                 state, fc_i_cnt, fc_n_cnt, mac_acc);

    // A08: no X on control state
    property p_no_x_state;
      @(posedge clk) (1'b1) |-> (!$isunknown(state) && !$isunknown(mac_acc));
    endproperty
    A08_no_x_state: assert property (p_no_x_state) else $error("A08 X on state");

    // A09: outputs valid and consistent at done
    property p_result_consistent;
      @(posedge clk) $rose(done) |-> (!$isunknown({score_0, score_1, class_out}) &&
                                      class_out <= 8'd1 &&
                                      class_out == (($signed(score_1) >
                                                     $signed(score_0)) ? 8'd1 : 8'd0));
    endproperty
    A09_result_consistent: assert property (p_result_consistent)
        else $error("A09 result consistency");

    // A10: latency is enforced exactly by checker check C03 (deterministic
    //      design); SVA ranged cycle delays are not portable, so no SVA form.

    // A11: memory write enable only in its owning state (four assertions)
    property p_we_conv1;
      @(posedge clk) conv1_out_we |-> state == 4'd1;
    endproperty
    A11a_we_conv1: assert property (p_we_conv1) else $error("A11 conv1 WE scope");

    property p_we_pool1;
      @(posedge clk) pool1_out_we |-> state == 4'd2;
    endproperty
    A11b_we_pool1: assert property (p_we_pool1) else $error("A11 pool1 WE scope");

    property p_we_conv2;
      @(posedge clk) conv2_out_we |-> state == 4'd3;
    endproperty
    A11c_we_conv2: assert property (p_we_conv2) else $error("A11 conv2 WE scope");

    property p_we_pool2;
      @(posedge clk) pool2_out_we |-> state == 4'd4;
    endproperty
    A11d_we_pool2: assert property (p_we_pool2) else $error("A11 pool2 WE scope");

    // A12: no X on conv1 write data when written
    property p_no_x_conv1_data;
      @(posedge clk) conv1_out_we |-> !$isunknown(conv1_out_wr_data);
    endproperty
    A12_no_x_write_data: assert property (p_no_x_conv1_data)
        else $error("A12 X on conv1 write data");

    // ------------------------------------------------------------------
    // Functional coverage (cover properties -> coverage.dat user coverage)
    // ------------------------------------------------------------------
    cover property (@(posedge clk) state == 4'd0);
    c_s_conv1:  cover property (@(posedge clk) state == 4'd1);
    c_s_pool1:  cover property (@(posedge clk) state == 4'd2);
    c_s_conv2:  cover property (@(posedge clk) state == 4'd3);
    c_s_pool2:  cover property (@(posedge clk) state == 4'd4);
    c_s_fc1:    cover property (@(posedge clk) state == 4'd5);
    c_s_fc2:    cover property (@(posedge clk) state == 4'd6);
    c_s_argmax: cover property (@(posedge clk) state == 4'd7);
    c_s_done:   cover property (@(posedge clk) state == 4'd8);

    c_done_pulse: cover property (@(posedge clk) $rose(done));
    c_class0: cover property (@(posedge clk) $rose(done) && class_out == 8'd0);
    c_class1: cover property (@(posedge clk) $rose(done) && class_out == 8'd1);

    c_start_busy: cover property (@(posedge clk) start && state != 4'd0);

    c_conv1_clamp_hi: cover property (@(posedge clk)
                        conv1_out_we && conv1_out_wr_data == 16'sd32767);
    c_conv1_clamp_lo: cover property (@(posedge clk)
                        conv1_out_we && conv1_out_wr_data == -16'sd32768);
    c_conv2_clamp_hi: cover property (@(posedge clk)
                        conv2_out_we && conv2_out_wr_data == 16'sd32767);
    c_conv2_clamp_lo: cover property (@(posedge clk)
                        conv2_out_we && conv2_out_wr_data == -16'sd32768);
    c_pool1_zero: cover property (@(posedge clk)
                        pool1_out_we && pool1_out_wr_data == 16'sd0);
    c_pool2_zero: cover property (@(posedge clk)
                        pool2_out_we && pool2_out_wr_data == 16'sd0);

    c_fc1_iend: cover property (@(posedge clk) state == 4'd5 && fc_i_cnt == 4096);
    c_fc1_nend: cover property (@(posedge clk) state == 4'd5 && fc_n_cnt == 63);
    c_oc1_end:  cover property (@(posedge clk) state == 4'd1 && oc_cnt == 4'd7);
    c_oc2_end:  cover property (@(posedge clk) state == 4'd3 && oc_cnt == 4'd15);

    c_mac_neg: cover property (@(posedge clk) state == 4'd1 && mac_acc[31]);
    c_mac_pos: cover property (@(posedge clk) state == 4'd1 && !mac_acc[31]);

endmodule
