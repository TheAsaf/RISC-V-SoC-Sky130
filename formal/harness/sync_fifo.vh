reg f_started = 0;
reg [ADDR_WIDTH:0] f_count = 0;
reg [DEPTH*DATA_WIDTH-1:0] f_queue;
wire f_pop = rd_en && f_count != 0;
wire f_push = wr_en && (f_count != DEPTH || f_pop);
wire [ADDR_WIDTH:0] f_tail = f_count - f_pop;

always @(posedge clk) begin
    f_started <= 1;
    if (!f_started) assume(!rst_n);
    if (!rst_n) f_count <= 0;
    else begin
        if (f_started) begin
            assert(f_count <= DEPTH && count == f_count);
            assert(full == (f_count == DEPTH) && empty == (f_count == 0));
            if (f_count != 0) assert(rd_data == f_queue[DATA_WIDTH-1:0]);
            cover(full && f_pop && f_push);
            cover(rd_ptr[ADDR_WIDTH] && wr_ptr[ADDR_WIDTH]);
        end
        f_count <= f_tail + f_push;
        if (f_pop) f_queue <= f_queue >> DATA_WIDTH;
        if (f_push) f_queue[f_tail*DATA_WIDTH +: DATA_WIDTH] <= wr_data;
    end
end
