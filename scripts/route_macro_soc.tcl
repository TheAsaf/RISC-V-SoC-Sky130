source scripts/place_macro_soc.tcl

set_routing_layers -signal met1-met4 -clock met3-met4
set_global_routing_layer_adjustment met1-met4 0.30
set report_dir $::env(CDC_OUT)
set grt_args [list -guide_file $report_dir/route.guide \
    -congestion_report_file $report_dir/congestion.rpt -congestion_iterations 50 -verbose]
global_route {*}$grt_args -allow_congestion
write_db $report_dir/global.odb
