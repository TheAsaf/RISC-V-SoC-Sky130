reg f_started = 0;
always @(posedge clk) begin
    f_started <= 1;
    if (!f_started) assume(!rst_n);
    if (f_started && rst_n && $past(rst_n)) begin
        if ($past(psel && penable && !pready)) begin
            assert(psel && penable);
            assert($stable({paddr, pwrite, pwdata, pstrb}));
        end
        if ($past(psel && penable && pready)) assert(!penable);
        cover(psel && penable && !pready);
    end
end
