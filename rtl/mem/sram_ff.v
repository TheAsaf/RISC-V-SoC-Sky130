module sram_ff #(
    parameter REGISTER_READ = 0
) (
    input wire clk, select_access, write_access,
    input wire [7:0] addr,
    input wire [3:0] wmask,
    input wire [31:0] wdata,
    output wire [31:0] rdata
);
    reg [31:0] mem [0:255];
    integer lane;
    always @(posedge clk) begin
        if (select_access && write_access)
            for (lane=0; lane<4; lane=lane+1)
                if (wmask[lane])
                    mem[addr][8*lane +: 8] <= wdata[8*lane +: 8];
    end
    generate if (REGISTER_READ) begin : g_read
        reg [31:0] read_data;
        always @(posedge clk)
            if (select_access && !write_access)
                read_data <= mem[addr];
        assign rdata = read_data;
    end else begin : g_comb
        assign rdata = mem[addr];
    end endgenerate

`ifdef SRAM_SIM_RANDOM_INIT
    integer i, seed;
    initial
        if ($value$plusargs("sram-seed=%d", seed))
            for (i=0; i<256; i=i+1)
                mem[i] = $urandom(seed);
`endif
endmodule
