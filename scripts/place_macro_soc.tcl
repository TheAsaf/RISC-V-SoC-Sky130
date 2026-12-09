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
