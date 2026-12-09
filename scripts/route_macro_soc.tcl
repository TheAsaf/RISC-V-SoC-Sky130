source scripts/place_macro_soc.tcl

set_routing_layers -signal met1-met4 -clock met3-met4
set_global_routing_layer_adjustment met1-met4 0.30
set report_dir $::env(CDC_OUT)
set grt_args [list -guide_file $report_dir/route.guide \
    -congestion_report_file $report_dir/congestion.rpt -congestion_iterations 50 -verbose]
if {$::env(ROUTE_STAGE) eq "baseline"} {
    global_route {*}$grt_args -allow_congestion
} else {
    global_route {*}$grt_args
    if {[info exists ::env(PHASE6)]} {
        check_antennas -report_file $report_dir/before-repair-antenna.rpt
        repair_antennas sky130_fd_sc_hd__diode_2 -iterations 5 -ratio_margin $::env(ANTENNA_MARGIN_PERCENT)
        if {[info exists ::env(ANTENNA_TARGETS)]} {
            source scripts/place_antenna_diodes.tcl
            global_route {*}$grt_args
        }
        verify_cdc_edges $direct_edges
        global_connect
        check_placement
        write_guides $report_dir/route.guide
    }
    write_db $report_dir/global.odb
    set iterations 3
    if {[info exists ::env(PHASE6)]} { set iterations $::env(DETAIL_ROUTE_END_ITER) }
    detailed_route -bottom_routing_layer met1 -top_routing_layer met4 \
        -output_drc $report_dir/drc.rpt -drc_report_iter_step 1 \
        -droute_end_iter $iterations -or_seed 42 -verbose 1
    puts "Router DRC markers: [detailed_route_num_drvs]"
    if {[info exists ::env(PHASE6)]} {
        filler_placement {sky130_fd_sc_hd__fill_8 sky130_fd_sc_hd__fill_4 sky130_fd_sc_hd__fill_2 sky130_fd_sc_hd__fill_1}
        global_connect
        check_power_grid -net VDD
        check_power_grid -net VSS
    }
    if {[info exists ::env(PHASE6)]} {
        set port_names {}
        foreach term [[ord::get_db_block] getBTerms] { lappend port_names [$term getName] }
        if {[llength $port_names] != [llength [lsort -unique $port_names]]} {
            error "routed database contains duplicate top-level ports"
        }
    }
    write_db $report_dir/routed.odb
    write_def $report_dir/routed.def
    write_verilog $report_dir/routed.v
    # The locked OpenROAD predates the design_is_routed Tcl command.
    set checked 0
    set unrouted {}
    foreach net [[ord::get_db_block] getNets] {
        if {[$net isSpecial] || [$net getSigType] in {POWER GROUND}} { continue }
        set endpoints [expr {[llength [$net getITerms]] + [llength [$net getBTerms]]}]
        if {$endpoints < 2} { continue }
        incr checked
        if {[$net getWire] eq "NULL"} { lappend unrouted [$net getName] }
    }
    puts "Route database: $checked multi-terminal signal nets, [llength $unrouted] without wires"
    if {$checked == 0 || [llength $unrouted] != 0} {
        error "detailed routing did not wire all multi-terminal signal nets: $unrouted"
    }
    puts "PASS full macro-reg detailed route"
    if {[info exists ::env(PHASE6)]} { source scripts/report_phase6.tcl }
}
