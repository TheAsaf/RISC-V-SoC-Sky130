module uart_apb #(
    parameter CLKS_PER_BIT = 434
) (
    input wire clk, rst_n,
    input wire [31:0] paddr, pwdata,
    input wire psel, penable, pwrite,
    input wire [3:0] pstrb,
    output wire pready, pslverr,
    output wire [31:0] prdata,
    input wire uart_rx,
    output wire uart_tx, irq
);
    wire access = psel && penable && rst_n;
    wire selected = paddr[31:4] == 28'h2000000;
    wire wen = access && selected && pwrite && pstrb[0];
    wire ren = access && selected && !pwrite;
    wire [7:0] byte_data;
    wire uart_ready;
    assign pready = access && (!(wen || ren) || uart_ready);
    assign pslverr = pready && !selected;
    assign prdata = {24'b0, byte_data};

    uart_top #(.CLKS_PER_BIT(CLKS_PER_BIT), .FIFO_DEPTH(8)) u_uart (
        .clk(clk), .rst_n(rst_n), .addr({1'b0, paddr[3:2]}),
        .wdata(pwdata[7:0]), .rdata(byte_data), .wen(wen), .ren(ren), .ready(uart_ready),
        .uart_rx(uart_rx), .uart_tx(uart_tx), .irq(irq)
    );
endmodule
