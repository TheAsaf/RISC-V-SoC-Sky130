// Either digital clock may toggle or pause each formal time step.
// Both FIFO pointers share the flush request in this harness.
module async_clocks;
    reg wr_clk = 0, rd_clk = 0, reset_n = 0;
    (* anyseq *) reg wr_tick, rd_tick, push, pop, flush;
    (* anyseq *) reg [7:0] data;
    wire full, empty;
    wire [7:0] head;
    always @($global_clock) begin
        if (wr_tick) wr_clk <= !wr_clk;
        if (rd_tick) rd_clk <= !rd_clk;
        reset_n <= !flush;
    end
    async_fifo_gray #(.ADDR_BITS(3)) dut (
        .wr_clk(wr_clk), .rd_clk(rd_clk), .wr_reset_n(reset_n), .rd_reset_n(reset_n),
        .wr_enable(1'b1), .rd_enable(1'b1), .wr_en(push), .rd_en(pop),
        .wr_data(data), .rd_data(head), .wr_full(full), .rd_empty(empty), .wr_empty()
    );
endmodule
