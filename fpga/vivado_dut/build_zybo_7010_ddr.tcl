#=============================================================================
# Vivado 2026.1 OOC Full Impl for Zybo Z10 (xc7z010clg400-1)
# Uses exact cnn_top_industrial + ALL 5 activation BRAMs (38/60 RAMB36E1 = 63.3%)
# with fc1_weight_rom (64 RAMB36) externalized to PS DDR3 over AXI.
#=============================================================================
set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize [file join $script_dir "../.."]]
set out_dir    [file join $script_dir "outputs_7010"]
file mkdir $out_dir

set part "xc7z010clg400-1"
set top  "cnn_top_industrial_7010_ddr"

read_verilog [list     [file join $script_dir "cnn_top_industrial_7010_ddr.v"]     [file join $script_dir "cnn_memories_fpga.v"] ]
read_mem [glob -nocomplain [file join $repo_root "sim/weights/mem/*.mem"]]

synth_design -top $top -part $part -mode out_of_context
create_clock -name clk -period 40.000 [get_ports clk]
write_checkpoint -force [file join $out_dir "post_synth_7010.dcp"]

opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force [file join $out_dir "post_route_7010.dcp"]

report_utilization -hierarchical -file [file join $out_dir "impl_utilization_7010.rpt"]
report_timing_summary -file [file join $out_dir "impl_timing_7010.rpt"]
report_power -file [file join $out_dir "impl_power_7010.rpt"]
report_route_status -file [file join $out_dir "impl_route_status_7010.rpt"]

# Export real placed site coordinates for PNG
set fh [open [file join $out_dir "placed_cells_7010.csv"] w]
puts $fh "ref,hier,site"
foreach ref {RAMB36E1 DSP48E1} {
    foreach c [get_cells -hierarchical -filter "REF_NAME == $ref && IS_PRIMITIVE == 1"] {
        puts $fh "$ref,$c,[get_property SITE $c]"
    }
}
foreach c [get_cells -hierarchical -filter "REF_NAME =~ FD* && IS_PRIMITIVE == 1"] {
    puts $fh "FF,$c,[get_property SITE $c]"
}
foreach c [get_cells -hierarchical -filter "REF_NAME =~ LUT* && IS_PRIMITIVE == 1"] {
    puts $fh "LUT,$c,[get_property SITE $c]"
}
close $fh
puts "=== ZYBO_7010_IMPL_COMPLETE ==="
exit 0
