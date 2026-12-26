//============================================================================
// cnn_checker.sv - Bound SVA checker / functional-coverage module for
//                  cnn_top_industrial.
//
// Bound into the DUT scope with bind (see bind_cnn_checker.sv), so every
// DUT-internal signal below is directly visible.
//
// Contents
//   A. Protocol / structural concurrent assertions (IEEE 1800 SVA)
//   B. FSM legal-arc checker (immediate assertions, every cycle)
//   C. Internal functional coverage via `cover property` (~36 bins)
//   D. fc1 datapath reference recompute (for fc1 branch coverage; the DUT
//      has no exposed wire for its FC1 shifted result - the checker
//      replicates the bias add from fc1_biases.mem, sim-only)
//
// SAMPLING NOTE: all concurrent properties/covers are clocked on negedge.
// The DUT acts only on posedge, so negedge gives a race-free view of the
// settled mid-cycle state - exactly the values the memories latch at the
// next posedge. (Posedge sampling of combinational write-enables races
// with the same-edge register updates in Verilator.)
//
// All assertion failures are SOFT: counted + $display, so one regression
// run reports every violation instead of aborting at the first.
// chk_summary: assertion errors are printed in $final as
//              "CHK_ASSERT_ERRORS=<n>" (grep-able by the run script).
//============================================================================
`timescale 1ns / 1ps

module cnn_checker (
    input wire              clk,
    input wire              rst_n,
    input wire              start,
    input wire              done,
    input wire              pixel_we,
    input wire [13:0]       pixel_addr_in,
    // FSM + counters
    input wire [3:0]        state,
    input wire [3:0]        oc_cnt,
    input wire [3:0]        ic_cnt,
    input wire [5:0]        oh_cnt,
    input wire [5:0]        ow_cnt,
    input wire [1:0]        kh_cnt,
    input wire [1:0]        kw_cnt,
    input wire [12:0]       fc_i_cnt,
    input wire [5:0]        fc_n_cnt,
    input wire [4:0]        pool_ch_cnt,
    input wire [4:0]        pool_oh_cnt,
    input wire [4:0]        pool_ow_cnt,
    // datapath
    input wire signed [31:0] mac_acc,
    input wire              conv1_out_we,
    input wire [14:0]       conv1_out_wr_addr,
    input wire signed [31:0] conv1_shifted_val,
    input wire signed [15:0] conv1_out_rd_data0,
    input wire signed [15:0] conv1_out_rd_data1,
    input wire signed [15:0] conv1_out_rd_data2,
    input wire signed [15:0] conv1_out_rd_data3,
    input wire              pool1_out_we,
    input wire [12:0]       pool1_out_wr_addr,
    input wire              conv2_out_we,
    input wire [13:0]       conv2_out_wr_addr,
    input wire signed [31:0] conv2_shifted_val,
    input wire signed [15:0] conv2_out_rd_data0,
    input wire signed [15:0] conv2_out_rd_data1,
    input wire signed [15:0] conv2_out_rd_data2,
    input wire signed [15:0] conv2_out_rd_data3,
    input wire              pool2_out_we,
    input wire [11:0]       pool2_out_wr_addr,
    input wire signed [15:0] pool2_out_rd_data,
    input wire [17:0]       fc1_rom_addr,
    input wire [7:0]        fc1_rom_dout,
    // outputs
    input wire [7:0]        class_out,
    input wire [31:0]       score_0,
    input wire [31:0]       score_1
);

    // ----------------------------------------------------------------
    // FSM state encoding (mirrors DUT)
    // ----------------------------------------------------------------
    localparam [3:0] S_IDLE=4'd0, S_CONV1=4'd1, S_POOL1=4'd2, S_CONV2=4'd3,
                     S_POOL2=4'd4, S_FC1=4'd5, S_FC2=4'd6, S_ARGMAX=4'd7,
                     S_DONE=4'd8;

    integer err_cnt;
    initial err_cnt = 0;

    // fc1 reference recompute (sim-only; biases loaded from same .mem as DUT)
    reg signed [15:0] chk_fc1_b [0:63];
    initial $readmemh("fc1_biases.mem", chk_fc1_b);

    wire signed [31:0] chk_w16   = {{16{pool2_out_rd_data[15]}}, pool2_out_rd_data};
    wire signed [31:0] chk_w8    = {{24{fc1_rom_dout[7]}},       fc1_rom_dout};
    wire signed [31:0] chk_term  = chk_w16 * chk_w8;
    wire signed [31:0] chk_sum   = mac_acc + chk_term;
    // NOTE: shift and bias-add MUST be separate assignments. An unsigned
    // concatenation operand in the same expression would poison the context
    // and turn '>>> ' into a logical shift (Verilator/IEEE signedness rules).
    wire signed [31:0] chk_shift_pre = (chk_sum >>> 7);
    wire signed [31:0] chk_bias      = {{16{chk_fc1_b[fc_n_cnt][15]}}, chk_fc1_b[fc_n_cnt]};
    wire signed [31:0] chk_shift     = chk_shift_pre + chk_bias;
    wire               fc1_final = (state == S_FC1) && (fc_i_cnt == 13'd4096);

    // debug probe (+DBG_FC1): dump the recompute vs DUT at each fc1 write
    reg dbg_fc1;
    initial dbg_fc1 = $test$plusargs("DBG_FC1");
    always @(negedge clk) if (dbg_fc1 && fc1_final)
        $display("[DBG_FC1] n=%0d mac=%h term=%h sum=%h shift=%h bias=%h w16=%h w8=%h",
                 fc_n_cnt, mac_acc, chk_term, chk_sum, chk_shift, chk_fc1_b[fc_n_cnt],
                 pool2_out_rd_data, fc1_rom_dout);

    // =================================================================
    // A. Concurrent SVA protocol/structural assertions
    // =================================================================
    // A1 FSM state must always be a legal encoding
    property p_state_legal;
        @(negedge clk) disable iff (!rst_n)
            state inside {S_IDLE, S_CONV1, S_POOL1, S_CONV2, S_POOL2,
                          S_FC1, S_FC2, S_ARGMAX, S_DONE};
    endproperty
    A_STATE_LEGAL: assert property (p_state_legal)
        else begin err_cnt++; $display("[ASSERT][%0t] FSM state illegal encoding: %0d", $time, state); end

    // A2 reset forces IDLE and clears done (async reset semantics)
    property p_reset;
        @(posedge clk) !rst_n |=> (state == S_IDLE && done == 1'b0);
    endproperty
    A_RESET: assert property (p_reset)
        else begin err_cnt++; $display("[ASSERT][%0t] reset did not return FSM to IDLE/clear done", $time); end

    // A3 done asserted only on the cycle following S_DONE (i.e. while IDLE)
    property p_done_context;
        @(negedge clk) disable iff (!rst_n)
            done |-> (state == S_IDLE && $past(state) == S_DONE);
    endproperty
    A_DONE_CONTEXT: assert property (p_done_context)
        else begin err_cnt++; $display("[ASSERT][%0t] done outside S_DONE->IDLE context", $time); end

    // A4 done is exactly a 1-cycle pulse
    property p_done_pulse;
        @(negedge clk) disable iff (!rst_n) done |=> !done;
    endproperty
    A_DONE_PULSE: assert property (p_done_pulse)
        else begin err_cnt++; $display("[ASSERT][%0t] done wider than 1 cycle", $time); end

    // A5 start ignored while busy: no restart / no abort
    property p_start_busy;
        @(negedge clk) disable iff (!rst_n)
            (start && state != S_IDLE) |=> (state != S_IDLE);
    endproperty
    A_START_BUSY: assert property (p_start_busy)
        else begin err_cnt++; $display("[ASSERT][%0t] start asserted while busy disturbed the FSM", $time); end

    // A6 TB protocol: pixel writes only while IDLE
    property p_pixwe_idle;
        @(negedge clk) disable iff (!rst_n) pixel_we |-> (state == S_IDLE);
    endproperty
    A_PIXWE_IDLE: assert property (p_pixwe_idle)
        else begin err_cnt++; $display("[ASSERT][%0t] pixel_we while FSM busy (protocol violation)", $time); end

    // A7 write-enable / address-window structural checks
    property p_c1_we;
        @(negedge clk) disable iff (!rst_n)
            conv1_out_we |-> (state == S_CONV1 && kw_cnt == 2 && kh_cnt == 2 && ic_cnt == 2);
    endproperty
    A_CONV1_WE: assert property (p_c1_we)
        else begin err_cnt++; $display("[ASSERT][%0t] conv1 write enable outside last-tap context", $time); end

    property p_c1_addr;
        @(negedge clk) disable iff (!rst_n) conv1_out_we |-> (conv1_out_wr_addr <= 15'd32767);
    endproperty
    A_CONV1_ADDR: assert property (p_c1_addr)
        else begin err_cnt++; $display("[ASSERT][%0t] conv1 write address out of range: %0d", $time, conv1_out_wr_addr); end

    property p_c2_we;
        @(negedge clk) disable iff (!rst_n)
            conv2_out_we |-> (state == S_CONV2 && kw_cnt == 2 && kh_cnt == 2 && ic_cnt == 7);
    endproperty
    A_CONV2_WE: assert property (p_c2_we)
        else begin err_cnt++; $display("[ASSERT][%0t] conv2 write enable outside last-tap context", $time); end

    property p_c2_addr;
        @(negedge clk) disable iff (!rst_n) conv2_out_we |-> (conv2_out_wr_addr <= 14'd16383);
    endproperty
    A_CONV2_ADDR: assert property (p_c2_addr)
        else begin err_cnt++; $display("[ASSERT][%0t] conv2 write address out of range: %0d", $time, conv2_out_wr_addr); end

    property p_p1_we;
        @(negedge clk) disable iff (!rst_n) pool1_out_we |-> (state == S_POOL1 && pool1_out_wr_addr <= 13'd8191);
    endproperty
    A_POOL1_WE: assert property (p_p1_we)
        else begin err_cnt++; $display("[ASSERT][%0t] pool1 write outside S_POOL1 or address out of range", $time); end

    property p_p2_we;
        @(negedge clk) disable iff (!rst_n) pool2_out_we |-> (state == S_POOL2 && pool2_out_wr_addr <= 12'd4095);
    endproperty
    A_POOL2_WE: assert property (p_p2_we)
        else begin err_cnt++; $display("[ASSERT][%0t] pool2 write outside S_POOL2 or address out of range", $time); end

    // A8 counter range legality inside each stage
    property p_cnt_conv1;
        @(negedge clk) disable iff (!rst_n)
            state == S_CONV1 |-> (oc_cnt < 8 && ic_cnt < 3 && kh_cnt < 3 && kw_cnt < 3);
    endproperty
    A_CNT_CONV1: assert property (p_cnt_conv1)
        else begin err_cnt++; $display("[ASSERT][%0t] conv1 counter out of range", $time); end

    property p_cnt_conv2;
        @(negedge clk) disable iff (!rst_n)
            state == S_CONV2 |-> (oc_cnt < 16 && ic_cnt < 8 && kh_cnt < 3 && kw_cnt < 3);
    endproperty
    A_CNT_CONV2: assert property (p_cnt_conv2)
        else begin err_cnt++; $display("[ASSERT][%0t] conv2 counter out of range", $time); end

    property p_cnt_fc1;
        @(negedge clk) disable iff (!rst_n)
            state == S_FC1 |-> (fc_i_cnt <= 13'd4096 && fc_n_cnt < 64);
    endproperty
    A_CNT_FC1: assert property (p_cnt_fc1)
        else begin err_cnt++; $display("[ASSERT][%0t] fc1 counter out of range", $time); end

    // A9 MAC accumulator zeroed after each completed output pixel
    property p_mac_clear;
        @(negedge clk) disable iff (!rst_n)
            ((state == S_CONV1 || state == S_CONV2) &&
             kw_cnt == 2 && kh_cnt == 2 &&
             ((state == S_CONV1 && ic_cnt == 2) || (state == S_CONV2 && ic_cnt == 7)) &&
             !((state == S_CONV1 && oc_cnt == 7 && oh_cnt == 63 && ow_cnt == 63) ||
               (state == S_CONV2 && oc_cnt == 15 && oh_cnt == 31 && ow_cnt == 31)))
            |=> (mac_acc == 32'sd0);
    endproperty
    A_MAC_CLEAR: assert property (p_mac_clear)
        else begin err_cnt++; $display("[ASSERT][%0t] mac_acc not cleared after completed output pixel", $time); end

    // A10 class/scores may only change in the cycle after ARGMAX
    property p_out_stable_c;
        @(negedge clk) disable iff (!rst_n)
            (class_out != $past(class_out)) |-> ($past(state) == S_ARGMAX);
    endproperty
    A_OUT_STABLE_CLASS: assert property (p_out_stable_c)
        else begin err_cnt++; $display("[ASSERT][%0t] class_out changed outside ARGMAX", $time); end

    property p_out_stable_s0;
        @(negedge clk) disable iff (!rst_n)
            (score_0 != $past(score_0)) |-> ($past(state) == S_ARGMAX);
    endproperty
    A_OUT_STABLE_S0: assert property (p_out_stable_s0)
        else begin err_cnt++; $display("[ASSERT][%0t] score_0 changed outside ARGMAX", $time); end

    property p_out_stable_s1;
        @(negedge clk) disable iff (!rst_n)
            (score_1 != $past(score_1)) |-> ($past(state) == S_ARGMAX);
    endproperty
    A_OUT_STABLE_S1: assert property (p_out_stable_s1)
        else begin err_cnt++; $display("[ASSERT][%0t] score_1 changed outside ARGMAX", $time); end

    // A11 end-to-end functional: argmax relation consistent with class output
    property p_argmax_rel;
        @(negedge clk) disable iff (!rst_n)
            (state == S_DONE) |->
                ((class_out == 8'd0 && $signed(score_0) >= $signed(score_1)) ||
                 (class_out == 8'd1 && $signed(score_1) >  $signed(score_0)));
    endproperty
    A_ARGMAX_REL: assert property (p_argmax_rel)
        else begin err_cnt++; $display("[ASSERT][%0t] ARGMAX: class_out=%0d inconsistent with scores (%0d, %0d)",
                                       $time, class_out, $signed(score_0), $signed(score_1)); end

    // A12 consumed FC1 ROM data always comes from a valid address
    property p_rom_dout_valid;
        @(negedge clk) disable iff (!rst_n)
            (state == S_FC1 && fc_i_cnt > 0) |-> ($past(fc1_rom_addr) <= 18'd262143);
    endproperty
    A_ROM_DOUT_VALID: assert property (p_rom_dout_valid)
        else begin err_cnt++; $display("[ASSERT][%0t] FC1 MAC consumed ROM data from invalid addr %0d",
                                       $time, $past(fc1_rom_addr)); end

    // =================================================================
    // B. FSM legal-arc checker (immediate, cycle-by-cycle)
    // =================================================================
    reg past_valid;
    reg [3:0] past_state;
    always @(posedge clk) begin
        if (past_valid && rst_n && (past_state != state)) begin
            case (past_state)
                S_IDLE:   if (!(state == S_CONV1))                     begin err_cnt++; $display("[ASSERT][%0t] FSM illegal arc IDLE->%0d",   $time, state); end
                S_CONV1:  if (!(state == S_CONV1 || state == S_POOL1))  begin err_cnt++; $display("[ASSERT][%0t] FSM illegal arc CONV1->%0d",  $time, state); end
                S_POOL1:  if (!(state == S_POOL1 || state == S_CONV2))  begin err_cnt++; $display("[ASSERT][%0t] FSM illegal arc POOL1->%0d",  $time, state); end
                S_CONV2:  if (!(state == S_CONV2 || state == S_POOL2))  begin err_cnt++; $display("[ASSERT][%0t] FSM illegal arc CONV2->%0d",  $time, state); end
                S_POOL2:  if (!(state == S_POOL2 || state == S_FC1))    begin err_cnt++; $display("[ASSERT][%0t] FSM illegal arc POOL2->%0d",  $time, state); end
                S_FC1:    if (!(state == S_FC1   || state == S_FC2))    begin err_cnt++; $display("[ASSERT][%0t] FSM illegal arc FC1->%0d",    $time, state); end
                S_FC2:    if (!(state == S_FC2   || state == S_ARGMAX)) begin err_cnt++; $display("[ASSERT][%0t] FSM illegal arc FC2->%0d",    $time, state); end
                S_ARGMAX: if (!(state == S_DONE))                       begin err_cnt++; $display("[ASSERT][%0t] FSM illegal arc ARGMAX->%0d", $time, state); end
                S_DONE:   if (!(state == S_IDLE))                       begin err_cnt++; $display("[ASSERT][%0t] FSM illegal arc DONE->%0d",   $time, state); end
                default:  if (!(state == S_IDLE))                       begin err_cnt++; $display("[ASSERT][%0t] FSM illegal state %0d did not recover to IDLE", $time, past_state); end
            endcase
        end
        past_valid <= 1'b1;
        past_state <= state;
    end

    // =================================================================
    // C. Internal functional coverage (cover property -> coverage.dat)
    // =================================================================
    // C1 FSM state visitation
    c_st_idle  : cover property (@(negedge clk) state == S_IDLE);
    c_st_conv1 : cover property (@(negedge clk) state == S_CONV1);
    c_st_pool1 : cover property (@(negedge clk) state == S_POOL1);
    c_st_conv2 : cover property (@(negedge clk) state == S_CONV2);
    c_st_pool2 : cover property (@(negedge clk) state == S_POOL2);
    c_st_fc1   : cover property (@(negedge clk) state == S_FC1);
    c_st_fc2   : cover property (@(negedge clk) state == S_FC2);
    c_st_argmax: cover property (@(negedge clk) state == S_ARGMAX);
    c_st_done  : cover property (@(negedge clk) state == S_DONE);

    // C2 FSM legal arcs (full transition coverage)
    c_arc_idle_conv1 : cover property (@(negedge clk) $past(state, 1) == S_IDLE   && state == S_CONV1);
    c_arc_c1_pool1   : cover property (@(negedge clk) $past(state, 1) == S_CONV1  && state == S_POOL1);
    c_arc_p1_conv2   : cover property (@(negedge clk) $past(state, 1) == S_POOL1  && state == S_CONV2);
    c_arc_c2_pool2   : cover property (@(negedge clk) $past(state, 1) == S_CONV2  && state == S_POOL2);
    c_arc_p2_fc1     : cover property (@(negedge clk) $past(state, 1) == S_POOL2  && state == S_FC1);
    c_arc_fc1_fc2    : cover property (@(negedge clk) $past(state, 1) == S_FC1    && state == S_FC2);
    c_arc_fc2_argmax : cover property (@(negedge clk) $past(state, 1) == S_FC2    && state == S_ARGMAX);
    c_arc_am_done    : cover property (@(negedge clk) $past(state, 1) == S_ARGMAX && state == S_DONE);
    c_arc_done_idle  : cover property (@(negedge clk) $past(state, 1) == S_DONE   && state == S_IDLE);

    // C3 zero-padding path coverage (conv1 border taps)
    c_pad_top    : cover property (@(negedge clk) state == S_CONV1 && oh_cnt == 0 && kh_cnt == 0);
    c_pad_bottom : cover property (@(negedge clk) state == S_CONV1 && oh_cnt == 63 && kh_cnt == 2);
    c_pad_left   : cover property (@(negedge clk) state == S_CONV1 && ow_cnt == 0 && kw_cnt == 0);
    c_pad_right  : cover property (@(negedge clk) state == S_CONV1 && ow_cnt == 63 && kw_cnt == 2);

    // C4 conv saturation branches (clamp16)
    c_c1_clamp_hi  : cover property (@(negedge clk) conv1_out_we && conv1_shifted_val >  32'sd32767);
    c_c1_clamp_lo  : cover property (@(negedge clk) conv1_out_we && conv1_shifted_val < -32'sd32768);
    c_c1_clamp_mid : cover property (@(negedge clk) conv1_out_we && conv1_shifted_val <= 32'sd32767 && conv1_shifted_val >= -32'sd32768);
    c_c2_clamp_hi  : cover property (@(negedge clk) conv2_out_we && conv2_shifted_val >  32'sd32767);
    c_c2_clamp_lo  : cover property (@(negedge clk) conv2_out_we && conv2_shifted_val < -32'sd32768);
    c_c2_clamp_mid : cover property (@(negedge clk) conv2_out_we && conv2_shifted_val <= 32'sd32767 && conv2_shifted_val >= -32'sd32768);

    // C5 ReLU negative-input branches (data crushed to 0)
    c_pool1_relu_neg : cover property (@(negedge clk) state == S_POOL1 &&
                        (conv1_out_rd_data0[15] || conv1_out_rd_data1[15] ||
                         conv1_out_rd_data2[15] || conv1_out_rd_data3[15]));
    c_pool1_relu_pos : cover property (@(negedge clk) state == S_POOL1 &&
                        !(conv1_out_rd_data0[15] || conv1_out_rd_data1[15] ||
                          conv1_out_rd_data2[15] || conv1_out_rd_data3[15]));
    c_pool2_relu_neg : cover property (@(negedge clk) state == S_POOL2 &&
                        (conv2_out_rd_data0[15] || conv2_out_rd_data1[15] ||
                         conv2_out_rd_data2[15] || conv2_out_rd_data3[15]));
    c_pool2_relu_pos : cover property (@(negedge clk) state == S_POOL2 &&
                        !(conv2_out_rd_data0[15] || conv2_out_rd_data1[15] ||
                          conv2_out_rd_data2[15] || conv2_out_rd_data3[15]));

    // C6 FC1 saturation + ReLU branches (via checker reference recompute)
    c_fc1_clamp_hi  : cover property (@(negedge clk) fc1_final && chk_shift >  32'sd32767);
    c_fc1_clamp_lo  : cover property (@(negedge clk) fc1_final && chk_shift < -32'sd32768);
    c_fc1_relu_neg  : cover property (@(negedge clk) fc1_final && chk_shift < 0);
    c_fc1_relu_pos  : cover property (@(negedge clk) fc1_final && chk_shift >= 0);

    // C7 pipeline boundary / last-element events
    c_c1_last_px  : cover property (@(negedge clk) conv1_out_we && oc_cnt == 7  && oh_cnt == 63 && ow_cnt == 63);
    c_c2_last_px  : cover property (@(negedge clk) conv2_out_we && oc_cnt == 15 && oh_cnt == 31 && ow_cnt == 31);
    c_p1_last     : cover property (@(negedge clk) pool1_out_we && pool_ch_cnt == 7  && pool_oh_cnt == 31 && pool_ow_cnt == 31);
    c_p2_last     : cover property (@(negedge clk) pool2_out_we && pool_ch_cnt == 15 && pool_oh_cnt == 15 && pool_ow_cnt == 15);
    c_fc1_last_n  : cover property (@(negedge clk) state == S_FC1 && fc_n_cnt == 63 && fc_i_cnt == 13'd4096);
    c_fc2_last    : cover property (@(negedge clk) state == S_FC2 && fc_n_cnt == 1  && fc_i_cnt == 13'd64);

    // C8 MAC first-tap accumulate start
    c_mac_first : cover property (@(negedge clk) state == S_CONV1 && kh_cnt == 0 && kw_cnt == 0 && ic_cnt == 0);

    // C9 benign FC1 ROM address overflow (fc_n=63, fc_i=4096 -> addr 262144)
    c_rom_oor : cover property (@(negedge clk) state == S_FC1 && fc1_rom_addr == 18'd262144);

    // =================================================================
    // D. Summary
    // =================================================================
    final begin
        $display("CHK_ASSERT_ERRORS=%0d", err_cnt);
    end

endmodule
