# Place the complete macro-reg SoC and detail-route the synchronizer
# data nets with the surrounding cells, macro and PDN in the database.
set_thread_count 4
source scripts/phase2_floorplan.tcl

cut_rows -halo_width_x 4 -halo_width_y 4
set_wire_rc -signal -layer met2
set_wire_rc -clock -layer met3
foreach pin {LO HI} {
    repair_tie_fanout -separation 0 sky130_fd_sc_hd__conb_1/$pin
}

set block [ord::get_db_block]
foreach net [$block getNets] {
    # Tie-cell signal nets may inherit the supply type from the mapped
    # constants. Only special VDD/VSS nets belong in the PDN.
    if {![$net isSpecial] && [$net getSigType] in {POWER GROUND}} {
        $net setSigType SIGNAL
    }
}
global_placement -density 0.50
detailed_placement
check_placement
clock_tree_synthesis -root_buf sky130_fd_sc_hd__clkbuf_8 \
    -buf_list {sky130_fd_sc_hd__clkbuf_4 sky130_fd_sc_hd__clkbuf_8}
detailed_placement
check_placement

set nets {}
foreach path [concat $cdc_gray_paths $cdc_scalar_paths] {
    lassign $path name launch first meta second
    foreach pin [list $first $second] {
        lappend nets [get_full_name [get_nets -of_objects $pin]]
    }
}
foreach pin [list $rx_pad_d $rx_local_d] {
    lappend nets [get_full_name [get_nets -of_objects $pin]]
}
set nets [lsort -unique $nets]
puts "CDC_ROUTE_SCOPE [llength $nets] synchronizer data nets"
set_routing_layers -signal met1-met4 -clock met3-met4
set_nets_to_route $nets
global_route -guide_file $::env(CDC_OUT)/route.guide -congestion_iterations 20
detailed_route -output_drc $::env(CDC_OUT)/drc.rpt -droute_end_iter 20 -verbose 1
if {[file size $::env(CDC_OUT)/drc.rpt] != 0} {
    error "CDC detail routing has remaining router violations"
}
write_db $::env(CDC_OUT)/routed.odb
write_verilog $::env(CDC_OUT)/routed.v

define_process_corner -ext_model_index 0 nom
extract_parasitics -ext_model_file $::env(CDC_RCX_RULES)
write_spef $::env(CDC_OUT)/routed.spef
puts "PASS targeted CDC detailed routing and nominal parasitic extraction"
