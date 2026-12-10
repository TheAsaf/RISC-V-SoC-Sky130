filler_placement {sky130_fd_sc_hd__fill_8 sky130_fd_sc_hd__fill_4 sky130_fd_sc_hd__fill_2 sky130_fd_sc_hd__fill_1}
global_connect
check_power_grid -net VDD
check_power_grid -net VSS
foreach net [[ord::get_db_block] getNets] {
    if {[$net isSpecial] || [$net getSigType] in {POWER GROUND}} { continue }
    if {[llength [$net getITerms]] + [llength [$net getBTerms]] >= 2 && [$net getWire] eq "NULL"} {
        error "antenna reroute left [$net getName] without wires"
    }
}
write_db $out/routed.odb
write_def $out/routed.def
set def_file [open $out/routed.def r]
set unexpected_li_segments [regexp -line -all {^[ \t]+(?:NEW|\+ ROUTED) li1 \([^)]+\) \([^)]+\)} [read $def_file]]
close $def_file
if {$unexpected_li_segments} {
    error "met1-minimum detailed route emitted $unexpected_li_segments li1 wire segments"
}
write_verilog $out/routed.v
source scripts/report_phase6.tcl
