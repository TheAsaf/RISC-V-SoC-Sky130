set_thread_count 4
set out $::env(CDC_OUT)
read_db $::env(ANTENNA_GLOBAL_DB)
read_liberty $::env(SKY130_SC_LIB)
read_liberty $::env(SRAM_LIB)
read_sdc openlane/soc/soc_top.sdc
add_global_connection -net VDD -pin_pattern {^(VPWR|VPB)$} -power
add_global_connection -net VSS -pin_pattern {^(VGND|VNB)$} -ground
source scripts/place_antenna_diodes.tcl
set_routing_layers -signal met1-met4 -clock met3-met4
set_global_routing_layer_adjustment met1-met4 0.30
global_route -guide_file $out/route.guide -congestion_report_file $out/congestion.rpt -congestion_iterations 50
write_db $out/global.odb
detailed_route -output_drc $out/drc.rpt -drc_report_iter_step 1 \
    -droute_end_iter $::env(DETAIL_ROUTE_END_ITER) -or_seed 42 -verbose 1
puts "Router DRC markers: [detailed_route_num_drvs]"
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
write_verilog $out/routed.v
source scripts/report_phase6.tcl
