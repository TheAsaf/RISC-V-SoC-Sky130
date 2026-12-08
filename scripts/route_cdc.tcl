# Route one macro-reg build to inspect the real synchronizer placement and
# wires. This phase does not sweep physical constraints or close SoC timing.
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

set_routing_layers -signal met1-met4 -clock met3-met4
set_global_routing_layer_adjustment met1-met4 0.30
global_route -guide_file $::env(CDC_OUT)/route.guide -congestion_iterations 50
write_db $::env(CDC_OUT)/global.odb
detailed_route -output_drc $::env(CDC_OUT)/drc.rpt -droute_end_iter 20 -verbose 1
if {![design_is_routed]} { error "detailed route left signal nets open" }
write_db $::env(CDC_OUT)/routed.odb
write_verilog $::env(CDC_OUT)/routed.v

define_process_corner -ext_model_index 0 nom
extract_parasitics -ext_model_file $::env(CDC_RCX_RULES)
write_spef $::env(CDC_OUT)/routed.spef
puts "PASS detailed route and nominal parasitic extraction"
