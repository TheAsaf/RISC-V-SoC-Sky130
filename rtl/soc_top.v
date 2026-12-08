// ============================================================================
// Module:  soc_top
// Project: rv32_soc — Sky130 OpenLane
// Description:
//   Top-level integration of rv32_soc. Instantiates:
//     - PicoRV32 (RV32I, ENABLE_IRQ=1)
//     - two-initiator AHB-Lite fabric and APB UART bridge
//     - soc_sram (1 KB behavioral SRAM)
//     - boot_rom (generated firmware image)
//     - uart_top (TX/RX queues and UART MMIO)
//
//   Implements a 2-FF reset synchronizer so all internal modules see a
//   clean synchronous reset deassertion regardless of when the external
//   rst_n pad releases.
//
//   Interrupt topology:
//     uart_top.irq → picorv32.irq[3]
//     irq[4] is reserved and tied low with all other unused inputs
//
// Parameters:
//   CLKS_PER_BIT — Baud divisor passed to uart_top.
//                  Default 434 for 50 MHz / 115200 baud.
//                  Override to 16 in simulation for fast testbenches.
//
// Clock/Reset:
//   clk   — single clock domain; all modules synchronous to this.
//   rst_n — asynchronous active-low reset from pad. Internally synchronised
//           before distribution to avoid metastability on deassertion.
// ============================================================================

module soc_top #(
    parameter CLKS_PER_BIT = 434,   // 50 MHz / 115200 baud
    parameter MEM_IMPL = 0
) (
    input  wire clk,
    input  wire rst_n,      // asynchronous active-low reset (from pad)

    // UART I/O — to/from physical pins
    input  wire uart_rx,
    output wire uart_tx,

    // Interrupt output (optional: route to LED / logic analyser trigger)
    output wire irq_out
);

    // =========================================================================
    // Reset synchronizer
    // Deassertion of rst_n is sampled through a 2-FF chain so all downstream
    // flops see a synchronous rising edge on rst_n_sync.
    // Assertion is asynchronous (rst_n low travels immediately).
    // =========================================================================
    reg rst_n_meta, rst_n_sync;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rst_n_meta <= 1'b0;
            rst_n_sync <= 1'b0;
        end else begin
            rst_n_meta <= 1'b1;
            rst_n_sync <= rst_n_meta;
        end
    end

    // =========================================================================
    // PicoRV32 memory interface wires
    // =========================================================================
    wire        mem_valid;
    wire        mem_ready;
    wire [31:0] mem_addr;
    wire [31:0] mem_wdata;
    wire [ 3:0] mem_wstrb;
    wire [31:0] mem_rdata;

    // External level interrupts. Slot 4 is reserved for DMA.
    wire uart_irq;
    wire [31:0] cpu_irq = {27'b0, 1'b0, uart_irq, 3'b0};
    assign irq_out = uart_irq;

    picorv32 #(
        .ENABLE_MUL(0), .ENABLE_DIV(0), .COMPRESSED_ISA(0),
        .ENABLE_IRQ(1), .ENABLE_IRQ_QREGS(1),
        .LATCHED_IRQ(32'hffff_ffe7),
        .BARREL_SHIFTER(1),
        .STACKADDR(32'h0001_0400),
        .PROGADDR_RESET(32'h0000_0000), .PROGADDR_IRQ(32'h0000_0010)
    ) u_cpu (
        .clk(clk), .resetn(rst_n_sync),

        // Memory interface
        .mem_valid  (mem_valid),
        .mem_ready  (mem_ready),
        .mem_addr   (mem_addr),
        .mem_wdata  (mem_wdata),
        .mem_wstrb  (mem_wstrb),
        .mem_rdata  (mem_rdata),

        // Interrupt
        .irq        (cpu_irq),

        // Unused outputs (trap, mem_instr, look-ahead interface, pcpi)
        .trap       (),
        .mem_instr  (),
        .mem_la_read  (),
        .mem_la_write (),
        .mem_la_addr  (),
        .mem_la_wdata (),
        .mem_la_wstrb (),
        .pcpi_valid (),
        .pcpi_insn  (),
        .pcpi_rs1   (),
        .pcpi_rs2   (),
        .pcpi_wr    (1'b0),
        .pcpi_rd    (32'h0),
        .pcpi_wait  (1'b0),
        .pcpi_ready (1'b0),
        .eoi        ()
    );

    wire [31:0] cpu_haddr, cpu_hwdata;
    wire [2:0] cpu_hsize;
    wire [1:0] cpu_htrans;
    wire cpu_hwrite;
    wire [63:0] hrdata;
    wire [1:0] hready, hresp;
    wire [31:0] paddr, pwdata, prdata;
    wire psel, penable, pwrite, pready, pslverr;
    wire [3:0] pstrb;

    pico_ahbl_adapter u_adapter (
        .clk(clk), .rst_n(rst_n_sync), .mem_valid(mem_valid), .mem_addr(mem_addr),
        .mem_wdata(mem_wdata), .mem_wstrb(mem_wstrb), .mem_ready(mem_ready), .mem_rdata(mem_rdata),
        .haddr(cpu_haddr), .hwdata(cpu_hwdata), .hsize(cpu_hsize), .htrans(cpu_htrans),
        .hwrite(cpu_hwrite), .hready(hready[0]), .hresp(hresp[0]), .hrdata(hrdata[31:0])
    );

    // Port 1 belongs to the future DMA. The unit test drives it directly.
    soc_interconnect #(.MEM_IMPL(MEM_IMPL)) u_bus (
        .clk(clk), .rst_n(rst_n_sync), .haddr({32'b0, cpu_haddr}),
        .hwdata({32'b0, cpu_hwdata}), .hsize({3'b0, cpu_hsize}), .hburst(6'b0),
        .htrans({2'b0, cpu_htrans}), .hwrite({1'b0, cpu_hwrite}),
        .hrdata(hrdata), .hready(hready), .hresp(hresp),
        .paddr(paddr), .pwdata(pwdata), .psel(psel), .penable(penable), .pwrite(pwrite),
        .pstrb(pstrb), .pready(pready), .pslverr(pslverr), .prdata(prdata)
    );

    uart_apb #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_apb (
        .clk(clk), .rst_n(rst_n_sync), .paddr(paddr), .pwdata(pwdata), .psel(psel),
        .penable(penable), .pwrite(pwrite), .pstrb(pstrb), .pready(pready), .pslverr(pslverr),
        .prdata(prdata), .uart_rx(uart_rx), .uart_tx(uart_tx), .irq(uart_irq)
    );
endmodule
