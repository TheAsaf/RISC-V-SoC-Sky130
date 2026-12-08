// The joined reset affects only the UART transport. Local readiness is
// exchanged after deassertion; the exchange also works with paused clocks.
module uart_reset_link (
    input wire sys_clk, uart_clk, sys_reset_n, uart_reset_n,
    output wire sys_local_n, uart_local_n, sys_online, uart_online
);
    wire transport_reset_n = sys_reset_n && uart_reset_n;
    wire uart_seen, sys_seen;
    reset_sync u_sys_reset (.clk(sys_clk), .arst_n(transport_reset_n), .reset_n(sys_local_n));
    reset_sync u_uart_reset (.clk(uart_clk), .arst_n(transport_reset_n), .reset_n(uart_local_n));
    cdc_sync u_seen_uart (.clk(sys_clk), .reset_n(sys_local_n),
                         .async_data(uart_local_n), .data(uart_seen));
    cdc_sync u_seen_sys (.clk(uart_clk), .reset_n(uart_local_n),
                        .async_data(sys_local_n), .data(sys_seen));
    assign sys_online = sys_local_n && uart_seen;
    assign uart_online = uart_local_n && sys_seen;
endmodule
