// MEM_IMPL 0: combinational FF read. 1 and 2: one registered data-phase wait.
module sram_ahbl #(
    parameter MEM_IMPL = 0
) (
    input wire clk, rst_n, valid, write_access,
    input wire [31:0] addr, wdata,
    input wire [2:0] size,
    output wire ready,
    output wire [31:0] rdata
);
    wire [3:0] wmask;
    wire launch;
    ahbl_lanes u_lanes (.offset(addr[1:0]), .size(size), .lanes(wmask));

    generate if (MEM_IMPL == 0) begin : g_comb
        assign launch = rst_n && valid;
        assign ready = launch;
    end else begin : g_wait
        reg pending;
        assign launch = rst_n && valid && !pending;
        assign ready = rst_n && valid && pending;
        always @(posedge clk) begin
            if (!rst_n) pending <= 0;
            else pending <= launch;
        end
    end endgenerate

    generate if (MEM_IMPL == 2) begin : g_macro
        sram_sky130 u_mem (
            .clk(clk), .select_access(launch), .write_access(write_access),
            .addr(addr[9:2]), .wmask(wmask), .wdata(wdata), .rdata(rdata)
        );
    end else begin : g_ff
        sram_ff #(.REGISTER_READ(MEM_IMPL == 1)) u_mem (
            .clk(clk), .select_access(launch), .write_access(write_access),
            .addr(addr[9:2]), .wmask(wmask), .wdata(wdata), .rdata(rdata)
        );
    end endgenerate
endmodule
