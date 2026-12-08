# Single-clock legacy baseline. Values are design constraints in ns and pF.
create_clock -name clk -period $::env(CLOCK_PERIOD) [get_ports clk]
set_clock_uncertainty 0.200 [get_clocks clk]
set_clock_transition 0.150 [get_clocks clk]

# External asynchronous signals terminate at the reset and UART synchronizers.
set_false_path -from [get_ports {rst_n uart_rx}]

set_output_delay -clock clk -max 2.000 [get_ports {uart_tx irq_out}]
set_output_delay -clock clk -min 0.000 [get_ports {uart_tx irq_out}]
set_load 0.005 [get_ports {uart_tx irq_out}]
