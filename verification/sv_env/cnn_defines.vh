//============================================================================
// cnn_defines.vh -- Shared defines for the CNN Plant Health Accelerator
//                   verification environment (must match the DUT).
//============================================================================
`ifndef CNN_DEFINES_VH
`define CNN_DEFINES_VH

// FSM state encodings (rtl/industrial_rolled/cnn_top_industrial.v)
localparam [3:0] S_IDLE   = 4'd0;
localparam [3:0] S_CONV1  = 4'd1;
localparam [3:0] S_POOL1  = 4'd2;
localparam [3:0] S_CONV2  = 4'd3;
localparam [3:0] S_POOL2  = 4'd4;
localparam [3:0] S_FC1    = 4'd5;
localparam [3:0] S_FC2    = 4'd6;
localparam [3:0] S_ARGMAX = 4'd7;
localparam [3:0] S_DONE   = 4'd8;
localparam [3:0] S_NUM    = 4'd9;

// Geometry
localparam TOTAL_PIXELS = 12288;   // 64x64x3
localparam FC1_ROM_DEPTH = 262144;

// Deterministic inference latency of the rolled architecture
// (measured and asserted every inference):
//   CONV1 8x4096x27 = 884736   (kw x kh x ic taps per output pixel = 27)
//   POOL1 8x32x32   =   8192
//   CONV2 16x1024x72 = 1179648
//   POOL2 16x16x16  =   4096
//   FC1   64x4097   = 262208
//   FC2   2x65      =    130
//   ARGMAX 1 + DONE 1 =      2
//   total = 2339012 cycles
localparam EXPECTED_LATENCY = 2339012;
localparam LATENCY_TOL      = 4;        // guarded tolerance (must be exact)

// Reset recovery watchdog
localparam LATENCY_MAX = 3000000;

// Test modes
localparam [3:0] MODE_NORMAL       = 4'd0;
localparam [3:0] MODE_RESET_MID    = 4'd1;  // reset asserted during CONV1
localparam [3:0] MODE_RESET_MID_FC1= 4'd2;  // reset asserted during FC1
localparam [3:0] MODE_BUSY_START   = 4'd3;  // start pulse injected while busy
localparam [3:0] MODE_B2B          = 4'd4;  // back-to-back re-run at done

`endif // CNN_DEFINES_VH
