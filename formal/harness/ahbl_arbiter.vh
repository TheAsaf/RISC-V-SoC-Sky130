reg f_started = 0;
always @(posedge clk) begin
    f_started <= 1;
    if (!f_started) assume(!rst_n);
    if (f_started && rst_n && $past(rst_n)) begin
        assert($onehot0(grant0) && $onehot0(grant1) && (grant0 & grant1) == 0);
        cover(|grant0 && |grant1);
        cover(pending == 2'b11 && target[0] == target[1]);
    end
end
for (genvar fi = 0; fi < 4; fi = fi + 1) begin : f_target
    always @(posedge clk) if (f_started && rst_n && $past(rst_n)) begin
        if ($past(t_valid[fi] && !t_ready[fi])) begin
            assert(t_valid[fi] && $stable(owner[fi]));
            assert($stable({t_addr[32*fi +: 32], t_size[3*fi +: 3], t_write[fi]}));
        end
        if (t_valid[fi]) begin
            assert(granted[owner[fi]] && pending[owner[fi]] && target[owner[fi]] == fi);
            if (t_ready[fi] && !t_error[fi]) begin
                assert(hready[owner[fi]] && !hresp[owner[fi]]);
                assert(hrdata[32*owner[fi] +: 32] == t_rdata[32*fi +: 32]);
            end
        end
    end
end
