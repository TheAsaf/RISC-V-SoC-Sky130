# Extract actual detailed-route parasitics and report both timing senses at TT/nom.
set out $::env(CDC_OUT)
define_process_corner -ext_model_index 0 nom
extract_parasitics -ext_model_file $::env(CDC_RCX_RULES)
write_spef $out/routed.spef
read_spef $out/routed.spef
set_propagated_clock [all_clocks]
write_sdc $out/active.sdc
report_checks -path_delay max -format full_clock_expanded -fields {slew cap fanout input_pins nets} -group_path_count 3 > $out/setup.rpt
report_checks -path_delay min -format full_clock_expanded -fields {slew cap fanout input_pins nets} -group_path_count 3 > $out/hold.rpt
check_setup -verbose > $out/constraint-coverage.rpt
foreach sense {max min} {
    report_worst_slack -$sense
    report_tns -$sense
}
report_clock_skew -setup > $out/clock-skew-setup.rpt
report_clock_skew -hold > $out/clock-skew-hold.rpt
check_antennas -report_file $out/antenna.rpt
