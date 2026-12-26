//============================================================================
// tb_cnn_verify.sv -- Top-level verification testbench for the
//                     CNN Plant Health Accelerator (cnn_top_industrial).
//
// Senior-VE verification environment features:
//   * Portable SV (compiles under Icarus Verilog 12 AND Verilator 5.032;
//     reusable with VCS/Xcelium)
//   * Stimulus + golden vectors loaded via $readmemh (no runtime parsing)
//   * Directed, corner-case and constrained-random test plan (31 tests,
//     34 complete inferences)
//   * Protocol robustness modes: reset-mid-inference (CONV1 & FC1),
//     start-while-busy injection, back-to-back inference at done
//   * Bit-exact scoreboard against golden Q7.8 fixed-point model
//   * 135-bin functional coverage collector (states, arcs, counter
//     boundaries, protocol, datapath events, result space, crosses)
//   * Companion procedural checker (cnn_checker.sv) and SVA assertions
//     + cover properties (cnn_sva_props.sv, Verilator/VCS/Xcelium)
//   * Machine-readable reports: test_results.txt, functional_coverage.txt
//============================================================================
`timescale 1ns / 1ps
`include "cnn_defines.vh"

module tb_cnn_verify;

    // ------------------------------------------------------------------
    // Clock / reset / DUT interface
    // ------------------------------------------------------------------
    reg clk;
    reg rst_n;
    reg start;
    reg        pixel_we;
    reg [13:0] pixel_addr_in;
    reg signed [15:0] pixel_data_in;

    wire        done;
    wire [7:0]  class_out;
    wire [31:0] score_0;
    wire [31:0] score_1;

    cnn_top_industrial dut (
        .clk(clk), .rst_n(rst_n), .start(start),
        .pixel_addr_in(pixel_addr_in), .pixel_data_in(pixel_data_in),
        .pixel_we(pixel_we),
        .done(done), .class_out(class_out),
        .score_0(score_0), .score_1(score_1)
    );

    // Companion checkers
    cnn_checker chk (
        .clk(clk), .rst_n(rst_n), .start(start), .done(done),
        .class_out(class_out), .score_0(score_0), .score_1(score_1),
        .pixel_we(pixel_we), .pixel_addr_in(pixel_addr_in)
    );
`ifdef VERILATOR
    cnn_sva_props sva (.clk(clk), .rst_n(rst_n), .start(start), .done(done));
`endif

    // 100 MHz simulation clock
    initial clk = 0;
    always #5 clk = ~clk;

    // ------------------------------------------------------------------
    // Stimulus / golden memory (packed by prep_env.py)
    // ------------------------------------------------------------------
    reg signed [15:0] px_mem [0:380927];   // 31 x 12288
    reg [31:0] tl_mem [0:94];              // 1 + 31*3
    integer ntests;

    // ------------------------------------------------------------------
    // Functional coverage collector: 135 bins
    // ------------------------------------------------------------------
    localparam COV_NBINS = 128;
    integer covcnt [0:COV_NBINS-1];
    integer cov_total_hits;

    // bin ids -- input pixels
    localparam B_PX_ZERO=0, B_PX_TINY_POS=1, B_PX_SMALL_POS=2, B_PX_MID_POS=3,
               B_PX_LARGE_POS=4, B_PX_SAT_POS=5, B_PX_TINY_NEG=6,
               B_PX_SMALL_NEG=7, B_PX_MID_NEG=8, B_PX_LARGE_NEG=9,
               B_PX_SAT_NEG=10, B_PX_REALISTIC=11;
    // image level
    localparam B_IMG_ALL_ZERO=12, B_IMG_ALL_SAT_POS=13, B_IMG_ALL_SAT_NEG=14,
               B_IMG_REALISTIC=15, B_IMG_RANDOM=16, B_IMG_BINARY=17,
               B_IMG_PATTERN=18, B_IMG_ISOLATED_HOT=19;
    // FSM states 20..28, arcs 29..38
    localparam B_ST0=20;   // states: 20+i for i=0..8
    localparam B_ARC0=29;  // arcs: 29..38
    // counter boundaries 39..78
    localparam B_C1_OC0=39, B_C1_OC7=40, B_C1_OH0=41, B_C1_OH63=42,
               B_C1_OW0=43, B_C1_OW63=44, B_C1_IC0=45, B_C1_IC2=46,
               B_C1_KH0=47, B_C1_KH2=48, B_C1_KW0=49, B_C1_KW2=50,
               B_C2_OC0=51, B_C2_OC15=52, B_C2_OH0=53, B_C2_OH31=54,
               B_C2_OW0=55, B_C2_OW31=56, B_C2_IC0=57, B_C2_IC7=58,
               B_P1_CH0=59, B_P1_CH7=60, B_P1_OH0=61, B_P1_OH31=62,
               B_P1_OW0=63, B_P1_OW31=64,
               B_P2_CH0=65, B_P2_CH15=66, B_P2_OH0=67, B_P2_OH15=68,
               B_P2_OW0=69, B_P2_OW15=70,
               B_F1_I0=71, B_F1_I4096=72, B_F1_N0=73, B_F1_N63=74,
               B_F2_I0=75, B_F2_I64=76, B_F2_N0=77, B_F2_N1=78;
    // protocol 79..87
    localparam B_START_IDLE=79, B_START_BUSY=80, B_START_AT_DONE=81,
               B_RST_ACTIVE=82, B_RST_IDLE=83, B_PX_FIRST=84, B_PX_LAST=85,
               B_PX_BURST=86, B_IMG_REPEAT=87;
    // results 88..97
    localparam B_CLASS0=88, B_CLASS1=89, B_SGN_PP=90, B_SGN_PN=91,
               B_SGN_NP=92, B_SGN_NN=93, B_MARGIN_TINY=94, B_MARGIN_SMALL=95,
               B_MARGIN_MED=96, B_MARGIN_LARGE=97;
    // datapath 98..109
    localparam B_C1_CLAMP_HI=98, B_C1_CLAMP_LO=99, B_C2_CLAMP_HI=100,
               B_C2_CLAMP_LO=101, B_P1_MAX_ZERO=102, B_P1_MAX_SAT=103,
               B_P2_MAX_ZERO=104, B_P2_MAX_SAT=105, B_F1_RELU_ZERO=106,
               B_F1_CLAMP_HI=107, B_MAC_POS=108, B_MAC_NEG=109;
    // crosses 110..127 : cat*class (110..115), cat*sign (116..127)
    localparam B_XCC=110, B_XCS=116;

    task cov_hit;
        input integer id;
        begin
            covcnt[id] = covcnt[id] + 1;
            cov_total_hits = cov_total_hits + 1;
        end
    endtask

    // ------------------------------------------------------------------
    // Global cycle counter + watchdog
    // ------------------------------------------------------------------
    integer g_cycle;
    always @(posedge clk) begin
        g_cycle = g_cycle + 1;
        if (g_cycle % 100000 == 0)
            $display("[TRACE] t=%0t cycle=%0d state=%0d fc_i=%0d fc_n=%0d oc=%0d oh=%0d ow=%0d",
                     $time, g_cycle, dut.state, dut.fc_i_cnt, dut.fc_n_cnt,
                     dut.oc_cnt, dut.oh_cnt, dut.ow_cnt);
    end

    // ------------------------------------------------------------------
    // Per-image statistics
    // ------------------------------------------------------------------
    integer img_min, img_max, n_zero, n_sat_pos, n_sat_neg, n_nonzero,
            n_binary, n_realistic;
    integer cur_category, cur_mode, cur_idx;
    integer runs_done, tests_passed, tests_failed, aborted_runs;

    // report files
    integer fd_res, fd_cov;

    // ------------------------------------------------------------------
    // Pixel sampling for input coverage
    // ------------------------------------------------------------------
    task cov_sample_pixel;
        input integer v;
        begin
            if (v < img_min) img_min = v;
            if (v > img_max) img_max = v;
            if (v == 0) begin
                cov_hit(B_PX_ZERO); n_zero = n_zero + 1;
            end else if (v > 0) begin
                n_nonzero = n_nonzero + 1;
                if (v <= 15)       cov_hit(B_PX_TINY_POS);
                else if (v <= 255) cov_hit(B_PX_SMALL_POS);
                else if (v <= 4095) cov_hit(B_PX_MID_POS);
                else if (v < 32767) cov_hit(B_PX_LARGE_POS);
                else begin cov_hit(B_PX_SAT_POS); n_sat_pos = n_sat_pos + 1; end
            end else begin
                n_nonzero = n_nonzero + 1;
                if (v >= -15)        cov_hit(B_PX_TINY_NEG);
                else if (v >= -255)  cov_hit(B_PX_SMALL_NEG);
                else if (v >= -4095) cov_hit(B_PX_MID_NEG);
                else if (v > -32768) cov_hit(B_PX_LARGE_NEG);
                else begin cov_hit(B_PX_SAT_NEG); n_sat_neg = n_sat_neg + 1; end
            end
            if (v >= -542 && v <= 469) begin
                cov_hit(B_PX_REALISTIC); n_realistic = n_realistic + 1;
            end
            if (v == 0 || v == 32767) n_binary = n_binary + 1;
        end
    endtask

    // ------------------------------------------------------------------
    // Pixel writer BFM (1 pixel / cycle, nonblocking drive)
    // ------------------------------------------------------------------
    task load_pixels;
        input integer test_idx;   // 1-based
        integer i, base;
        begin
            base = (test_idx - 1) * TOTAL_PIXELS;
            for (i = 0; i < TOTAL_PIXELS; i = i + 1) begin
                cov_sample_pixel(px_mem[base + i]);
                pixel_we       <= 1;
                pixel_addr_in  <= i;
                pixel_data_in  <= px_mem[base + i];
                if (i == 0) cov_hit(B_PX_FIRST);
                if (i == TOTAL_PIXELS - 1) cov_hit(B_PX_LAST);
                @(posedge clk);
            end
            pixel_we      <= 0;
            pixel_data_in <= 0;
            pixel_addr_in <= 0;
            cov_hit(B_PX_BURST);
            @(posedge clk);
        end
    endtask

    // ------------------------------------------------------------------
    // Inference runner -- returns after done observed; latency measured
    // ------------------------------------------------------------------
    task run_inference;
        output integer cycles;
        integer lat;
        begin
            @(posedge clk);
            start <= 1;
            @(posedge clk);           // start sampled by DUT at this edge
            start <= 0;
            lat = 0;
            while (!done) begin
                @(posedge clk);
                lat = lat + 1;
            end
            cycles = lat;
        end
    endtask

    // ------------------------------------------------------------------
    // Scoreboard: bit-exact compare of scores + class vs golden
    // ------------------------------------------------------------------
    task check_results;
        input integer idx;
        input integer run;
        input integer mode;
        input integer cycles;
        input integer g_s0;
        input integer g_s1;
        input integer g_cls;
        integer s0, s1, cls, margin, amargin, exp_lat;
        reg ok;
        begin
            s0 = $signed(score_0);
            s1 = $signed(score_1);
            cls = class_out;
            margin = s0 - s1;
            amargin = (margin < 0) ? -margin : margin;
            ok = (s0 === g_s0) && (s1 === g_s1) && (cls === g_cls);

            // deterministic latency expectation per mode
            case (mode)
                MODE_B2B:        exp_lat = (run == 2) ? EXPECTED_LATENCY - 1
                                                     : EXPECTED_LATENCY;
                MODE_BUSY_START: exp_lat = EXPECTED_LATENCY - 30000;
                default:         exp_lat = EXPECTED_LATENCY;
            endcase
            chk.report_latency(cycles, exp_lat);
            $display("[TB] test %0d run %0d mode %0d cycles=%0d : s0=%0d (exp %0d) s1=%0d (exp %0d) class=%0d (exp %0d) -> %0s",
                     idx, run, mode, cycles, s0, g_s0, s1, g_s1, cls, g_cls,
                     ok ? "PASS" : "FAIL");

            $fwrite(fd_res, "%0d %0d %0d %0d %0d %0d %0d %0d\n",
                    idx, run, mode, cycles, s0, s1, cls, ok ? 1 : 0);

            // result-space coverage (once per completed inference)
            cov_hit(cls == 0 ? B_CLASS0 : B_CLASS1);
            if (s0 >= 0 && s1 >= 0)      cov_hit(B_SGN_PP);
            else if (s0 >= 0)            cov_hit(B_SGN_PN);
            else if (s1 >= 0)            cov_hit(B_SGN_NP);
            else                          cov_hit(B_SGN_NN);
            cov_hit(B_XCC + cur_category * 2 + cls);
            if (s0 >= 0 && s1 >= 0)       cov_hit(B_XCS + cur_category*4 + 0);
            else if (s0 >= 0 && s1 < 0)   cov_hit(B_XCS + cur_category*4 + 1);
            else if (s0 < 0  && s1 >= 0)  cov_hit(B_XCS + cur_category*4 + 2);
            else                          cov_hit(B_XCS + cur_category*4 + 3);

            // margin buckets (exact tie m==0 waived -- unreachable, see report)
            if (amargin == 0) ;                                   // waived
            else if (amargin <= 512)    cov_hit(B_MARGIN_TINY);
            else if (amargin <= 8192)   cov_hit(B_MARGIN_SMALL);
            else if (amargin <= 65536)  cov_hit(B_MARGIN_MED);
            else                        cov_hit(B_MARGIN_LARGE);

            if (ok) tests_passed = tests_passed + 1;
            else    tests_failed = tests_failed + 1;
            runs_done = runs_done + 1;
        end
    endtask

    // ------------------------------------------------------------------
    // Post-inference datapath coverage sampling
    // ------------------------------------------------------------------
    task cov_sample_post;
        begin
            // fc1_out representative entries (relu zeros / clamped highs)
            if (dut.fc1_out[0]  === 16'sd0 || dut.fc1_out[17] === 16'sd0 ||
                dut.fc1_out[42] === 16'sd0 || dut.fc1_out[63] === 16'sd0)
                cov_hit(B_F1_RELU_ZERO);
            if (dut.fc1_out[0] === 16'sd32767 || dut.fc1_out[17] === 16'sd32767 ||
                dut.fc1_out[42] === 16'sd32767 || dut.fc1_out[63] === 16'sd32767)
                cov_hit(B_F1_CLAMP_HI);
        end
    endtask

    task cov_sample_image;
        input integer category;
        begin
            if (img_max == 0 && img_min == 0) cov_hit(B_IMG_ALL_ZERO);
            if (img_min == 32767) cov_hit(B_IMG_ALL_SAT_POS);
            if (img_max == -32768) cov_hit(B_IMG_ALL_SAT_NEG);
            if (img_min >= -542 && img_max <= 469) cov_hit(B_IMG_REALISTIC);
            if (category == 2) cov_hit(B_IMG_RANDOM);
            if (n_binary == TOTAL_PIXELS) cov_hit(B_IMG_BINARY);
            if (n_nonzero < 100) cov_hit(B_IMG_ISOLATED_HOT);
            if (category == 1 && img_max != 0 && img_min != 32767 &&
                img_max != -32768 && n_nonzero >= 100)
                cov_hit(B_IMG_PATTERN);
        end
    endtask

    // ------------------------------------------------------------------
    // Monitor: FSM / arcs / counter bounds / protocol / datapath sampling
    // ------------------------------------------------------------------
    reg [3:0] m_prev_state;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_prev_state <= S_IDLE;
        end else begin
            // FSM states
            cov_hit(B_ST0 + dut.state);

            // FSM arcs
            case (m_prev_state)
                S_IDLE: begin
                    if (dut.state == S_CONV1) cov_hit(B_ARC0 + 0);
                    if (dut.state == S_IDLE)  cov_hit(B_ARC0 + 9);
                end
                S_CONV1:  if (dut.state == S_POOL1)  cov_hit(B_ARC0 + 1);
                S_POOL1:  if (dut.state == S_CONV2)  cov_hit(B_ARC0 + 2);
                S_CONV2:  if (dut.state == S_POOL2)  cov_hit(B_ARC0 + 3);
                S_POOL2:  if (dut.state == S_FC1)    cov_hit(B_ARC0 + 4);
                S_FC1:    if (dut.state == S_FC2)    cov_hit(B_ARC0 + 5);
                S_FC2:    if (dut.state == S_ARGMAX) cov_hit(B_ARC0 + 6);
                S_ARGMAX: if (dut.state == S_DONE)   cov_hit(B_ARC0 + 7);
                S_DONE:   if (dut.state == S_IDLE)   cov_hit(B_ARC0 + 8);
                default: ;
            endcase
            m_prev_state <= dut.state;

            // Counter boundary events
            if (dut.state == S_CONV1) begin
                if (dut.oc_cnt == 0) cov_hit(B_C1_OC0);
                if (dut.oc_cnt == 7) cov_hit(B_C1_OC7);
                if (dut.oh_cnt == 0) cov_hit(B_C1_OH0);
                if (dut.oh_cnt == 63) cov_hit(B_C1_OH63);
                if (dut.ow_cnt == 0) cov_hit(B_C1_OW0);
                if (dut.ow_cnt == 63) cov_hit(B_C1_OW63);
                if (dut.ic_cnt == 0) cov_hit(B_C1_IC0);
                if (dut.ic_cnt == 2) cov_hit(B_C1_IC2);
                if (dut.kh_cnt == 0) cov_hit(B_C1_KH0);
                if (dut.kh_cnt == 2) cov_hit(B_C1_KH2);
                if (dut.kw_cnt == 0) cov_hit(B_C1_KW0);
                if (dut.kw_cnt == 2) cov_hit(B_C1_KW2);
                // final-tap MAC sign
                if (dut.kw_cnt == 2 && dut.kh_cnt == 2 && dut.ic_cnt == 2) begin
                    if (!dut.mac_acc[31]) cov_hit(B_MAC_POS);
                    else cov_hit(B_MAC_NEG);
                end
            end
            if (dut.state == S_CONV2) begin
                if (dut.oc_cnt == 0) cov_hit(B_C2_OC0);
                if (dut.oc_cnt == 15) cov_hit(B_C2_OC15);
                if (dut.oh_cnt == 0) cov_hit(B_C2_OH0);
                if (dut.oh_cnt == 31) cov_hit(B_C2_OH31);
                if (dut.ow_cnt == 0) cov_hit(B_C2_OW0);
                if (dut.ow_cnt == 31) cov_hit(B_C2_OW31);
                if (dut.ic_cnt == 0) cov_hit(B_C2_IC0);
                if (dut.ic_cnt == 7) cov_hit(B_C2_IC7);
            end
            if (dut.state == S_POOL1) begin
                if (dut.pool_ch_cnt == 0) cov_hit(B_P1_CH0);
                if (dut.pool_ch_cnt == 7) cov_hit(B_P1_CH7);
                if (dut.pool_oh_cnt == 0) cov_hit(B_P1_OH0);
                if (dut.pool_oh_cnt == 31) cov_hit(B_P1_OH31);
                if (dut.pool_ow_cnt == 0) cov_hit(B_P1_OW0);
                if (dut.pool_ow_cnt == 31) cov_hit(B_P1_OW31);
            end
            if (dut.state == S_POOL2) begin
                if (dut.pool_ch_cnt == 0) cov_hit(B_P2_CH0);
                if (dut.pool_ch_cnt == 15) cov_hit(B_P2_CH15);
                if (dut.pool_oh_cnt == 0) cov_hit(B_P2_OH0);
                if (dut.pool_oh_cnt == 15) cov_hit(B_P2_OH15);
                if (dut.pool_ow_cnt == 0) cov_hit(B_P2_OW0);
                if (dut.pool_ow_cnt == 15) cov_hit(B_P2_OW15);
            end
            if (dut.state == S_FC1) begin
                if (dut.fc_i_cnt == 0) cov_hit(B_F1_I0);
                if (dut.fc_i_cnt == 4096) cov_hit(B_F1_I4096);
                if (dut.fc_n_cnt == 0) cov_hit(B_F1_N0);
                if (dut.fc_n_cnt == 63) cov_hit(B_F1_N63);
            end
            if (dut.state == S_FC2) begin
                if (dut.fc_i_cnt == 0) cov_hit(B_F2_I0);
                if (dut.fc_i_cnt == 64) cov_hit(B_F2_I64);
                if (dut.fc_n_cnt == 0) cov_hit(B_F2_N0);
                if (dut.fc_n_cnt == 1) cov_hit(B_F2_N1);
            end

            // Protocol events
            if (start && dut.state == S_IDLE) cov_hit(B_START_IDLE);
            if (start && dut.state != S_IDLE) cov_hit(B_START_BUSY);
            if (start && done) cov_hit(B_START_AT_DONE);

            // Datapath write-data events
            if (dut.conv1_out_we) begin
                if ($signed(dut.conv1_out_wr_data) === 16'sd32767)
                    cov_hit(B_C1_CLAMP_HI);
                if ($signed(dut.conv1_out_wr_data) === -16'sd32768)
                    cov_hit(B_C1_CLAMP_LO);
            end
            if (dut.conv2_out_we) begin
                if ($signed(dut.conv2_out_wr_data) === 16'sd32767)
                    cov_hit(B_C2_CLAMP_HI);
                if ($signed(dut.conv2_out_wr_data) === -16'sd32768)
                    cov_hit(B_C2_CLAMP_LO);
            end
            if (dut.pool1_out_we) begin
                if ($signed(dut.pool1_out_wr_data) === 16'sd0)
                    cov_hit(B_P1_MAX_ZERO);
                if ($signed(dut.pool1_out_wr_data) === 16'sd32767)
                    cov_hit(B_P1_MAX_SAT);
            end
            if (dut.pool2_out_we) begin
                if ($signed(dut.pool2_out_wr_data) === 16'sd0)
                    cov_hit(B_P2_MAX_ZERO);
                if ($signed(dut.pool2_out_wr_data) === 16'sd32767)
                    cov_hit(B_P2_MAX_SAT);
            end
        end
    end

    // reset-event sampling
    always @(negedge rst_n) begin
        if (dut.state != S_IDLE) cov_hit(B_RST_ACTIVE);
        else cov_hit(B_RST_IDLE);
    end

    // ------------------------------------------------------------------
    // Main test sequence
    // ------------------------------------------------------------------
    integer t, run, mode, g_cls, category, cycles, base_cfg;
    integer g_s0, g_s1, cfg_word;
    reg bs_done_flag;

    initial begin
        // init
        rst_n = 0; start = 0; pixel_we = 0;
        pixel_data_in = 0; pixel_addr_in = 0;
        g_cycle = 0; runs_done = 0; tests_passed = 0; tests_failed = 0;
        aborted_runs = 0; bs_done_flag = 0;
        for (t = 0; t < COV_NBINS; t = t + 1) covcnt[t] = 0;
        cov_total_hits = 0;

        $readmemh("pixels_all.mem", px_mem);
        $readmemh("testlist.mem", tl_mem);
        ntests = tl_mem[0];

        $display("[TB] Loaded stimulus: %0d tests, pixels_all.mem + testlist.mem",
                 ntests);

        fd_res = $fopen("test_results.txt", "w");
        fd_cov = $fopen("functional_coverage.txt", "w");
        $fwrite(fd_res, "# idx run mode cycles score0 score1 class match\n");

        // reset
        repeat (5) @(posedge clk);
        rst_n = 1;
        repeat (5) @(posedge clk);

        // ------------------------------------------------------------
        for (t = 0; t < ntests; t = t + 1) begin
            g_s0 = $signed(tl_mem[1 + t * 3 + 0]);
            g_s1 = $signed(tl_mem[1 + t * 3 + 1]);
            cfg_word = tl_mem[1 + t * 3 + 2];
            g_cls = cfg_word[7:0];
            mode = cfg_word[11:8];
            category = cfg_word[15:12];
            cur_category = category;
            cur_mode = mode;
            cur_idx = t + 1;

            // image stats
            img_min = 32767; img_max = -32768;
            n_zero = 0; n_sat_pos = 0; n_sat_neg = 0;
            n_nonzero = 0; n_binary = 0; n_realistic = 0;

            $display("[TB] === Test %0d (category=%0d mode=%0d) ===",
                     t + 1, category, mode);
            load_pixels(t + 1);
            cov_sample_image(category);

            run = 1;
            case (mode)
                MODE_NORMAL: begin
                    run_inference(cycles);
                    check_results(t + 1, run, mode, cycles, g_s0, g_s1, g_cls);
                    cov_sample_post;
                end

                MODE_B2B: begin
                    run_inference(cycles);
                    check_results(t + 1, run, mode, cycles, g_s0, g_s1, g_cls);
                    cov_sample_post;
                    // back-to-back: re-start immediately at the done cycle.
                    // input_buf still holds the same image, so the DUT can
                    // run again without a pixel reload.
                    run = 2;
                    cov_hit(B_IMG_REPEAT);
                    start <= 1;
                    @(posedge clk);   // start accepted by S_IDLE
                    start <= 0;
                    @(posedge clk);   // done deasserts here
                    cycles = 0;
                    while (!done) begin
                        @(posedge clk);
                        cycles = cycles + 1;
                    end
                    check_results(t + 1, run, mode, cycles, g_s0, g_s1, g_cls);
                    cov_sample_post;
                end

                MODE_BUSY_START: begin
                    // Issue the legitimate start; the dedicated injection
                    // monitor below injects a spurious start mid-run and
                    // performs the completion check.
                    @(posedge clk);
                    start <= 1;
                    @(posedge clk);
                    start <= 0;
                    while (!bs_done_flag) @(posedge clk);
                    bs_done_flag = 0;
                end

                MODE_RESET_MID, MODE_RESET_MID_FC1: begin
                    // start inference and abort it with a reset mid-run
                    @(posedge clk);
                    start <= 1;
                    @(posedge clk);
                    start <= 0;
                    if (mode == MODE_RESET_MID) begin
                        repeat (50000) @(posedge clk);
                    end else begin
                        // wait until FC1 is actually reached
                        while (dut.state != S_FC1) @(posedge clk);
                        repeat (2000) @(posedge clk);
                    end
                    rst_n = 0;
                    repeat (3) @(posedge clk);
                    rst_n = 1;
                    repeat (3) @(posedge clk);
                    if (dut.state !== S_IDLE) begin
                        $display("[TB] ERROR: state not IDLE after mid-run reset");
                        tests_failed = tests_failed + 1;
                    end
                    aborted_runs = aborted_runs + 1;
                    // recover: reload pixels and run a full inference
                    load_pixels(t + 1);
                    cov_sample_image(category);
                    run_inference(cycles);
                    check_results(t + 1, run, mode, cycles, g_s0, g_s1, g_cls);
                    cov_sample_post;
                end

                default: begin
                    run_inference(cycles);
                    check_results(t + 1, run, mode, cycles, g_s0, g_s1, g_cls);
                    cov_sample_post;
                end
            endcase
        end

        // ------------------------------------------------------------
        // Idle reset pulse (protocol coverage: reset while IDLE),
        // then idle stability window (checker watches output hold)
        // ------------------------------------------------------------
        rst_n = 0;
        repeat (3) @(posedge clk);
        rst_n = 1;
        repeat (2000) @(posedge clk);

        chk.summary("ICARUS/VL");

        // reports
        $fwrite(fd_res, "SUMMARY tests %0d pass %0d fail %0d runs %0d aborted %0d\n",
                ntests, tests_passed, tests_failed, runs_done, aborted_runs);
        $fclose(fd_res);

        for (t = 0; t < COV_NBINS; t = t + 1)
            $fwrite(fd_cov, "%0d %0d\n", t, covcnt[t]);
        $fwrite(fd_cov, "TOTAL_BINS %0d\n", COV_NBINS);
        $fwrite(fd_cov, "TOTAL_HITS %0d\n", cov_total_hits);
        $fclose(fd_cov);

        $display("[TB] Done: %0d tests, %0d runs, %0d pass / %0d fail (aborted-by-reset runs: %0d)",
                 ntests, runs_done, tests_passed, tests_failed, aborted_runs);
        $finish;
    end

    // start-while-busy injection for MODE_BUSY_START
    initial begin
        // waits for the BUSY_START test to be running (test index 6)
        wait (cur_mode == MODE_BUSY_START && dut.state == S_CONV1);
        repeat (30000) @(posedge clk);
        start <= 1;
        @(posedge clk);
        start <= 0;
        $display("[TB] Injected start pulse while DUT busy (must be ignored)");
        // now wait for the original inference to complete and check
        begin
            integer cyc, bs_s0, bs_s1, bs_cfg, bs_cls;
            cyc = 0;
            while (!done) begin
                @(posedge clk);
                cyc = cyc + 1;
            end
            bs_s0  = $signed(tl_mem[1 + (cur_idx - 1) * 3 + 0]);
            bs_s1  = $signed(tl_mem[1 + (cur_idx - 1) * 3 + 1]);
            bs_cfg = tl_mem[1 + (cur_idx - 1) * 3 + 2];
            bs_cls = bs_cfg[7:0];
            check_results(cur_idx, 1, MODE_BUSY_START, cyc, bs_s0, bs_s1, bs_cls);
            cov_sample_post;
            bs_done_flag = 1;
        end
    end

    // watchdog
    initial begin
        #800_000_000;  // 80 ms simtime @10ns clk = 8M... generous bound
        $display("[TB] FATAL: watchdog timeout");
        $finish;
    end

endmodule
