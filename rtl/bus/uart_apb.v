module uart_apb #(
    parameter CLKS_PER_BIT = 434,
    parameter ENABLE_DMA = 0
) (
    input wire clk, rst_n, uart_clk, uart_rst_n,
    input wire [31:0] paddr, pwdata,
    input wire psel, penable, pwrite,
    input wire [3:0] pstrb,
    output wire pready, pslverr,
    output wire [31:0] prdata,
    input wire uart_rx,
    output wire uart_tx, irq, online,
    input wire own_rx, own_tx, dma_rx_ready, dma_tx_valid,
    input wire [7:0] dma_tx_data,
    output wire dma_rx_valid, dma_tx_ready, tx_idle,
    output wire [7:0] dma_rx_data
);
    wire access = psel && penable && rst_n;
    wire selected = paddr[31:4] == 28'h2000000;
    wire conflict;
    generate if (ENABLE_DMA != 0) begin : g_dma
        dma_uart_mux u_mux (.own_rx(own_rx), .own_tx(own_tx), .pwrite(pwrite),
                           .reg_index(paddr[3:2]), .conflict(conflict));
    end else begin : g_cpu
        assign conflict = 0;
    end endgenerate
    wire [1:0] index = paddr[3:2];
    wire offline = !online && ((pwrite && pstrb[0] && (index == 0 || index == 3)) ||
                                (!pwrite && index == 1));
    wire wen = access && selected && !conflict && !offline && pwrite && pstrb[0];
    wire ren = access && selected && !conflict && !offline && !pwrite;
    wire [7:0] byte_data;
    wire uart_ready;
    assign pready = access && (!(wen || ren) || uart_ready);
    assign pslverr = pready && (!selected || conflict || offline);
    assign prdata = {24'b0, byte_data};

    uart_cdc_bridge #(.CLKS_PER_BIT(CLKS_PER_BIT), .DMA_STREAMS(ENABLE_DMA)) u_uart (
        .clk(clk), .rst_n(rst_n), .uart_clk(uart_clk), .uart_rst_n(uart_rst_n), .addr(index),
        .wdata(pwdata[7:0]), .rdata(byte_data), .wen(wen), .ren(ren), .ready(uart_ready),
        .uart_rx(uart_rx), .uart_tx(uart_tx), .irq(irq), .tx_idle(tx_idle), .online(online),
        .dma_rx_owned(own_rx), .dma_tx_owned(own_tx), .dma_rx_ready(dma_rx_ready),
        .dma_tx_valid(dma_tx_valid), .dma_tx_data(dma_tx_data), .dma_rx_valid(dma_rx_valid),
        .dma_tx_ready(dma_tx_ready), .dma_rx_data(dma_rx_data)
    );
endmodule
