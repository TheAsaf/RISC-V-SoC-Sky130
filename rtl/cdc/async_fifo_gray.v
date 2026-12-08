// DEPTH is 2**ADDR_BITS, with ADDR_BITS >= 2. Data stays in the source
// word until the synchronized read pointer permits that word to be reused.
module async_fifo_gray #(parameter WIDTH=8, ADDR_BITS=3) (
    input wire wr_clk, wr_reset_n, wr_enable,
    input wire wr_en,
    input wire [WIDTH-1:0] wr_data,
    output reg wr_full,
    output wire wr_empty,
    input wire rd_clk, rd_reset_n, rd_enable,
    input wire rd_en,
    output wire [WIDTH-1:0] rd_data,
    output reg rd_empty
);
    localparam PTR=ADDR_BITS+1;
    (* keep = "true" *) reg [PTR-1:0] wr_gray, rd_gray;
    reg [PTR-1:0] wr_bin, rd_bin;
    (* keep = "true" *) reg [WIDTH-1:0] storage [0:(1<<ADDR_BITS)-1];
    wire [PTR-1:0] wr_seen, rd_seen;
    wire push = wr_reset_n && wr_enable && wr_en && !wr_full;
    wire pop = rd_reset_n && rd_enable && rd_en && !rd_empty;
    wire [PTR-1:0] wr_next = wr_bin + {{(PTR-1){1'b0}}, push};
    wire [PTR-1:0] rd_next = rd_bin + {{(PTR-1){1'b0}}, pop};
    wire [PTR-1:0] wr_gray_next = wr_next ^ (wr_next >> 1);
    wire [PTR-1:0] rd_gray_next = rd_next ^ (rd_next >> 1);

    cdc_sync #(.WIDTH(PTR)) u_rd_seen (.clk(wr_clk), .reset_n(wr_reset_n),
                                        .async_data(rd_gray), .data(rd_seen));
    cdc_sync #(.WIDTH(PTR)) u_wr_seen (.clk(rd_clk), .reset_n(rd_reset_n),
                                        .async_data(wr_gray), .data(wr_seen));

    assign wr_empty = wr_gray == rd_seen;
    assign rd_data = storage[rd_bin[ADDR_BITS-1:0]];
    always @(posedge wr_clk)
        if (push) storage[wr_bin[ADDR_BITS-1:0]] <= wr_data;

    always @(posedge wr_clk or negedge wr_reset_n) begin
        if (!wr_reset_n) begin
            wr_bin <= 0;
            wr_gray <= 0;
            wr_full <= 0;
        end else begin
            wr_bin <= wr_next;
            wr_gray <= wr_gray_next;
            wr_full <= wr_gray_next == {~rd_seen[PTR-1:PTR-2], rd_seen[PTR-3:0]};
        end
    end

    always @(posedge rd_clk or negedge rd_reset_n) begin
        if (!rd_reset_n) begin
            rd_bin <= 0;
            rd_gray <= 0;
            rd_empty <= 1;
        end else begin
            rd_bin <= rd_next;
            rd_gray <= rd_gray_next;
            rd_empty <= rd_gray_next == wr_seen;
        end
    end
endmodule
