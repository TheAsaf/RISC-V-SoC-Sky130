# Scope asynchronous exceptions to first-stage scalar inputs. Gray
# pointers and bundled payloads have explicit datapath constraints.
proc cdc_nets {stem {indices 1}} {
    set escaped [string map {. {\.}} $stem]
    set pattern [format {^%s(\[[0-9]+\]){0,%d}$} $escaped $indices]
    set nets [get_nets -quiet -regexp $pattern]
    if {![llength $nets]} { error "CDC net not found: $stem" }
    set named {}
    foreach net $nets { lappend named [list [get_full_name $net] $net] }
    set ordered {}
    foreach item [lsort -dictionary -index 0 $named] { lappend ordered [lindex $item 1] }
    return $ordered
}

proc cdc_cell_for_net {net} {
    set drivers {}
    foreach pin [get_pins -of_objects $net] {
        if {[get_property $pin direction] eq "output"} { lappend drivers $pin }
    }
    if {[llength $drivers] != 1} { error "expected one CDC driver: [get_full_name $net]" }
    return [lindex [get_cells -of_objects $drivers] 0]
}

proc cdc_d {cell} {
    set pin [get_pins -quiet [get_full_name $cell]/D]
    if {[llength $pin] != 1} { error "CDC stage has no D pin: [get_full_name $cell]" }
    return [lindex $pin 0]
}

proc cdc_chain {source meta settled width} {
    set src_nets [cdc_nets $source]
    set meta_nets [cdc_nets $meta]
    set settled_nets [cdc_nets $settled]
    if {[llength $src_nets] != $width || [llength $meta_nets] != $width ||
        [llength $settled_nets] != $width} { error "CDC chain width mismatch for $source" }
    set paths {}
    foreach src_net $src_nets meta_net $meta_nets local_net $settled_nets {
        set src_cell [cdc_cell_for_net $src_net]
        set meta_cell [cdc_cell_for_net $meta_net]
        set local_cell [cdc_cell_for_net $local_net]
        set first [cdc_d $meta_cell]
        set second [cdc_d $local_cell]
        if {[get_full_name [get_nets -of_objects $first]] ne [get_full_name $src_net] ||
            [get_full_name [get_nets -of_objects $second]] ne [get_full_name $meta_net]} {
            error "CDC synchronizer is missing a direct data edge at [get_full_name $src_net]"
        }
        lappend paths [list [get_full_name $src_net] $src_cell $first $meta_cell $second]
    }
    return $paths
}

set cdc_base u_apb.u_uart
set cdc_budget [expr {min($::env(CLOCK_PERIOD), $uart_period)}]
set cdc_gray_paths {}
foreach {source receiver} {
    u_tx_fifo.wr_gray u_tx_fifo.u_wr_seen
    u_tx_fifo.rd_gray u_tx_fifo.u_rd_seen
    u_rx_fifo.wr_gray u_rx_fifo.u_wr_seen
    u_rx_fifo.rd_gray u_rx_fifo.u_rd_seen
    tx_sent_gray u_sent_seen
} {
    foreach path [cdc_chain $cdc_base.$source $cdc_base.$receiver.sync_meta $cdc_base.$receiver.sync_local 4] {
        lassign $path net source_cell first_d
        # Both ends are real STA start/end points. The common max bound at
        # the faster period plus a nonnegative min bound limits bus skew.
        set_max_delay -ignore_clock_latency -from $source_cell -to $first_d $cdc_budget
        set_min_delay -ignore_clock_latency -from $source_cell -to $first_d 0
        lappend cdc_gray_paths $path
    }
}

set cdc_scalar_paths {}
foreach {source receiver} {
    u_link.u_sys_reset.reset_local u_link.u_seen_sys
    u_link.u_uart_reset.reset_local u_link.u_seen_uart
    u_cfg.req u_cfg.u_req
    u_cfg.ack u_cfg.u_ack
    u_events.u_mailbox.req u_events.u_mailbox.u_req
    u_events.u_mailbox.ack u_events.u_mailbox.u_ack
    u_rx.g_rearm.idle_seen u_rx_armed
    sys_transport_online u_online_sync
} {
    set path [lindex [cdc_chain $cdc_base.$source $cdc_base.$receiver.sync_meta $cdc_base.$receiver.sync_local 1] 0]
    lassign $path net source_cell first_d
    set_false_path -to $first_d
    lappend cdc_scalar_paths $path
}
set rx_pad_stage [cdc_cell_for_net [lindex [cdc_nets $cdc_base.u_rx.rx_meta] 0]]
set rx_pad_d [cdc_d $rx_pad_stage]
set rx_local_d [cdc_d [cdc_cell_for_net [lindex [cdc_nets $cdc_base.u_rx.rx_sync] 0]]]
set_false_path -from [get_ports uart_rx] -to $rx_pad_d

set cdc_payload_paths {}
foreach {stem destination} {
    u_tx_fifo.storage uart_clk
    u_rx_fifo.storage clk
    u_cfg.payload uart_clk
    u_events.u_mailbox.payload clk
} {
    set cells {}
    foreach net [cdc_nets $cdc_base.$stem 2] { lappend cells [cdc_cell_for_net $net] }
    set clock [get_clocks $destination]
    set_max_delay -ignore_clock_latency -from $cells -to $clock $cdc_budget
    set_min_delay -ignore_clock_latency -from $cells -to $clock 0
    lappend cdc_payload_paths [list $stem $cells $clock]
}
