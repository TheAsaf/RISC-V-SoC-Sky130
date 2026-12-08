module soc_interconnect #(
    parameter MEM_IMPL = 0,
    parameter ENABLE_DMA = 0
) (
    input wire clk, rst_n,
    input wire [63:0] haddr, hwdata,
    input wire [5:0] hsize, hburst,
    input wire [3:0] htrans,
    input wire [1:0] hwrite,
    output wire [63:0] hrdata,
    output wire [1:0] hready, hresp,
    output wire [31:0] paddr, pwdata,
    output wire psel, penable, pwrite,
    output wire [3:0] pstrb,
    input wire pready, pslverr,
    input wire [31:0] prdata
);
    wire [3:0] valid, write_access, ready, error;
    wire [127:0] addr, wdata, rdata;
    wire [11:0] size;
    ahbl_fabric #(.ENABLE_DMA(ENABLE_DMA)) u_fabric (
        .clk(clk), .rst_n(rst_n), .haddr(haddr), .hwdata(hwdata), .hsize(hsize),
        .hburst(hburst), .htrans(htrans), .hwrite(hwrite), .hrdata(hrdata),
        .hready(hready), .hresp(hresp), .t_valid(valid), .t_write(write_access),
        .t_addr(addr), .t_wdata(wdata), .t_size(size), .t_rdata(rdata),
        .t_ready(ready), .t_error(error)
    );

    boot_rom u_rom (.addr(addr[12:2]), .rdata(rdata[31:0]));
    assign ready[0] = valid[0];
    assign error[0] = 0;

    sram_ahbl #(.MEM_IMPL(MEM_IMPL)) u_sram (
        .clk(clk), .rst_n(rst_n), .valid(valid[1]), .write_access(write_access[1]),
        .addr(addr[63:32]), .wdata(wdata[63:32]), .size(size[5:3]),
        .ready(ready[1]), .rdata(rdata[63:32])
    );
    assign error[1] = 0;

    ahbl_to_apb u_bridge (
        .clk(clk), .rst_n(rst_n), .valid(valid[2]), .write_access(write_access[2]),
        .addr(addr[95:64]), .wdata(wdata[95:64]), .size(size[8:6]),
        .ready(ready[2]), .error(error[2]), .rdata(rdata[95:64]),
        .paddr(paddr), .pwdata(pwdata), .pwrite(pwrite), .psel(psel),
        .penable(penable), .pstrb(pstrb), .pready(pready), .pslverr(pslverr), .prdata(prdata)
    );

    ahbl_default_slave u_default (.valid(valid[3]), .ready(ready[3]), .error(error[3]));
    assign rdata[127:96] = 0;
endmodule
