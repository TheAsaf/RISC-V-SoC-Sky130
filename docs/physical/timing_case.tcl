# Replay the same launch/capture endpoint pair on a recovered checkpoint.
set out $::env(CDC_OUT)
read_db $out/routed.odb
read_liberty $::env(SKY130_SC_LIB)
read_liberty $::env(SRAM_LIB)
read_sdc openlane/soc/soc_top.sdc
read_spef $out/routed.spef
set_propagated_clock [all_clocks]
set launch [get_pins $::env(TIMING_START)]
set capture [get_pins $::env(TIMING_END)]
if {[llength $launch] != 1 || [llength $capture] != 1} {
    error "timing-case endpoints did not resolve to unique pins"
}
report_checks -from $launch -to $capture -path_delay max -format full_clock_expanded \
    -fields {slew cap fanout input_pins} -digits 4 > $out/timing-case-setup.rpt
report_checks -from $launch -to $capture -path_delay min -format full_clock_expanded \
    -fields {slew cap fanout input_pins} -digits 4 > $out/timing-case-hold.rpt
