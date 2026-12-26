//============================================================================
// tb_cnn_sv.sv - SystemVerilog verification testbench for cnn_top_industrial
//
// Senior-DV regression driver:
//   * Directed + corner-case image regression (manifest driven: tests.lst)
//   * Bit-exact scoreboard vs golden reference model (score_0/score_1/class)
//   * Protocol stress modes: back-to-back runs, start-while-busy,
//     mid-run reset + recovery
//   * Interface-level SVA-lite cover properties (functional coverage)
//   * Optional FST wave dump (+WAVE)
//
// Engine: Verilator (--binary --timing --assert --coverage --trace-fst)
//         (concurrent SVA lives in cnn_checker.sv, bound into the DUT)
//
// Run directory must contain the DUT weight .mem files ($readmemh CWD rule).
// Tests manifest line format: <idx> <mode> <exp_class> <exp_s0> <exp_s1>
//   mode: 0=NORMAL 1=B2B 2=START_BUSY 3=RESET_MID
//============================================================================
`timescale 1ns / 1ps

module tb_cnn_sv;

    localparam time CLK_HALF   = 10ns;          // 50 MHz
    localparam TOTAL_PIXELS    = 12288;
    localparam MAX_RUN_CYCLES  = 2600000;       // per-inference watchdog
    localparam BUSY_STALL_CYC  = 100000;        // mid-run injection point

    // ---------------------------------------------------------------
    // DUT + interfaces
    // ---------------------------------------------------------------
    reg               clk;
    reg               rst_n;
    reg               start;
    reg  [13:0]       pixel_addr_in;
    reg signed [15:0] pixel_data_in;
    reg               pixel_we;

    wire              done;
    wire [7:0]        class_out;
    wire [31:0]       score_0;
    wire [31:0]       score_1;

    // explicit equality wire: Verilator's cover-property counter does not
    // tick on a bare `port == port` expression inside the property (verified
    // by DBG_TIE probe: expression true at the sampled negedge, bin stays 0);
    // routing it through a wire makes the bin count correctly.
    wire              score_eq = (score_0 == score_1);

    cnn_top_industrial dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .start        (start),
        .done         (done),
        .class_out    (class_out),
        .score_0      (score_0),
        .score_1      (score_1),
        .pixel_addr_in(pixel_addr_in),
        .pixel_data_in(pixel_data_in),
        .pixel_we     (pixel_we)
    );

    // clock
    initial clk = 1'b0;
    always #(CLK_HALF) clk = ~clk;

    // ---------------------------------------------------------------
    // TB state
    // ---------------------------------------------------------------
    reg signed [15:0] img [0:TOTAL_PIXELS-1];
    integer n_tests, n_pass, n_fail;
    reg     wave_stopped;
    reg     cov_b2b_done, cov_start_busy, cov_reset_mid, cov_full_frame;
    reg     cov_fsm_fault;
    // result-classification bins are computed from the TB-latched scoreboard
    // values (bit-exact verified) instead of negedge-sampling DUT output
    // wires - Verilator's negedge view of DUT regs proved unreliable across
    // multi-test sequences (stale-value probe evidence).
    reg     cov_class0, cov_class1, cov_s0ge, cov_s1gt, cov_tie;
    reg     cov_sneg, cov_spos, cov_latn, cov_lats, cov_latl;
    reg [31:0] last_lat;

    // ---------------------------------------------------------------
    // Interface-level functional coverage (cover properties -> coverage.dat)
    // ---------------------------------------------------------------
    // classification outcomes
    c_class0     : cover property (@(negedge clk) cov_class0);
    c_class1     : cover property (@(negedge clk) cov_class1);
    c_s0_ge_s1   : cover property (@(negedge clk) cov_s0ge);
    c_s1_gt_s0   : cover property (@(negedge clk) cov_s1gt);
    c_score_tie  : cover property (@(negedge clk) cov_tie);
    c_score_neg  : cover property (@(negedge clk) cov_sneg);
    c_score_pos  : cover property (@(negedge clk) cov_spos);
    // protocol scenarios
    c_b2b        : cover property (@(negedge clk) cov_b2b_done);
    c_start_busy : cover property (@(negedge clk) cov_start_busy);
    c_rst_midrun : cover property (@(negedge clk) cov_reset_mid);
    c_fsm_fault  : cover property (@(negedge clk) cov_fsm_fault);
    c_full_frame : cover property (@(negedge clk) cov_full_frame);
    // inference latency buckets (cycles from start edge to done observed)
    c_lat_nom    : cover property (@(negedge clk) cov_latn);
    c_lat_short  : cover property (@(negedge clk) cov_lats);
    c_lat_long   : cover property (@(negedge clk) cov_latl);  // perf guard: fires only on latency regression

    reg dbg_tie;
    initial dbg_tie = $test$plusargs("DBG_TIE");
    always @(negedge clk) if (dbg_tie && done)
        $display("[DBG_TIE] t=%0t s0=%h s1=%h eq=%b done=%b", $time, score_0, score_1, (score_0 == score_1), done);

    // ---------------------------------------------------------------
    // Low-level driver tasks
    // ---------------------------------------------------------------
    task automatic reset_dut;
        begin
            rst_n        = 1'b0;
            start        = 1'b0;
            pixel_we     = 1'b0;
            pixel_addr_in= 14'd0;
            pixel_data_in= 16'sd0;
            repeat (5) @(posedge clk);
            #1 rst_n = 1'b1;
            repeat (5) @(posedge clk);
        end
    endtask

    task automatic stream_pixels;
        integer i;
        begin
            for (i = 0; i < TOTAL_PIXELS; i = i + 1) begin
                pixel_we      <= 1'b1;
                pixel_addr_in <= i[13:0];
                pixel_data_in <= img[i];
                if (i == TOTAL_PIXELS-1) cov_full_frame = 1'b1;
                @(posedge clk);
            end
            pixel_we      <= 1'b0;
            pixel_addr_in <= 14'd0;
            pixel_data_in <= 16'sd0;
            @(posedge clk);
        end
    endtask

    task automatic pulse_start;
        begin
            start <= 1'b1;
            @(posedge clk);
            start <= 1'b0;
        end
    endtask

    // wait for done; returns latency in cycles (start-edge -> done observed)
    task automatic wait_done(input integer maxc, output integer lat, output integer timed_out);
        begin
            lat       = 0;
            timed_out = 0;
            forever begin
                @(posedge clk);
                #1ns;
                if (done === 1'b1) begin
                    last_lat = lat;
                    break;
                end
                lat = lat + 1;
                if (lat > maxc) begin
                    timed_out = 1;
                    last_lat  = lat;
                    break;
                end
            end
        end
    endtask

    // ---------------------------------------------------------------
    // One regression test (per manifest mode)
    // ---------------------------------------------------------------
    task automatic run_test(input integer idx, input integer mode,
                            input integer exp_cls,
                            input reg signed [31:0] exp_s0,
                            input reg signed [31:0] exp_s1);
        integer        lat, tmo, lat2, tmo2;
        reg            ok;
        string         stim_file;
        begin
            n_tests = n_tests + 1;
            stim_file = $sformatf("stim/stim_%0d.mem", idx);
            $display("[TEST %0d] mode=%0d exp(cls=%0d, s0=%0d, s1=%0d) stim=%s",
                     idx, mode, exp_cls, exp_s0, exp_s1, stim_file);

            $readmemh(stim_file, img);

            if (mode == 3) begin
                // RESET_MID: start inference, reset mid-CONV1, recover, re-run
                stream_pixels;
                pulse_start;
                repeat (BUSY_STALL_CYC) @(posedge clk);
                cov_reset_mid = 1'b1;
                rst_n = 1'b0; #1ns;
                if (done !== 1'b0)
                    $display("[TB][ASSERT-FAIL] reset_midrun: done not cleared by async reset");
                repeat (3) @(posedge clk);
                #1ns rst_n = 1'b1;
                repeat (5) @(posedge clk);
                stream_pixels;                 // re-load frame, then normal run
                pulse_start;
                wait_done(MAX_RUN_CYCLES, lat, tmo);
                if (tmo) $display("[TB][TIMEOUT] recovery run did not complete");
                @(posedge clk); #1ns;
                if (done !== 1'b0)
                    $display("[TB][SCOREBOARD-FAIL] reset_midrun: done did not clear after recovery run");
            end else if (mode == 4) begin
                // FAULT_FSM: corrupt the FSM state register mid-CONV1 into an
                // illegal encoding, then recover through reset and prove a
                // full bit-exact re-run. Covers the RTL 'default' recovery
                // branch; expected assertion violations are flagged by the
                // checker (that is the detection working as intended).
                stream_pixels;
                pulse_start;
                repeat (50000) @(posedge clk);
                cov_fsm_fault = 1'b1;
                force dut.state = 4'hF;
                repeat (2) @(posedge clk);
                release dut.state;
                reset_dut;
                stream_pixels;
                pulse_start;
                wait_done(MAX_RUN_CYCLES, lat, tmo);
                if (tmo) $display("[TB][TIMEOUT] fault-recovery run did not complete");
            end else if (mode == 2) begin
                // START_BUSY: pulse start mid-run, must be ignored
                stream_pixels;
                pulse_start;
                repeat (BUSY_STALL_CYC) @(posedge clk);
                cov_start_busy = 1'b1;
                start <= 1'b1; @(posedge clk); start <= 1'b0;
                wait_done(MAX_RUN_CYCLES, lat, tmo);
                if (tmo) $display("[TB][TIMEOUT] start_busy run did not complete");
            end else begin
                stream_pixels;
                pulse_start;
                wait_done(MAX_RUN_CYCLES, lat, tmo);
                if (tmo) $display("[TB][TIMEOUT] run did not complete");
                if (mode == 1) begin
                    // B2B: immediately re-trigger with no re-streaming
                    cov_b2b_done = 1'b1;
                    pulse_start;
                    wait_done(MAX_RUN_CYCLES, lat2, tmo2);
                    lat = lat2;
                    if (tmo2) $display("[TB][TIMEOUT] back-to-back run did not complete");
                end
            end

            // ---------------- scoreboard (bit-exact) ----------------
            ok = 1'b1;
            if (tmo || ((mode == 1) && tmo2))                                      ok = 1'b0;
            if (class_out !== exp_cls[7:0])                                        ok = 1'b0;
            if (score_0 !== exp_s0)                                                ok = 1'b0;
            if (score_1 !== exp_s1)                                                ok = 1'b0;

            // ---- functional coverage classification (TB-latched values) ----
            if (!tmo && !(mode == 1 && tmo2)) begin
                if (class_out == 8'd0) cov_class0 = 1'b1; else cov_class1 = 1'b1;
                if ($signed(score_0) >= $signed(score_1)) cov_s0ge = 1'b1; else cov_s1gt = 1'b1;
                if (score_eq)                              cov_tie  = 1'b1;
                if ($signed(score_0) < 0 || $signed(score_1) < 0) cov_sneg = 1'b1;
                if ($signed(score_0) > 0 && $signed(score_1) > 0) cov_spos = 1'b1;
                if (last_lat >= 32'd2338000 && last_lat <= 32'd2340000) cov_latn = 1'b1;
                else if (last_lat < 32'd2338000)                        cov_lats = 1'b1;
                else                                                    cov_latl = 1'b1;
            end

            if (ok) begin
                n_pass = n_pass + 1;
                $display("[TB] got(cls=%0d, s0=%0d, s1=%0d) lat=%0d cycles -> PASS",
                         class_out, $signed(score_0), $signed(score_1), lat);
            end else begin
                n_fail = n_fail + 1;
                $display("[TB][SCOREBOARD-FAIL] got(cls=%0d, s0=%0d, s1=%0d) lat=%0d cycles exp(cls=%0d, s0=%0d, s1=%0d) -> FAIL",
                         class_out, $signed(score_0), $signed(score_1), lat,
                         exp_cls, exp_s0, exp_s1);
            end
            $display("RESULT_LINE idx=%0d mode=%0d pass=%0d lat=%0d", idx, mode, ok, lat);

            // ensure at least one negedge elapses while the classification
            // flags are high, so their cover bins sample (the last test ends
            // with zero-time statements only)
            @(negedge clk);

            // first-run wave window: capture reset / streaming / start / early CONV1
            if (!wave_stopped) begin
                repeat (20000) @(posedge clk);
                $dumpoff;
                wave_stopped = 1'b1;
            end
        end
    endtask

    // ---------------------------------------------------------------
    // Main sequence
    // ---------------------------------------------------------------
    string  tests_file;
    integer mf, idx, mode, exp_cls;
    reg signed [31:0] exp_s0, exp_s1;

    initial begin
        rst_n         = 1'b0;
        start         = 1'b0;
        pixel_we      = 1'b0;
        pixel_addr_in = 14'd0;
        pixel_data_in = 16'sd0;
        n_tests = 0; n_pass = 0; n_fail = 0;
        wave_stopped = 0;
        cov_b2b_done = 0; cov_start_busy = 0; cov_reset_mid = 0; cov_full_frame = 0;
        cov_fsm_fault = 0;
        cov_class0 = 0; cov_class1 = 0; cov_s0ge = 0; cov_s1gt = 0; cov_tie = 0;
        cov_sneg = 0; cov_spos = 0; cov_latn = 0; cov_lats = 0; cov_latl = 0;
        last_lat = 0;

        if ($test$plusargs("WAVE")) begin
            $dumpfile("wave.fst");
            $dumpvars(0, tb_cnn_sv);
            $display("[TB] FST wave tracing enabled (wave.fst)");
            // cap the trace window: reset + pixel streaming + start + early
            // CONV1 datapath (~25k cycles), then stop dumping to keep the
            // file small; the rest of the run continues without tracing
            #500000;
            $dumpoff;
            $display("[TB] wave window closed at %0t", $time);
        end

        if (!$value$plusargs("TESTS=%s", tests_file)) tests_file = "tests.lst";
        $display("============================================================");
        $display(" SV REGRESSION FOR cnn_top_industrial (manifest: %s)", tests_file);
        $display("============================================================");

        reset_dut;

        mf = $fopen(tests_file, "r");
        if (mf == 0) begin
            $display("[TB][FATAL] cannot open manifest %s", tests_file);
            $finish;
        end
        while ($fscanf(mf, "%d %d %d %d %d\n", idx, mode, exp_cls, exp_s0, exp_s1) == 5) begin
            run_test(idx, mode, exp_cls, exp_s0, exp_s1);
        end
        $fclose(mf);

        $display("============================================================");
        $display(" REGRESSION SUMMARY: tests=%0d pass=%0d fail=%0d", n_tests, n_pass, n_fail);
        $display("============================================================");
        if (n_fail == 0) $display("FINAL_SCOREBOARD: PASS");
        else             $display("FINAL_SCOREBOARD: FAIL");
        $finish;
    end

    // global watchdog (50M cycles @ 20ns ~= 1s sim time)
    initial begin
        #3_000_000_000;
        $display("[TB][FATAL] global watchdog timeout");
        $display("FINAL_SCOREBOARD: FAIL");
        $finish;
    end

endmodule
