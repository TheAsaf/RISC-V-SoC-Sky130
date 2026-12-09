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
    write_db $report_dir/global.odb
    detailed_route -output_drc $report_dir/drc.rpt -droute_end_iter 64 -verbose 1
    if {![design_is_routed]} { error "detailed route left signal nets open" }
    if {[file size $report_dir/drc.rpt] != 0} { error "detailed route left router violations" }
    write_db $report_dir/routed.odb
    write_def $report_dir/routed.def
    write_verilog $report_dir/routed.v
    puts "PASS full macro-reg detailed route"
}
