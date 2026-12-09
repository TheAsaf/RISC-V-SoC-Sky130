reg f_started = 0;
wire f_commit = (state == WRITE_RSP && response && !error) || (tx_ready && tx_valid);
always @(posedge clk) begin
    f_started <= 1;
    if (!f_started) assume(!rst_n);
    if (f_started && rst_n && $past(rst_n)) begin
        if ($past(f_commit)) assert(bytes_done == $past(bytes_done + step));
        else if (!$past(!busy && start)) assert($stable(bytes_done));
        else assert(bytes_done == 0);
        if ($past(request && !accept) && !missing_uart) begin
            assert(request && $stable({write_access, addr, size}));
            if (write_access) assert($stable(wdata));
        end
        if (rx_ready || tx_valid) assert(!request);
        assert(!(own_rx && own_tx) && !(finished && failed));
`ifndef PROGRESS
        cover(failed && bytes_done != 0);
        cover(finished && bytes_done != 0);
`endif
    end
end

`ifdef PROGRESS
// This bound is for a single aligned SRAM word and a bus that accepts
// requests immediately and returns a successful response one cycle later.
reg [3:0] f_age = 0;
always @(posedge clk) begin
    if (f_started) begin
        assume(rst_n);
        assume(accept == request);
        assume(response == $past(accept));
        assume(!error);
        if (!busy && start) begin
            assume(ctrl == 8'h08);
            assume(src_addr == 32'h10000 && dst_addr == 32'h10004 && length == 4);
        end
        if (!busy || finished) f_age <= 0;
        else f_age <= f_age + 1;
        assert(f_age < 7);
        if (finished) assert(bytes_done == 4);
        cover(finished);
    end
end
`endif
