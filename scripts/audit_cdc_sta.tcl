proc audit_cdc_sta {} {
    global cdc_gray_paths cdc_scalar_paths cdc_payload_paths cdc_budget rx_pad_stage rx_pad_d rx_local_d
    if {[llength [all_clocks]] != 2 || [llength $cdc_gray_paths] != 20} {
        error "expected two clocks and twenty Gray-bit paths"
    }
    puts "CDC clock periods [get_property [get_clocks clk] period] [get_property [get_clocks uart_clk] period]"
    foreach path $cdc_gray_paths {
        lassign $path name launch first meta second
        puts "CDC_GRAY_BEGIN $name budget_ns=$cdc_budget"
        foreach delay {max min} {
            if {![llength [find_timing_paths -from $launch -to $first -path_delay $delay]]} {
                error "Gray path is masked or unconstrained ($delay): $name"
            }
            report_checks -from $launch -to $first -path_delay $delay -format full_clock_expanded -digits 4
        }
        if {![llength [find_timing_paths -from $meta -to $second -path_delay max]]} {
            error "Gray synchronizer second stage is masked or unconstrained: $name"
        }
        puts "CDC_GRAY_END $name"
    }
    foreach path $cdc_scalar_paths {
        lassign $path name launch first meta second
        if {[llength [find_timing_paths -from $launch -to $first -path_delay max]] ||
            ![llength [find_timing_paths -from $meta -to $second -path_delay max]]} {
            error "scalar exception or second-stage timing is wrong: $name"
        }
        puts "PASS scalar first stage cut and second stage timed: $name"
    }
    if {[llength [find_timing_paths -from [get_ports uart_rx] -to $rx_pad_d -path_delay max]] ||
        ![llength [find_timing_paths -from $rx_pad_stage -to $rx_local_d -path_delay max]]} {
        error "UART RX pad synchronizer exception is wrong"
    }
    puts "PASS UART RX pad first stage cut and second stage timed"
    foreach bundle $cdc_payload_paths {
        lassign $bundle name launches dest
        puts "CDC_BUNDLE_BEGIN $name"
        foreach delay {max min} {
            if {![llength [find_timing_paths -from $launches -to $dest -path_delay $delay]]} {
                error "bundled data path is masked or unconstrained ($delay): $name"
            }
            report_checks -from $launches -to $dest -path_delay $delay -format full -digits 4
        }
        puts "CDC_BUNDLE_END $name"
    }
    puts "PASS both clocks, Gray max/min constraints, scalar exceptions and bundled-data paths"
}

if {[info exists ::env(CDC_READ_DB)]} {
    read_db $::env(CDC_READ_DB)
} else {
    read_lef $::env(SKY130_TECH_LEF)
    read_lef $::env(SKY130_SC_LEF)
    read_lef $::env(SRAM_LEF)
}
read_liberty $::env(SKY130_SC_LIB)
read_liberty $::env(SRAM_LIB)
if {![info exists ::env(CDC_READ_DB)]} {
    read_verilog $::env(MAPPED_VERILOG)
    link_design soc_top
}
read_sdc openlane/soc/soc_top.sdc
audit_cdc_sta
write_sdc $::env(CDC_OUT)/active.sdc

# Negative control, applied only after exporting the live design constraints.
set_clock_groups -asynchronous -group [get_clocks clk] -group [get_clocks uart_clk]
foreach path $cdc_gray_paths {
    lassign $path name launch first
    if {[llength [find_timing_paths -from $launch -to $first -path_delay max]]} {
        error "negative control failed to mask a Gray path: $name"
    }
}
puts "PASS negative control: a broad asynchronous clock group masked all 20 Gray paths"
