// Byte-register UART with accepted bus requests and independent TX/RX FIFOs.
module uart_top #(
    parameter CLKS_PER_BIT = 868,
    parameter FIFO_DEPTH = 8,
    parameter DMA_STREAMS = 0
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [2:0] addr,
    input  wire [7:0] wdata,
    output reg  [7:0] rdata,
    input  wire       wen,
    input  wire       ren,
    output wire       ready,
    input  wire       uart_rx,
    output wire       uart_tx,
    output wire       irq,
    input  wire       dma_rx_owned, dma_tx_owned,
    input  wire       dma_rx_ready, dma_tx_valid,
    input  wire [7:0] dma_tx_data,
    output wire       dma_rx_valid, dma_tx_ready,
    output wire [7:0] dma_rx_data,
    output wire       tx_idle
);
    localparam [2:0] REG_TX_DATA = 0, REG_RX_DATA = 1, REG_STATUS = 2, REG_CTRL = 3;

    reg parity_en, parity_odd, irq_en;
    reg [2:0] errors;
    wire fifo_full, fifo_empty, tx_busy;
    wire [7:0] tx_data;
    wire tx_request = wen && addr == REG_TX_DATA;
    wire tx_take = rst_n && !fifo_empty && !tx_busy;
    assign ready = rst_n && (!tx_request || !fifo_full || tx_take);
    wire accept = (wen || ren) && ready;
    wire streaming_tx = DMA_STREAMS != 0 && dma_tx_owned;
    wire streaming_rx = DMA_STREAMS != 0 && dma_rx_owned;
    assign dma_tx_ready = streaming_tx && rst_n && (!fifo_full || tx_take);
    assign tx_idle = fifo_empty && !tx_busy;

    sync_fifo #(.DATA_WIDTH(8), .DEPTH(FIFO_DEPTH)) u_tx_fifo (
        .clk(clk), .rst_n(rst_n), .wr_en(streaming_tx ? (dma_tx_valid && dma_tx_ready) : (accept && tx_request)),
        .wr_data(streaming_tx ? dma_tx_data : wdata),
        .rd_en(tx_take), .rd_data(tx_data), .full(fifo_full), .empty(fifo_empty), .count()
    );

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(clk), .rst_n(rst_n), .tx_start(tx_take), .tx_data(tx_data),
        .parity_en(parity_en), .parity_odd(parity_odd),
        .tx(uart_tx), .tx_busy(tx_busy), .tx_done()
    );

    wire [7:0] rx_data_w, rx_head;
    wire rx_valid_w, frame_err_w, parity_err_w;
    wire rx_full, rx_empty;
    assign dma_rx_valid = streaming_rx && rst_n && !rx_empty;
    assign dma_rx_data = rx_head;
    wire rx_pop = streaming_rx ? (dma_rx_valid && dma_rx_ready) :
                                  (accept && ren && addr == REG_RX_DATA && !rx_empty);
    wire rx_overrun = rx_valid_w && rx_full && !rx_pop;
    wire [2:0] accepted_clear_mask = accept && wen && addr == REG_STATUS ? wdata[6:4] : 3'b0;
    wire [2:0] new_events = {rx_overrun, parity_err_w, frame_err_w};

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk(clk), .rst_n(rst_n), .rx(uart_rx), .parity_en(parity_en),
        .parity_odd(parity_odd), .rx_data(rx_data_w), .rx_valid(rx_valid_w),
        .frame_err(frame_err_w), .parity_err(parity_err_w), .armed()
    );

    sync_fifo #(.DATA_WIDTH(8), .DEPTH(8)) u_rx_fifo (
        .clk(clk), .rst_n(rst_n), .wr_en(rx_valid_w), .wr_data(rx_data_w),
        .rd_en(rx_pop), .rd_data(rx_head), .full(rx_full), .empty(rx_empty), .count()
    );

    always @(posedge clk) begin
        if (!rst_n) begin
            errors <= 0;
            {irq_en, parity_odd, parity_en} <= 0;
        end else begin
            errors <= (errors & ~accepted_clear_mask) | new_events;
            if (accept && wen && addr == REG_CTRL)
                {irq_en, parity_odd, parity_en} <= wdata[2:0];
        end
    end

    always @* begin
        case (addr)
            REG_RX_DATA: rdata = rx_empty ? 8'b0 : rx_head;
            REG_STATUS:  rdata = {rx_empty, errors, !rx_empty, fifo_full, fifo_empty, tx_busy};
            REG_CTRL:    rdata = {5'b0, irq_en, parity_odd, parity_en};
            default:     rdata = 0;
        endcase
    end

    assign irq = irq_en && !rx_empty && !streaming_rx;
endmodule
