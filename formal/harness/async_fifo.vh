reg f_wr_live = 0, f_rd_live = 0;
always @(posedge wr_clk or negedge wr_reset_n)
    if (!wr_reset_n) f_wr_live <= 0; else f_wr_live <= 1;
always @(posedge rd_clk or negedge rd_reset_n)
    if (!rd_reset_n) f_rd_live <= 0; else f_rd_live <= 1;
always @(posedge wr_clk) begin
    if (f_wr_live && wr_reset_n) begin
        assert(wr_gray == (wr_bin ^ (wr_bin >> 1)));
        assert($onehot0(wr_gray ^ $past(wr_gray)));
        cover(wr_full);
        cover(wr_bin[ADDR_BITS]);
    end
end
always @(posedge rd_clk) begin
    if (f_rd_live && rd_reset_n) begin
        assert(rd_gray == (rd_bin ^ (rd_bin >> 1)));
        assert($onehot0(rd_gray ^ $past(rd_gray)));
        cover(!rd_empty);
        cover(rd_bin[ADDR_BITS]);
    end
end

// Native binary pointers count accepted transactions modulo twice the depth.
wire [PTR-1:0] f_occupancy = wr_bin - rd_bin;
always @($global_clock)
    if (wr_reset_n && rd_reset_n && f_wr_live && f_rd_live)
        assert(f_occupancy <= (1 << ADDR_BITS));
