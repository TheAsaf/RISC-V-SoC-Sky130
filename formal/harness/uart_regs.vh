reg f_started = 0;
always @(posedge clk) begin
    f_started <= 1;
    if (!f_started) assume(!rst_n);
    if (f_started && rst_n && $past(rst_n)) begin
        // The hardware event wins a simultaneous accepted W1C.
        if (addr == 2 && $past(wen && addr == 2 && wdata[4] && frame_err_w))
            assert(rdata[4]);
        if (addr == 2 && $past(wen && addr == 2 && wdata[5] && parity_err_w))
            assert(rdata[5]);
        cover(wen && addr == 2 && wdata[4] && frame_err_w);
    end
end
