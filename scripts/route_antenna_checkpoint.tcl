set_thread_count 4
set out $::env(CDC_OUT)
read_db $::env(ANTENNA_INPUT_DB)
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
detailed_route -bottom_routing_layer met1 -top_routing_layer met4 \
    -output_drc $out/drc.rpt -drc_report_iter_step 1 \
    -droute_end_iter $::env(DETAIL_ROUTE_END_ITER) -or_seed 42 -verbose 1
puts "Router DRC markers: [detailed_route_num_drvs]"
source scripts/finish_antenna_route.tcl
