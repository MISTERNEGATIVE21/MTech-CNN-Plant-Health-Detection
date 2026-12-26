#=============================================================================
# Vivado 2026.1 Non-Project Flow: Synth -> Impl -> Bitstream for
# cnn_industrial_zedboard_top (ZedBoard xc7z020clg484-1, 100->50 MHz)
#=============================================================================
set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize [file join $script_dir "../.."]]
set out_dir    [file join $script_dir "outputs"]
file mkdir $out_dir

set part "xc7z020clg484-1"
set top  "cnn_industrial_zedboard_top"

read_verilog [list     [file join $script_dir "cnn_industrial_zedboard_top.v"]     [file join $script_dir "cnn_top_industrial_fpga.v"]     [file join $script_dir "cnn_memories_fpga.v"]     [file join $script_dir "fc1_weight_rom_fpga.v"] ]
read_xdc [file join $script_dir "zedboard_industrial.xdc"]

# Load weight .mem files so Vivado initializes BRAMs & ROMs
set mem_files [glob -nocomplain [file join $repo_root "sim/weights/mem/*.mem"]]
if {[llength $mem_files] > 0} {
    read_mem $mem_files
}

puts "=== [1/4] SYNTHESIS ==="
synth_design -top $top -part $part
write_checkpoint -force [file join $out_dir "post_synth.dcp"]
report_utilization -hierarchical -file [file join $out_dir "synth_utilization.rpt"]
report_timing_summary -file [file join $out_dir "synth_timing.rpt"]

puts "=== [2/4] OPT & PLACE ==="
opt_design
place_design
phys_opt_design

puts "=== [3/4] ROUTE ==="
route_design
write_checkpoint -force [file join $out_dir "post_route.dcp"]
report_utilization -hierarchical -file [file join $out_dir "impl_utilization.rpt"]
report_timing_summary -file [file join $out_dir "impl_timing.rpt"]
report_power -file [file join $out_dir "impl_power.rpt"]
report_drc -file [file join $out_dir "impl_drc.rpt"]
report_route_status -file [file join $out_dir "impl_route_status.rpt"]
report_clock_utilization -file [file join $out_dir "impl_clock_util.rpt"]

puts "=== [4/4] WRITE BITSTREAM ==="
write_bitstream -force [file join $out_dir "cnn_industrial_zedboard.bit"]

puts "=== VIVADO_FULL_FLOW_COMPLETE ==="
exit 0
