// System-clock UART registers and DMA streams. Only the UART serializers,
// FIFO serial ports, and UART-side mailbox registers run on uart_clk.
module uart_cdc_bridge #(
    parameter CLKS_PER_BIT=434, DMA_STREAMS=1
) (
    input wire clk, rst_n, uart_clk, uart_rst_n,
    input wire [1:0] addr,
    input wire [7:0] wdata,
    input wire wen, ren,
    output reg [7:0] rdata,
    output wire ready, online,
    input wire uart_rx,
    output wire uart_tx, irq, tx_idle,
    input wire dma_rx_owned, dma_tx_owned, dma_rx_ready, dma_tx_valid,
    input wire [7:0] dma_tx_data,
    output wire dma_rx_valid, dma_tx_ready,
    output wire [7:0] dma_rx_data
);
    localparam [1:0] TX_DATA=0, RX_DATA=1, STATUS=2, CTRL=3;
    wire sys_local_n, uart_local_n, uart_online;
    (* keep = "true" *) wire sys_transport_online;
    wire transport_ready = online && sys_transport_online;
    // The joined reset immediately invalidates FIFO pointers. System-side
    // APB error completion and DMA abort use the clocked link notification.
    cdc_sync u_online_sync (.clk(clk), .reset_n(rst_n),
                            .async_data(sys_transport_online), .data(online));
    uart_reset_link u_link (
        .sys_clk(clk), .uart_clk(uart_clk), .sys_reset_n(rst_n), .uart_reset_n(uart_rst_n),
        .sys_local_n(sys_local_n), .uart_local_n(uart_local_n), .sys_online(sys_transport_online),
        .uart_online(uart_online)
    );

    reg irq_en;
    reg [1:0] parity_shadow;
    reg cfg_inflight;
    wire cfg_ready;
    wire [1:0] parity_uart;
    wire tx_request = wen && addr == TX_DATA;
    wire cfg_write = wen && addr == CTRL;
    wire cfg_send = transport_ready && cfg_write && !cfg_inflight && cfg_ready;
    wire tx_full, tx_empty_sys, tx_empty_uart;
    wire [7:0] tx_data;
    wire serial_busy, serial_done, tx_line;
    wire tx_take = uart_online && !serial_busy && !tx_empty_uart;
    wire streaming_tx = DMA_STREAMS != 0 && dma_tx_owned;
    wire streaming_rx = DMA_STREAMS != 0 && dma_rx_owned;
    assign ready = rst_n && (!tx_request || (transport_ready && !tx_full)) &&
                           (!(ren && addr == RX_DATA) || transport_ready) &&
                           (!cfg_write || (transport_ready && cfg_inflight && cfg_ready));
    wire accept = (wen || ren) && ready;
    assign dma_tx_ready = streaming_tx && transport_ready && !tx_full;
    wire tx_push = streaming_tx ? dma_tx_valid && dma_tx_ready : accept && tx_request;
    assign uart_tx = uart_online ? tx_line : 1'b1;

    cfg_mailbox u_cfg (
        .src_clk(clk), .src_reset_n(sys_local_n), .src_send(cfg_send),
        .src_data(wdata[1:0]), .src_ready(cfg_ready), .dst_clk(uart_clk),
        .dst_reset_n(uart_local_n), .dst_data(parity_uart), .dst_update()
    );

    async_fifo_gray u_tx_fifo (
        .wr_clk(clk), .wr_reset_n(sys_local_n), .wr_enable(transport_ready), .wr_en(tx_push),
        .wr_data(streaming_tx ? dma_tx_data : wdata), .wr_full(tx_full), .wr_empty(tx_empty_sys),
        .rd_clk(uart_clk), .rd_reset_n(uart_local_n), .rd_enable(uart_online), .rd_en(tx_take),
        .rd_data(tx_data), .rd_empty(tx_empty_uart)
    );

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(uart_clk), .rst_n(uart_online), .tx_start(tx_take), .tx_data(tx_data),
        .parity_en(parity_uart[0]), .parity_odd(parity_uart[1]),
        .tx(tx_line), .tx_busy(serial_busy), .tx_done(serial_done)
    );

    // Advance only when the last stop bit of the current frame has finished.
    // Up to eight queued bytes and one active frame can be outstanding.
    reg [3:0] tx_sent_bin, tx_queued_bin;
    (* keep = "true" *) reg [3:0] tx_sent_gray;
    wire [3:0] tx_sent_seen;
    wire [3:0] sent_next = tx_sent_bin + 4'd1;
    cdc_sync #(.WIDTH(4)) u_sent_seen (.clk(clk), .reset_n(sys_local_n),
                                      .async_data(tx_sent_gray), .data(tx_sent_seen));
    always @(posedge uart_clk or negedge uart_local_n) begin
        if (!uart_local_n) begin
            tx_sent_bin <= 0;
            tx_sent_gray <= 0;
        end else if (uart_online && serial_done) begin
            tx_sent_bin <= sent_next;
            tx_sent_gray <= sent_next ^ (sent_next >> 1);
        end
    end
    always @(posedge clk or negedge sys_local_n) begin
        if (!sys_local_n) tx_queued_bin <= 0;
        else if (tx_push) tx_queued_bin <= tx_queued_bin + 4'd1;
    end
    assign tx_idle = (tx_queued_bin ^ (tx_queued_bin >> 1)) == tx_sent_seen;

    wire [7:0] rx_data, rx_head;
    wire rx_valid, framing_error, parity_error, rx_full, rx_empty, rx_armed, rx_armed_sys;
    assign dma_rx_valid = streaming_rx && transport_ready && !rx_empty;
    assign dma_rx_data = rx_head;
    wire rx_pop = streaming_rx ? dma_rx_valid && dma_rx_ready :
                                 accept && ren && addr == RX_DATA && !rx_empty;
    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT), .RECOVERY_BITS(11)) u_rx (
        .clk(uart_clk), .rst_n(uart_online), .rx(uart_rx), .parity_en(parity_uart[0]),
        .parity_odd(parity_uart[1]), .rx_data(rx_data), .rx_valid(rx_valid),
        .frame_err(framing_error), .parity_err(parity_error), .armed(rx_armed)
    );
    cdc_sync u_rx_armed (.clk(clk), .reset_n(sys_local_n),
                         .async_data(rx_armed), .data(rx_armed_sys));
    async_fifo_gray u_rx_fifo (
        .wr_clk(uart_clk), .wr_reset_n(uart_local_n), .wr_enable(uart_online), .wr_en(rx_valid),
        .wr_data(rx_data), .wr_full(rx_full), .wr_empty(),
        .rd_clk(clk), .rd_reset_n(sys_local_n), .rd_enable(transport_ready), .rd_en(rx_pop),
        .rd_data(rx_head), .rd_empty(rx_empty)
    );

    reg [2:0] errors;
    wire [2:0] new_events;
    wire [2:0] clear_mask = accept && wen && addr == STATUS ? wdata[6:4] : 3'b0;
    event_bridge u_events (
        .src_clk(uart_clk), .src_reset_n(uart_local_n), .src_online(uart_online),
        .events({rx_valid && rx_full, parity_error, framing_error}),
        .dst_clk(clk), .dst_reset_n(sys_local_n), .delivered(new_events)
    );

    always @(posedge clk or negedge sys_local_n) begin
        if (!sys_local_n) begin
            errors <= 0;
            cfg_inflight <= 0;
            {irq_en, parity_shadow} <= 0;
        end else begin
            errors <= (errors & ~clear_mask) | new_events;
            if (cfg_send) cfg_inflight <= 1;
            if (accept && cfg_write) begin
                cfg_inflight <= 0;
                {irq_en, parity_shadow} <= wdata[2:0];
            end
        end
    end

    always @* begin
        case (addr)
            RX_DATA: rdata = transport_ready && !rx_empty ? rx_head : 8'b0;
            STATUS: rdata = {!transport_ready || rx_empty, errors, transport_ready && !rx_empty, tx_full,
                             tx_empty_sys, !tx_idle};
            CTRL: rdata = {online, online && rx_armed_sys, 3'b0, irq_en, parity_shadow};
            default: rdata = 0;
        endcase
    end

    assign irq = transport_ready && irq_en && !rx_empty && !streaming_rx;
endmodule
