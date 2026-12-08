// ============================================================================
// Module:  soc_top
// Project: rv32_soc — Sky130 OpenLane
// Description:
//   Top-level integration of rv32_soc. Instantiates:
//     - PicoRV32 (RV32I, ENABLE_IRQ=1)
//     - two-initiator AHB-Lite fabric and APB UART bridge
//     - 1 KiB SRAM (FF or Sky130 macro) and one-channel DMA
//     - boot_rom (generated firmware image)
//     - uart_top (TX/RX queues and UART MMIO)
//
//   Implements a 2-FF reset synchronizer so all internal modules see a
//   clean synchronous reset deassertion regardless of when the external
//   rst_n pad releases.
//
//   Interrupt topology:
//     uart_top.irq → picorv32.irq[3]
//     dma_regs.irq  → picorv32.irq[4]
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
    parameter MEM_IMPL = 0,
    parameter ENABLE_DMA = 1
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
    wire        mem_ready, mem_instr;
    wire [31:0] mem_addr;
    wire [31:0] mem_wdata;
    wire [ 3:0] mem_wstrb;
    wire [31:0] mem_rdata;

    wire uart_irq, dma_irq;
    wire [31:0] cpu_irq = {27'b0, dma_irq, uart_irq, 3'b0};
    assign irq_out = uart_irq || dma_irq;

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

        // Debug and unused look-ahead / PCPI interface
        .trap       (),
        .mem_instr  (mem_instr),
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

    wire [31:0] dma_haddr, dma_hwdata;
    wire [2:0] dma_hsize;
    wire [1:0] dma_htrans;
    wire dma_hwrite, own_rx, own_tx, rx_ready, tx_valid, rx_valid, tx_ready, tx_idle;
    wire [7:0] rx_data, tx_data;
    wire dma_sel = ENABLE_DMA != 0 && paddr[31:12] == 20'h20001;
    wire uart_ready, uart_error, dma_ready, dma_error;
    wire [31:0] uart_rdata, dma_rdata;
    assign pready = dma_sel ? dma_ready : uart_ready;
    assign pslverr = dma_sel ? dma_error : uart_error;
    assign prdata = dma_sel ? dma_rdata : uart_rdata;

    soc_interconnect #(.MEM_IMPL(MEM_IMPL), .ENABLE_DMA(ENABLE_DMA)) u_bus (
        .clk(clk), .rst_n(rst_n_sync), .haddr({dma_haddr, cpu_haddr}),
        .hwdata({dma_hwdata, cpu_hwdata}), .hsize({dma_hsize, cpu_hsize}), .hburst(6'b0),
        .htrans({dma_htrans, cpu_htrans}), .hwrite({dma_hwrite, cpu_hwrite}),
        .hrdata(hrdata), .hready(hready), .hresp(hresp),
        .paddr(paddr), .pwdata(pwdata), .psel(psel), .penable(penable), .pwrite(pwrite),
        .pstrb(pstrb), .pready(pready), .pslverr(pslverr), .prdata(prdata)
    );

    uart_apb #(.CLKS_PER_BIT(CLKS_PER_BIT), .ENABLE_DMA(ENABLE_DMA)) u_apb (
        .clk(clk), .rst_n(rst_n_sync), .paddr(paddr), .pwdata(pwdata), .psel(psel && !dma_sel),
        .penable(penable), .pwrite(pwrite), .pstrb(pstrb), .pready(uart_ready), .pslverr(uart_error),
        .prdata(uart_rdata), .uart_rx(uart_rx), .uart_tx(uart_tx), .irq(uart_irq),
        .own_rx(own_rx), .own_tx(own_tx), .dma_rx_ready(rx_ready), .dma_tx_valid(tx_valid),
        .dma_tx_data(tx_data), .dma_rx_valid(rx_valid), .dma_tx_ready(tx_ready),
        .dma_rx_data(rx_data), .tx_idle(tx_idle)
    );

    generate if (ENABLE_DMA != 0) begin : g_dma
        wire [31:0] src, dst, length, bytes_done, fault, addr, data, rdata;
        wire [15:0] timeout_cycles;
        wire [7:0] ctrl;
        wire [3:0] fault_code;
        wire [2:0] size;
        wire start, busy, finished, failed, request, write_access, accept, response, error;
        dma_regs u_regs (
            .clk(clk), .rst_n(rst_n_sync), .access(rst_n_sync && psel && penable && dma_sel),
            .pwrite(pwrite), .paddr(paddr[11:0]), .pwdata(pwdata), .pstrb(pstrb),
            .pready(dma_ready), .pslverr(dma_error), .prdata(dma_rdata),
            .src_addr(src), .dst_addr(dst), .length(length), .timeout_cycles(timeout_cycles),
            .start(start), .start_ctrl(ctrl), .busy(busy), .finished(finished), .failed(failed),
            .fault_code(fault_code), .bytes_done(bytes_done), .fault_addr(fault), .irq(dma_irq)
        );
        dma_engine u_engine (
            .clk(clk), .rst_n(rst_n_sync), .start(start), .ctrl(ctrl), .src_addr(src), .dst_addr(dst),
            .length(length), .timeout_cycles(timeout_cycles), .busy(busy), .finished(finished),
            .failed(failed), .bytes_done(bytes_done), .fault_addr(fault), .fault_code(fault_code),
            .request(request), .write_access(write_access), .addr(addr), .wdata(data), .size(size),
            .accept(accept), .response(response), .error(error), .rdata(rdata),
            .uart_online(rst_n_sync), .rx_valid(rx_valid), .tx_ready(tx_ready), .rx_data(rx_data),
            .rx_ready(rx_ready), .tx_valid(tx_valid), .tx_data(tx_data), .own_rx(own_rx), .own_tx(own_tx)
        );
        dma_ahbl_master u_master (
            .clk(clk), .rst_n(rst_n_sync), .request(request), .write_access(write_access),
            .addr(addr), .data(data), .size(size), .accept(accept), .response(response),
            .error(error), .rdata(rdata), .haddr(dma_haddr), .hwdata(dma_hwdata), .hsize(dma_hsize),
            .htrans(dma_htrans), .hwrite(dma_hwrite), .hready(hready[1]), .hresp(hresp[1]),
            .hrdata(hrdata[63:32])
        );
    end else begin : g_no_dma
        assign {dma_irq, dma_ready, dma_error, dma_rdata} = 0;
        assign {dma_haddr, dma_hwdata, dma_hsize, dma_htrans, dma_hwrite} = 0;
        assign {own_rx, own_tx, rx_ready, tx_valid, tx_data} = 0;
    end endgenerate
endmodule
