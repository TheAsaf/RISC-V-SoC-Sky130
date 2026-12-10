set_thread_count 4
set out $::env(CDC_OUT)
read_db $::env(ANTENNA_INPUT_DB)
read_liberty $::env(SKY130_SC_LIB)
read_liberty $::env(SRAM_LIB)
read_sdc openlane/soc/soc_top.sdc
remove_fillers
set_routing_layers -signal met1-met4 -clock met3-met4
set_global_routing_layer_adjustment met1-met4 0.30
add_global_connection -net VDD -pin_pattern {^(VPWR|VPB)$} -power
add_global_connection -net VSS -pin_pattern {^(VGND|VNB)$} -ground
repair_antennas sky130_fd_sc_hd__diode_2 -iterations 1 -ratio_margin $::env(ANTENNA_MARGIN_PERCENT)
global_connect
detailed_route -bottom_routing_layer met1 -top_routing_layer met4 \
    -output_drc $out/drc.rpt -drc_report_iter_step 1 \
    -droute_end_iter $::env(DETAIL_ROUTE_END_ITER) -or_seed 42 -verbose 1
puts "Router DRC markers: [detailed_route_num_drvs]"
source scripts/finish_antenna_route.tcl
