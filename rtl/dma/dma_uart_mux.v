module dma_uart_mux (
    input wire own_rx, own_tx, pwrite,
    input wire [1:0] reg_index,
    output wire conflict
);
    assign conflict = (own_rx && !pwrite && reg_index == 1) ||
                      (own_tx && pwrite && reg_index == 0);
endmodule
