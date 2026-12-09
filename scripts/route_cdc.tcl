# Place the complete macro-reg SoC and detail-route the synchronizer
# data nets with the surrounding cells, macro and PDN in the database.
source scripts/place_macro_soc.tcl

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
