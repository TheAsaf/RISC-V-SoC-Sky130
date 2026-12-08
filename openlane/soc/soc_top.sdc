# Both clock inputs are independent. CLOCK_PERIOD and UART_CLOCK_PERIOD
# are in ns. The default UART clock matches the RTL's default baud divisor.
set uart_period 20.0
if {[info exists ::env(UART_CLOCK_PERIOD)]} { set uart_period $::env(UART_CLOCK_PERIOD) }
create_clock -name clk -period $::env(CLOCK_PERIOD) [get_ports clk]
create_clock -name uart_clk -period $uart_period [get_ports uart_clk]
foreach clock {clk uart_clk} {
    set_clock_uncertainty 0.200 [get_clocks $clock]
    set_clock_transition 0.150 [get_clocks $clock]
}
set_false_path -from [get_ports {rst_n uart_rst_n}]
foreach {clock port} {clk irq_out uart_clk uart_tx} {
    set_output_delay -clock $clock -max 2.000 [get_ports $port]
    set_output_delay -clock $clock -min 0.000 [get_ports $port]
    set_load 0.005 [get_ports $port]
}
set cdc_include [file join [file dirname [info script]] cdc.sdc]
if {![file isfile $cdc_include] && [info exists ::env(DESIGN_DIR)]} {
    set cdc_include [file join $::env(DESIGN_DIR) cdc.sdc]
}
if {![file isfile $cdc_include]} {
    set cdc_include [file join [pwd] openlane soc cdc.sdc]
}
source $cdc_include
