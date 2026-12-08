`timescale 1ns/1ps
`ifdef DMA_BENCH
`include "bench_symbols.vh"
`endif
module dma_soc_tb;
`ifndef TEST_MEM_IMPL
`define TEST_MEM_IMPL 1
`endif
    localparam MEM_IMPL = `TEST_MEM_IMPL;
`ifdef DMA_BENCH
    localparam BIT_CYCLES = 434;
`else
    localparam BIT_CYCLES = 32;
`endif
    localparam CLOCK_NS = 20;
    localparam BIT_NS = CLOCK_NS * BIT_CYCLES;
    localparam [31:0] TRACE_ADDR = 32'h102fc;

    reg clk=0, rst_n=0, serial_rx=1;
    wire serial_tx, irq;
    always #(CLOCK_NS/2) clk = !clk;
    soc_top #(.MEM_IMPL(MEM_IMPL), .CLKS_PER_BIT(BIT_CYCLES)) dut (
        .clk(clk), .rst_n(rst_n), .uart_clk(clk), .uart_rst_n(rst_n), .uart_rx(serial_rx), .uart_tx(serial_tx), .irq_out(irq)
    );

    wire dma_busy = dut.g_dma.busy;
    wire [31:0] bytes_committed = dut.g_dma.bytes_done;
    wire uart_rx_wait = dut.rx_ready && !dut.rx_valid;
    wire uart_tx_wait = dut.tx_valid && !dut.tx_ready;
    wire cpu_progress = dut.mem_ready && dut.mem_valid;
    wire cpu_fetch = cpu_progress && dut.mem_instr;
    wire dma_request = dut.dma_htrans[1];
    wire [3:0] fabric_active = dut.u_bus.valid;
    wire [3:0] fabric_owner = dut.u_bus.u_fabric.owner;
    wire dma_owns_bus = |(fabric_active & fabric_owner);
    wire fifo_push = dut.u_apb.u_uart.u_tx_fifo.wr_en;
    // The serializer raises this pulse on the edge ending the stop bit.
    wire stop_done = dut.u_apb.u_uart.u_tx.tx_done;

    integer cycles=0, begin_cycle=-1, done_cycle=-1, commit_cycle=-1, wire_cycle=-1;
    integer test_case=0, mode=0, length=0, seen_mode=-1, tx_received=0, pushed=0, stops=0;
    integer overlap=0, rx_bus_free=0, tx_bus_free=0, irq_count=0, background_work=0;
    integer cpu_bg_cycles=0, cpu_bg_start=-1, dma_bg_start=-1, irq_cycle=-1, dest_writes=0;
    reg cpu_irq_previous=0, dma_case=0, observe=0, app_pass=0, init_counts=1;
    wire trace_write = cpu_progress && dut.mem_addr == TRACE_ADDR && dut.mem_wstrb == 4'b1111;

`ifdef DMA_BENCH
    dma_counters counters (
        .clk(clk), .init_counts(init_counts), .observe(observe), .case_id(test_case),
        .active(fabric_active), .complete(dut.u_bus.u_fabric.complete),
        .owner(fabric_owner), .grant0(dut.u_bus.u_fabric.grant0), .grant1(dut.u_bus.u_fabric.grant1),
        .pending(dut.u_bus.u_fabric.pending), .granted(dut.u_bus.u_fabric.granted),
        .selected_target({dut.u_bus.u_fabric.target[1],dut.u_bus.u_fabric.target[0]}), .hready(dut.hready)
    );
`endif

    // Sampling handshake signals before the edge updates their owners.
    always @(posedge clk) begin
        cycles = cycles+1;
        if (rst_n && dut.rst_n_sync) begin
            if (dut.u_cpu.trap) $fatal(1,"PicoRV32 trapped");
            if (dut.u_cpu.irq_active && !cpu_irq_previous) begin
                irq_count = irq_count+1;
                irq_cycle = cycles;
            end
            cpu_irq_previous = dut.u_cpu.irq_active;
            if (dma_busy && cpu_fetch) overlap = overlap+1;
            if (uart_rx_wait || uart_tx_wait) begin
                if (dma_request || dma_owns_bus)
                    $fatal(1,"peripheral wait held an AHB request or grant");
                if (uart_rx_wait && cpu_progress) rx_bus_free = rx_bus_free+1;
                if (uart_tx_wait && cpu_progress) tx_bus_free = tx_bus_free+1;
            end
            if (trace_write) begin
                case (dut.mem_wdata[31:28])
                    1: begin
                        begin_cycle = cycles;
                        seen_mode = {4'b0,dut.mem_wdata[27:0]};
                    end
                    2: begin
                        done_cycle = cycles;
                        background_work = {4'b0,dut.mem_wdata[27:0]};
                    end
                    3: app_pass = 1;
                    4: $fatal(1,"firmware failed, code %0d",dut.mem_wdata[27:0]);
                    default: $fatal(1,"unknown firmware trace marker");
                endcase
            end
`ifdef DMA_BENCH
            if (begin_cycle >= 0 && !dma_case && mode < 2 && cpu_progress &&
                dut.mem_wstrb != 0 && dut.mem_addr >= `bench_dst && dut.mem_addr < `bench_dst + length) begin
                dest_writes = dest_writes + (mode == 0 ? 4 : 1);
                if (dest_writes == length) commit_cycle = cycles;
            end
            if (begin_cycle >= 0 && dma_case && mode < 2 && commit_cycle < 0 &&
                bytes_committed == length)
                commit_cycle = cycles - 1;
            if (begin_cycle >= 0 && done_cycle < 0 && cpu_fetch) begin
                if (dut.mem_addr == `bench_background && dma_bg_start < 0) dma_bg_start = cycles;
                if (dut.mem_addr == `bench_cpu_work && cpu_bg_start < 0) cpu_bg_start = cycles;
                if (cpu_bg_start >= 0 && (dut.mem_addr < `bench_cpu_work ||
                    dut.mem_addr >= `bench_cpu_work_end)) begin
                    cpu_bg_cycles = cpu_bg_cycles + cycles - cpu_bg_start;
                    cpu_bg_start = -1;
                end
            end
`endif
            if (mode == 2 && begin_cycle >= 0) begin
                if (fifo_push) begin
                    pushed = pushed+1;
                    if (pushed == length) commit_cycle = cycles;
                end
                if (stop_done) begin
                    stops = stops+1;
                    if (stops == length) wire_cycle = cycles - 1;
                end
            end
        end
    end

    function [7:0] payload(input integer i);
        payload = 8'ha7 ^ i[7:0] ^ {i[4:0],3'b0} ^ {3'b0,i[7:3]};
    endfunction

    task send_byte(input [7:0] data);
        integer i;
        begin
            @(negedge clk);
            serial_rx = 0;
            #(BIT_NS);
            for (i=0; i<8; i=i+1) begin
                serial_rx = data[i];
                #(BIT_NS);
            end
            serial_rx = 1;
            #(BIT_NS);
        end
    endtask

    always @(negedge serial_tx) begin : decode_tx
        reg [7:0] data;
        integer bit_index;
        if (rst_n && mode == 2 && begin_cycle >= 0) begin
            #(BIT_NS + BIT_NS/2);
            for (bit_index=0; bit_index<8; bit_index=bit_index+1) begin
                data[bit_index] = serial_tx;
                #(BIT_NS);
            end
            if (data !== payload(tx_received) || serial_tx !== 1'b1)
                $fatal(1,"wire byte %0d got %h expected %h",tx_received,data,payload(tx_received));
            tx_received = tx_received+1;
        end
    end

    task send_payload;
        integer i;
        begin
            // Give CPU and DMA time to enter their RX wait path.
            repeat (BIT_CYCLES*2) @(negedge clk);
            for (i=0; i<length; i=i+1) send_byte(payload(i));
        end
    endtask

`ifdef DMA_BENCH
    integer m, n, l, a, cpu_service, report_stream, total_contention=0;
    initial begin
        report_stream = $fopen("dma-samples.csv","w");
        if (!report_stream) $fatal(1,"cannot create DMA samples");
        $fdisplay(report_stream,"%s",{"case,mode,bytes,contended,dma,clock_hz,clks_per_bit,cpu_cycles,",
            "elapsed_cycles,commit_cycles,wire_cycles,background_work,observation_cycles,",
            "rom_busy,sram_busy,apb_busy,default_busy,cpu_completions,dma_completions,",
            "cpu_stalls,dma_stalls,contended_requests,max_round_robin_losses"});
        for (m=0;m<3;m=m+1) for (n=0;n<3;n=n+1)
        for (l=0;l<2;l=l+1) for (a=0;a<2;a=a+1) begin
            @(negedge clk);
            rst_n=0; init_counts=1; observe=0;
            test_case=m*16+n*4+l*2+a; mode=m; length=16<<(n*2); dma_case=a!=0;
            begin_cycle=-1; done_cycle=-1; commit_cycle=-1; wire_cycle=-1;
            seen_mode=-1; dest_writes=0; app_pass=0; tx_received=0; pushed=0; stops=0;
            overlap=0; rx_bus_free=0; tx_bus_free=0; background_work=0;
            cpu_bg_cycles=0; cpu_bg_start=-1; dma_bg_start=-1; irq_cycle=-1; irq_count=0;
            cpu_irq_previous=0;
            repeat (6) @(negedge clk);
            rst_n=1; init_counts=0;
            wait (dut.u_apb.u_uart.rx_armed_sys);
            repeat (2) @(negedge clk);
            fork
                send_byte(test_case[7:0]);
                begin
                    while (begin_cycle < 0) @(negedge clk);
                    if (seen_mode != test_case) $fatal(1,"benchmark case mismatch");
                    observe=1;
                    fork
                        begin if (mode == 1) send_payload(); end
                        begin
                            while (commit_cycle < 0) @(negedge clk);
                            observe=0;
                        end
                    join
                end
            join
            while (!app_pass || (mode == 2 && wire_cycle < 0)) @(negedge clk);
            if (mode == 2 && (tx_received != length || pushed != length || stops != length ||
                wire_cycle <= commit_cycle)) $fatal(1,"TX FIFO/wire count mismatch");
            if (dma_case) begin
                if (irq_count != 1 || irq_cycle < dma_bg_start || dma_bg_start < begin_cycle ||
                    bytes_committed != length || overlap == 0)
                    $fatal(1,"DMA benchmark did not retire correctly");
                cpu_service = (dma_bg_start - begin_cycle) + (done_cycle - irq_cycle);
            end else begin
                if (irq_count) $fatal(1,"software path took a DMA interrupt");
                cpu_service = done_cycle - begin_cycle - cpu_bg_cycles;
            end
            if (cpu_service < 0 || done_cycle < commit_cycle) $fatal(1,"bad workload counters");
            total_contention = total_contention + counters.contended_requests;
            $fdisplay(report_stream,
                "%0d,%0d,%0d,%0d,%0d,50000000,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",
                test_case,mode,length,l,a,BIT_CYCLES,cpu_service,done_cycle-begin_cycle,
                commit_cycle-begin_cycle,mode == 2 ? wire_cycle-begin_cycle : 0,
                background_work,counters.cycles,counters.busy_cycles[0],counters.busy_cycles[1],
                counters.busy_cycles[2],counters.busy_cycles[3],counters.completions[0],
                counters.completions[1],counters.stalls[0],counters.stalls[1],
                counters.contended_requests,counters.worst_losses);
            $display("PASS: case=%0d mode=%0d bytes=%0d dma=%0d contended=%0d work=%0d",
                     test_case,mode,length,a,l,background_work);
        end
        if (total_contention == 0) $fatal(1,"no eligible competing request observed");
        $display("PASS: 36 benchmark workloads, byte-accurate payloads and bounded arbitration");
        $finish;
    end
    initial begin #400000000; $fatal(1,"DMA benchmark watchdog"); end
`else
    initial begin
        $dumpfile("dma-overlap.vcd");
        $dumpvars(0,clk,dma_busy,bytes_committed,uart_rx_wait,uart_tx_wait,
                  cpu_progress,cpu_fetch,dma_request,dma_owns_bus,serial_rx,serial_tx);
        repeat (5) @(negedge clk); rst_n=1;
        length=64;
        wait (seen_mode == 1);
        @(negedge clk);
        send_payload();
        wait (seen_mode == 2);
        mode=2;
        wait (app_pass && wire_cycle >= 0);
        @(negedge clk);
        if (tx_received != length || pushed != length || stops != length || irq_count != 3 ||
            overlap == 0 || rx_bus_free == 0 || tx_bus_free == 0)
            $fatal(1,"payload, IRQ, overlap or UART bus-free coverage missing");
        $display("METRIC cpu_fetch_during_dma=%0d cpu_ack_during_rx_wait=%0d cpu_ack_during_tx_wait=%0d fifo_to_last_stop=%0d",
                 overlap,rx_bus_free,tx_bus_free,wire_cycle-commit_cycle);
        $display("PASS: firmware copy, UART RX and UART TX, IRQ acknowledgement and CPU/DMA overlap");
        $finish;
    end
    initial begin #2000000; $fatal(1,"DMA smoke watchdog"); end
`endif
endmodule
