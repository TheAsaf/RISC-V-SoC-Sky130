module dma_engine (
    input wire clk, rst_n, start,
    input wire [7:0] ctrl,
    input wire [31:0] src_addr, dst_addr, length,
    input wire [15:0] timeout_cycles,
    output wire busy, finished, failed,
    output reg [31:0] bytes_done, fault_addr,
    output reg [3:0] fault_code,

    output wire request, write_access,
    output wire [31:0] addr, wdata,
    output wire [2:0] size,
    input wire accept, response, error,
    input wire [31:0] rdata,

    input wire uart_online, rx_valid, tx_ready,
    input wire [7:0] rx_data,
    output wire rx_ready, tx_valid,
    output wire [7:0] tx_data,
    output wire own_rx, own_tx
);
    localparam [1:0] COPY=0, RX=1, TX=2;
    localparam [31:0] RX_ADDR=32'h20000004, TX_ADDR=32'h20000000;
    localparam [3:0] IDLE=0, READ_REQ=1, READ_RSP=2, UART_RX=3,
                     WRITE_REQ=4, WRITE_RSP=5, UART_TX=6, CHECK=7, DONE=8, FAIL=9;
    localparam [3:0] BAD_MODE=1, BAD_LEN=2, BAD_SRC=3, BAD_DST=4, OVERLAP=5,
                     BUS_FAULT=6, UART_RESET=7, TIMEOUT=8;

    reg [3:0] state;
    reg [1:0] mode;
    reg inc_src, inc_dst, reset_seen;
    reg [31:0] src, dst, remaining, buffer;
    reg [15:0] timeout_limit, waited;
    reg config_word;
    wire [31:0] step = mode == COPY ? 32'd4 : 32'd1;
    wire [31:0] src_span = inc_src ? remaining : step;
    wire [31:0] dst_span = inc_dst ? remaining : step;
    // End addresses are exclusive. The 33rd bit detects unsigned wrap.
    wire [32:0] src_end = {1'b0, src} + {1'b0, src_span};
    wire [32:0] dst_end = {1'b0, dst} + {1'b0, dst_span};
    wire src_sram = src[31:10] == 22'h40 && src_end <= 33'h10400;
    wire dst_sram = dst[31:10] == 22'h40 && dst_end <= 33'h10400;
    wire missing_uart = mode != COPY && (!uart_online || reset_seen);
    wire timer_expired = timeout_limit != 0 && waited == timeout_limit - 16'd1;

    assign busy = state != IDLE;
    assign finished = state == DONE;
    assign failed = state == FAIL;
    assign own_rx = busy && mode == RX && state != CHECK && !finished && !failed;
    assign own_tx = busy && mode == TX && state != CHECK && !finished && !failed;
    assign rx_ready = state == UART_RX && !missing_uart;
    assign tx_valid = state == UART_TX && !missing_uart;
    assign tx_data = buffer[7:0];
    assign request = (state == READ_REQ || state == WRITE_REQ) && !missing_uart;
    assign write_access = state == WRITE_REQ || state == WRITE_RSP;
    assign addr = write_access ? dst : src;
    assign size = mode == COPY ? 3'd2 : 3'd0;
    assign wdata = mode == COPY ? buffer : {4{buffer[7:0]}};

    wire [31:0] commit_bytes = bytes_done + step;
    task abort_transfer;
        input [3:0] code;
        input [31:0] address;
        begin
            fault_code <= code;
            fault_addr <= address;
            state <= FAIL;
        end
    endtask
    task commit_destination;
        begin
            bytes_done <= commit_bytes;
            remaining <= remaining - step;
            waited <= 0;
            if (inc_src) src <= src + step;
            if (inc_dst) dst <= dst + step;
            if (missing_uart) abort_transfer(UART_RESET, mode == RX ? RX_ADDR : TX_ADDR);
            else if (remaining == step) state <= DONE;
            else state <= mode == RX ? UART_RX : READ_REQ;
        end
    endtask

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= IDLE;
            mode <= COPY;
            inc_src <= 0;
            inc_dst <= 0;
            config_word <= 0;
            src <= 0;
            dst <= 0;
            remaining <= 0;
            buffer <= 0;
            bytes_done <= 0;
            fault_addr <= 0;
            fault_code <= 0;
            timeout_limit <= 0;
            waited <= 0;
            reset_seen <= 0;
        end else begin
            if (busy && mode != COPY && !uart_online) reset_seen <= 1;
            case (state)
                IDLE: if (start) begin
                    mode <= ctrl[2:1];
                    config_word <= ctrl[3];
                    inc_src <= ctrl[4];
                    inc_dst <= ctrl[5];
                    src <= src_addr;
                    dst <= dst_addr;
                    remaining <= length;
                    timeout_limit <= timeout_cycles;
                    waited <= 0;
                    reset_seen <= 0;
                    bytes_done <= 0;
                    fault_addr <= 0;
                    fault_code <= 0;
                    state <= CHECK;
                end
                CHECK:
                    if (mode == 3 || config_word != (mode == COPY))
                        abort_transfer(BAD_MODE, 0);
                    else if (remaining == 0 || (mode == COPY && remaining[1:0] != 0))
                        abort_transfer(BAD_LEN, 0);
                    else if (mode == RX ? (src != RX_ADDR || inc_src) :
                             (!src_sram || (mode == COPY && src[1:0] != 0)))
                        abort_transfer(BAD_SRC, src);
                    else if (mode == TX ? (dst != TX_ADDR || inc_dst) :
                             (!dst_sram || (mode == COPY && dst[1:0] != 0)))
                        abort_transfer(BAD_DST, dst);
                    else if (mode == COPY && inc_src && inc_dst &&
                             {1'b0, src} < dst_end && {1'b0, dst} < src_end)
                        abort_transfer(OVERLAP, dst);
                    else if (missing_uart)
                        abort_transfer(UART_RESET, mode == RX ? RX_ADDR : TX_ADDR);
                    else state <= mode == RX ? UART_RX : READ_REQ;
                READ_REQ:
                    if (missing_uart) abort_transfer(UART_RESET, mode == RX ? RX_ADDR : TX_ADDR);
                    else if (accept) state <= READ_RSP;
                READ_RSP: if (response) begin
                    if (error) abort_transfer(BUS_FAULT, src);
                    else if (missing_uart) abort_transfer(UART_RESET, mode == RX ? RX_ADDR : TX_ADDR);
                    else begin
                        buffer <= mode == COPY ? rdata : {24'b0, rdata[src[1:0]*8 +: 8]};
                        state <= mode == TX ? UART_TX : WRITE_REQ;
                    end
                end
                UART_RX:
                    if (missing_uart) abort_transfer(UART_RESET, RX_ADDR);
                    else if (rx_valid) begin
                        buffer <= {24'b0, rx_data};
                        waited <= 0;
                        state <= WRITE_REQ;
                    end else if (timer_expired) abort_transfer(TIMEOUT, RX_ADDR);
                    else if (timeout_limit != 0) waited <= waited + 1'b1;
                WRITE_REQ:
                    if (missing_uart) abort_transfer(UART_RESET, mode == RX ? RX_ADDR : TX_ADDR);
                    else if (accept) state <= WRITE_RSP;
                WRITE_RSP: if (response) begin
                    if (error) abort_transfer(BUS_FAULT, dst);
                    else commit_destination;
                end
                UART_TX:
                    if (missing_uart) abort_transfer(UART_RESET, TX_ADDR);
                    else if (tx_ready) commit_destination;
                    else if (timer_expired) abort_transfer(TIMEOUT, TX_ADDR);
                    else if (timeout_limit != 0) waited <= waited + 1'b1;
                DONE, FAIL: state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end
endmodule
