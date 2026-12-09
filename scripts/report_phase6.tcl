# Extract actual detailed-route parasitics and report both timing senses at TT/nom.
set out $::env(CDC_OUT)
define_process_corner -ext_model_index 0 nom
extract_parasitics -ext_model_file $::env(CDC_RCX_RULES)
write_spef $out/routed.spef
read_spef $out/routed.spef
set_propagated_clock [all_clocks]
# Preserve the exact named path from the first 25 MHz routed checkpoint.
set launch [get_pins -quiet _27893_/Q]
set capture [get_pins -quiet _27526_/D]
if {[llength $launch] == 1 && [llength $capture] == 1} {
    foreach sense {max min} {
        report_checks -from $launch -to $capture -path_delay $sense -format full_clock_expanded \
            -fields {slew cap fanout input_pins} -digits 4 > $out/timing-case-$sense.rpt
    }
}
write_sdc $out/active.sdc
report_checks -path_delay max -format full_clock_expanded -fields {slew cap fanout input_pins} -group_count 5 -digits 4 > $out/setup.rpt
report_checks -path_delay min -format full_clock_expanded -fields {slew cap fanout input_pins} -group_count 5 -digits 4 > $out/hold.rpt
check_setup -verbose > $out/constraint-coverage.rpt
foreach sense {max min} {
    report_worst_slack -$sense -digits 4
    puts "tns $sense [sta::format_time [sta::total_negative_slack_cmd $sense] 4]"
}
report_clock_skew -setup > $out/clock-skew-setup.rpt
report_clock_skew -hold > $out/clock-skew-hold.rpt
report_design_area
puts "FINAL_ANTENNA_CHECK"
check_antennas -report_file $out/antenna.rpt
