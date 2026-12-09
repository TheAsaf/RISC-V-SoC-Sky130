# Compare the STA inputs to the original mapped CDC data nets.
proc verify_cdc_edges {edges} {
    foreach edge $edges {
        lassign $edge pin net
        if {[get_full_name [get_nets -of_objects $pin]] ne $net} {
            error "physical repair modified the CDC edge to [get_full_name $pin]"
        }
    }
}
set_thread_count 4
source scripts/phase2_floorplan.tcl

cut_rows -halo_width_x 4 -halo_width_y 4
if {[info exists ::env(PHASE6)]} {
    tapcell -distance 14 -tapcell_master sky130_fd_sc_hd__tapvpwrvgnd_1 \
        -endcap_master sky130_fd_sc_hd__decap_3
    # Generate row rails after row cutting so rails terminate at the macro.
    source openlane/soc/pdn_macro.tcl
    source scripts/check_macro_power.tcl
    write_def $::env(FLOORPLAN_DIR)/floorplan.def
}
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
set place_args {-density 0.50}
if {[info exists ::env(PHASE6)]} {
    set sites $::env(PLACEMENT_PADDING)
    set place_args [list -density $::env(PLACEMENT_DENSITY) -pad_left $sites -pad_right $sites]
    set_placement_padding -global -left $sites -right $sites
}
global_placement {*}$place_args
detailed_placement
check_placement
if {[info exists ::env(PHASE6)]} {
    set out $::env(CDC_OUT)
    # Probe buffers have met3–met5 supply pins outside their row rails.
    # The core grid powers standard-cell buffers through their met1 pins.
    set_dont_use [get_lib_cells */sky130_fd_sc_hd__probe*]
    # Keep the named crossing and interstage connections used by CDC STA.
    set direct_pins [list $rx_local_d]
    foreach path [concat $cdc_gray_paths $cdc_scalar_paths] {
        lassign $path name launch first meta second
        lappend direct_pins $first $second
    }
    set direct_edges {}
    foreach pin $direct_pins {
        set net [get_nets -of_objects $pin]
        lappend direct_edges [list $pin [get_full_name $net]]
        set_dont_touch $net
    }
    estimate_parasitics -placement
    report_checks -path_delay max -format full_clock_expanded -fields {slew cap fanout input_pins} \
        -group_count 5 > $out/placement-before-repair.rpt
    repair_design -slew_margin 15 -cap_margin 10 -max_utilization 65
    detailed_placement
    estimate_parasitics -placement
    report_checks -path_delay max -format full_clock_expanded -fields {slew cap fanout input_pins} \
        -group_count 5 > $out/placement-after-repair.rpt
}
clock_tree_synthesis -root_buf sky130_fd_sc_hd__clkbuf_8 \
    -buf_list {sky130_fd_sc_hd__clkbuf_4 sky130_fd_sc_hd__clkbuf_8}
detailed_placement
check_placement
if {[info exists ::env(PHASE6)]} {
    estimate_parasitics -placement
    set_propagated_clock [all_clocks]
    repair_timing -setup -max_buffer_percent 20 -max_utilization 65
    detailed_placement
    estimate_parasitics -placement
    repair_timing -hold -hold_margin $::env(HOLD_MARGIN_NS) -max_buffer_percent 20 -max_utilization 65
    detailed_placement
    check_placement
    verify_cdc_edges $direct_edges
    # Antenna repair may attach a diode in parallel to a preserved net.
    foreach pin $direct_pins { unset_dont_touch [get_nets -of_objects $pin] }
    # Rebuild the physical grid on the legalized cells and updated row boundaries.
    pdngen -ripup
    pdngen
    global_connect
    write_db $::env(CDC_OUT)/placed-power.odb
    check_power_grid -net VDD
    check_power_grid -net VSS
}
