`timescale 1ns/1ps
module cold_boot_tb;
`ifndef TEST_MEM_IMPL
`define TEST_MEM_IMPL 0
`endif
    localparam MEM_IMPL = `TEST_MEM_IMPL;
    localparam BIT_CYCLES = 16;
    localparam BIT_NS = 10 * BIT_CYCLES;
    reg clk = 0, rst_n = 0, serial_rx = 1;
    wire serial_tx, irq;
    always #5 clk = ~clk;

    soc_top #(.CLKS_PER_BIT(BIT_CYCLES), .MEM_IMPL(MEM_IMPL)) dut (
        .clk(clk), .rst_n(rst_n), .uart_clk(clk), .uart_rst_n(rst_n), .uart_rx(serial_rx), .uart_tx(serial_tx), .irq_out(irq)
    );

    integer cycles = 0, reset_cycle = 0, irq_cycle = -1, first_read = -1;
    integer tx_accepted = 0, rx_accepted = 0, irq_entries = 0, seed;
    integer irq_vector = -1, first_handler_mmio = -1;
    reg first_fetch = 0, prior_active = 0;
    always @(posedge clk) begin
        cycles = cycles + 1;
        if (rst_n && dut.rst_n_sync) begin
            if (!first_fetch && dut.mem_valid && dut.mem_ready) begin
                if (dut.mem_addr !== 0 || dut.mem_rdata[6:0] !== 7'h6f)
                    $fatal(1, "first transfer did not fetch the reset jump from ROM");
                first_fetch = 1;
            end
            if (dut.u_cpu.trap) $fatal(1, "CPU trapped");
            if (dut.u_cpu.irq_active && !prior_active) irq_entries = irq_entries + 1;
            prior_active = dut.u_cpu.irq_active;
            if (irq && irq_cycle < 0) begin
                if (dut.cpu_irq !== 32'h8) $fatal(1, "UART did not assert CPU IRQ bit 3");
                irq_cycle = cycles;
            end
            if (dut.mem_valid && dut.mem_ready) begin
                if (irq_cycle >= 0 && irq_vector < 0 && dut.mem_addr == 32'h10)
                    irq_vector = cycles;
                if (dut.u_cpu.irq_active && first_handler_mmio < 0 &&
                    dut.mem_addr[31:4] == 28'h2000000)
                    first_handler_mmio = cycles;
                if (dut.mem_addr == 32'h20000000 && dut.mem_wstrb[0]) tx_accepted = tx_accepted + 1;
                if (dut.mem_addr == 32'h20000004 && dut.mem_wstrb == 0) begin
                    rx_accepted = rx_accepted + 1;
                    if (first_read < 0) first_read = cycles;
                end
            end
        end
    end

    task send_byte(input [7:0] data);
        integer i;
        begin
            @(negedge clk);
            serial_rx = 0;
            #(BIT_NS);
            for (i = 0; i < 8; i = i + 1) begin
                serial_rx = data[i];
                #(BIT_NS);
            end
            serial_rx = 1;
            #(BIT_NS);
        end
    endtask

    task receive(input [7:0] expected);
        reg [7:0] seen;
        integer i;
        begin
            @(negedge serial_tx);
            #(BIT_NS + BIT_NS/2);
            for (i = 0; i < 8; i = i + 1) begin
                seen[i] = serial_tx;
                #(BIT_NS);
            end
            if (seen !== expected || serial_tx !== 1'b1)
                $fatal(1, "UART expected %h got %h, stop=%b", expected, seen, serial_tx);
        end
    endtask

    initial begin
        repeat (5) @(negedge clk);
`ifdef SRAM_MACRO_SIM
        // This simulator is two-state. The exact vendor model is run with both
        // default power-up and randomized initial register storage.
        if ($value$plusargs("sram-seed=%d", seed)) begin
            if (dut.u_bus.u_sram.g_macro.u_mem.u_macro.mem[0] == 0)
                $fatal(1, "macro simulator did not randomize storage");
            $display("Macro initial SRAM randomized with seed %0d", seed);
        end else $display("Macro power-up model uses the simulator default");
`else
        if ($value$plusargs("sram-seed=%d", seed)) begin
            if (^dut.u_bus.u_sram.g_ff.u_mem.mem[0] === 1'bx || dut.u_bus.u_sram.g_ff.u_mem.mem[0] === 0)
                $fatal(1, "randomized SRAM model did not initialize");
            $display("SRAM initialized by the simulation model with seed %0d", seed);
        end else begin
            if (dut.u_bus.u_sram.g_ff.u_mem.mem[0] !== 32'bx)
                $fatal(1, "expected unknown cold SRAM");
            $display("SRAM starts unknown");
        end
`endif
        reset_cycle = cycles;
        rst_n = 1;
        receive(8'h55);
        receive(8'h56);
        $display("METRIC cold_boot_cycles=%0d", cycles - reset_cycle);
        repeat (80) @(negedge clk);
        fork
            send_byte(8'ha5);
            begin
                receive(8'h50); // firmware verified registers after retiring the IRQ
                receive(8'ha5);
            end
        join

        if ($test$plusargs("irq-context")) begin
            fork
                begin send_byte(8'h00); send_byte(8'h37); end
                begin receive(8'h00); receive(8'h37); end
            join
        end
        repeat (20) @(negedge clk);
        if (irq !== 0 || irq_entries < 1 || irq_cycle < 0 || irq_vector < irq_cycle ||
            first_handler_mmio < irq_vector || first_read < first_handler_mmio)
            $fatal(1, "UART IRQ did not assert, reach the handler and clear");
        if (rx_accepted != ($test$plusargs("irq-context") ? 3 : 1) ||
            tx_accepted != rx_accepted + 3)
            $fatal(1, "unexpected accepted UART transactions");
        $display("METRIC tx_accepted=%0d rx_accepted=%0d irq_entries=%0d",
                 tx_accepted, rx_accepted, irq_entries);
        $display("METRIC irq_to_vector_fetch=%0d irq_to_first_mmio=%0d irq_to_first_rx_read=%0d",
                 irq_vector - irq_cycle, first_handler_mmio - irq_cycle, first_read - irq_cycle);
        $display("PASS: ROM reset fetch, .data/.bss startup, serial signature, UART IRQ and context resume");
        $finish;
    end

    initial begin #400000; $fatal(1, "cold-boot watchdog"); end
endmodule
