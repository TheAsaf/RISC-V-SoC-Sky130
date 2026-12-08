// One SINGLE transfer. Hold write data until the owning data phase completes.
module dma_ahbl_master (
    input wire clk, rst_n, request, write_access,
    input wire [31:0] addr, data,
    input wire [2:0] size,
    output wire accept, response, error,
    output wire [31:0] rdata,
    output wire [31:0] haddr, hwdata,
    output wire [2:0] hsize,
    output wire [1:0] htrans,
    output wire hwrite,
    input wire hready, hresp,
    input wire [31:0] hrdata
);
    reg waiting;
    assign haddr = addr;
    assign hwdata = data;
    assign hsize = size;
    assign hwrite = write_access;
    assign htrans = rst_n && request && !waiting ? 2'b10 : 2'b00;
    assign accept = htrans[1] && hready;
    assign response = waiting && hready;
    assign error = response && hresp;
    assign rdata = hrdata;
    always @(posedge clk) begin
        if (!rst_n) waiting <= 0;
        else if (accept || response) waiting <= accept;
    end
endmodule
