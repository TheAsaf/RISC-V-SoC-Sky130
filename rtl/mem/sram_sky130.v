// The real macro samples port 0 controls on the rising edge and produces
// read data / commits a store following the falling edge.
module sram_sky130 (
    input wire clk, select_access, write_access,
    input wire [7:0] addr,
    input wire [3:0] wmask,
    input wire [31:0] wdata,
    output wire [31:0] rdata
);
    sky130_sram_1kbyte_1rw1r_32x256_8
`ifdef SRAM_MACRO_SIM
        #(.VERBOSE(0))
`endif
        u_macro (
        .clk0(clk), .csb0(!select_access), .web0(!write_access),
        .wmask0(wmask), .addr0(addr), .din0(wdata), .dout0(rdata),
        .clk1(1'b0), .csb1(1'b1), .addr1(8'b0), .dout1()
    );
endmodule
