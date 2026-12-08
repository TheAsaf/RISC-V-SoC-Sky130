// PicoRV32 native bus decode for boot ROM, writable SRAM and UART MMIO.
module soc_bus (
    input  wire        rst_n,
    input  wire        mem_valid,
    output wire        mem_ready,
    input  wire [31:0] mem_addr,
    input  wire [31:0] mem_wdata,
    input  wire [ 3:0] mem_wstrb,
    output wire [31:0] mem_rdata,

    output wire [ 8:0] rom_addr,
    input  wire [31:0] rom_rdata,

    output wire        sram_cs,
    output wire        sram_we,
    output wire [ 3:0] sram_wstrb,
    output wire [ 7:0] sram_addr,
    output wire [31:0] sram_wdata,
    input  wire [31:0] sram_rdata,

    output wire [ 2:0] uart_addr,
    output wire [ 7:0] uart_wdata,
    input  wire [ 7:0] uart_rdata,
    output wire        uart_wen,
    output wire        uart_ren,
    input  wire        uart_ready
);
    wire request = rst_n && mem_valid;
    wire rom_sel = mem_addr[31:11] == 21'h0;
    wire sram_sel = mem_addr[31:10] == 22'h040000;
    wire uart_sel = mem_addr[31:4] == 28'h2000000;
    wire read_access = mem_wstrb == 0;

    assign uart_addr = {1'b0, mem_addr[3:2]};
    assign uart_wdata = mem_wdata[7:0];
    assign uart_wen = request && uart_sel && mem_wstrb[0];
    assign uart_ren = request && uart_sel && read_access;
    assign mem_ready = request && (!(uart_wen || uart_ren) || uart_ready);

    assign rom_addr = mem_addr[10:2];
    assign sram_cs = request && sram_sel;
    assign sram_we = !read_access;
    assign sram_wstrb = mem_wstrb;
    assign sram_addr = mem_addr[9:2];
    assign sram_wdata = mem_wdata;
    assign mem_rdata = rom_sel  ? rom_rdata :
                       sram_sel ? sram_rdata :
                       uart_sel ? {24'b0, uart_rdata} : 32'b0;
endmodule
