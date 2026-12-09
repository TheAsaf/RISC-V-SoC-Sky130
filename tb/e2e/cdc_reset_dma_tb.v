`timescale 1ns/1ps
module cdc_reset_dma_tb;
`ifndef TEST_MEM_IMPL
`define TEST_MEM_IMPL 2
`endif
    localparam [31:0] TRACE_ADDR=32'h102fc;
    localparam UART_HALF=7, UART_DIV=32, BIT_NS=2*UART_HALF*UART_DIV;
    reg clk=0, uart_clk=0, rst_n=0, uart_rst_n=0, pause_uart=0, rx=1;
    wire tx, irq;
    always #5 clk=!clk;
    initial begin
        #3;
        forever #(UART_HALF) if (!pause_uart) uart_clk=!uart_clk;
    end
    soc_top #(.CLKS_PER_BIT(UART_DIV), .MEM_IMPL(`TEST_MEM_IMPL)) dut (
        .clk(clk), .rst_n(rst_n), .uart_clk(uart_clk), .uart_rst_n(uart_rst_n),
        .uart_rx(rx), .uart_tx(tx), .irq_out(irq)
    );
    wire link_ready=dut.uart_online;
    wire uart_domain_ready=dut.u_apb.u_uart.uart_online;
    wire rx_armed=dut.u_apb.u_uart.rx_armed_sys;
    wire dma_busy=dut.g_dma.busy;
    wire [31:0] committed=dut.g_dma.bytes_done;
    wire dma_error=dut.g_dma.failed;
    wire dma_irq=dut.dma_irq;
    wire tx_stalled=dut.tx_valid && !dut.tx_ready;
    wire rx_stalled=dut.rx_ready && !dut.rx_valid;
    wire ownership=dut.own_rx || dut.own_tx;
    wire tx_fifo_push=dut.u_apb.u_uart.tx_push;
    wire rx_fifo_pop=dut.u_apb.u_uart.rx_pop;
    wire serial_busy=dut.u_apb.u_uart.serial_busy;
    integer phase=-1, completed=-1, sys_edges=0, uart_edges=0, copy_offline_progress=0;
    integer rx_abort_cycles=0, tx_abort_cycles=0;
    reg pass=0, allow_tx=0, stale_guard=0;
    wire [31:0] marker=dut.mem_wdata;

    always @(posedge uart_clk) uart_edges=uart_edges+1;
    always @(posedge clk) begin
        sys_edges=sys_edges+1;
        if (rst_n && dut.rst_n_sync) begin
            if (dut.u_cpu.trap) $fatal(1,"CPU trapped");
            if (!link_ready && (tx_fifo_push || rx_fifo_pop)) $fatal(1,"payload accepted before recovery");
            if (phase==0 && !link_ready && dut.u_bus.valid[1] && dut.u_bus.ready[1] &&
                dut.u_bus.write_access[1] && dut.u_bus.u_fabric.owner[1])
                copy_offline_progress=copy_offline_progress+1;
            if (dut.mem_valid && dut.mem_ready && dut.mem_addr==TRACE_ADDR &&
                dut.mem_wstrb==4'b1111) begin
                case (marker[31:28])
                    1: phase={4'b0,marker[27:0]};
                    2: completed={4'b0,marker[27:0]};
                    3: pass=1;
                    4: $fatal(1,"firmware reset check failed code=%0d",marker[27:0]);
                    default: $fatal(1,"unknown marker");
                endcase
            end
        end
    end
    always @(negedge tx)
        if (stale_guard && !allow_tx) $fatal(1,"pre-reset TX data emerged after restart");

    function [7:0] payload(input integer n);
        payload=8'ha7 ^ n[7:0] ^ {n[4:0],3'b0} ^ {3'b0,n[7:3]};
    endfunction
    task automatic send(input [7:0] data);
        integer b;
        begin
            @(negedge uart_clk); rx=0;
            #(BIT_NS);
            for (b=0;b<8;b=b+1) begin rx=data[b]; #(BIT_NS); end
            rx=1; #(BIT_NS);
        end
    endtask
    task automatic receive(input [7:0] expect_byte);
        integer b;
        reg [7:0] data;
        begin
            @(negedge tx); #(BIT_NS+BIT_NS/2);
            for (b=0;b<8;b=b+1) begin data[b]=tx; #(BIT_NS); end
            if (data!==expect_byte || tx!==1)
                $fatal(1,"post-reset wire byte=%h expected=%h stop=%b",data,expect_byte,tx);
        end
    endtask

    integer reset_at, restart_at, uart_at;
    always @(posedge dma_irq) if (!uart_rst_n) begin
        if (phase==1) rx_abort_cycles=sys_edges-reset_at;
        if (phase==2) tx_abort_cycles=sys_edges-reset_at;
    end
    initial begin
        $dumpfile("cdc-reset-dma.vcd");
        $dumpvars(0,clk,uart_clk,rst_n,uart_rst_n,pause_uart,uart_domain_ready,link_ready,rx_armed,dma_busy,committed,
                  dma_error,dma_irq,tx_stalled,rx_stalled,ownership,tx_fifo_push,rx_fifo_pop,
                  serial_busy,tx,rx,phase,completed);
        repeat (6) @(negedge clk);
        rst_n=1;
        @(negedge uart_clk); uart_rst_n=1;
        wait (phase==0 && dma_busy && committed>=32);
        @(negedge clk); #1; uart_rst_n=0;
        repeat (35) @(negedge clk);
        if (!dma_busy || copy_offline_progress<1 || link_ready)
            $fatal(1,"SRAM DMA failed to progress during UART-only reset");
        uart_rst_n=1;
        wait (completed==0);
        $display("COV reset 1 0");
        $display("METRIC m2m_commits_while_uart_offline=%0d",copy_offline_progress);

        wait (phase==1 && rx_stalled);
        send(payload(0)); send(payload(1)); send(payload(2));
        wait (committed==3 && rx_stalled);
        // Interrupt a frame at the wire, then continue its tail across reset.
        @(negedge uart_clk); rx=0;
        #(BIT_NS*2);
        @(negedge clk); #1; uart_rst_n=0; reset_at=sys_edges;
        repeat (8) @(negedge clk);
        if (committed!=3 || !dma_irq || ownership || link_ready)
            $fatal(1,"RX abort did not retain the committed prefix");
        uart_rst_n=1;
        repeat (6) begin rx=!rx; #(BIT_NS); end
        rx=1;
        wait (completed==1 && rx_armed);
        if (dut.u_apb.u_uart.irq || !dut.u_apb.u_uart.rx_empty)
            $fatal(1,"fragment appeared in recovered RX queue");

        $display("COV reset 1 1");

        wait (phase==2 && serial_busy && tx_stalled && committed==9 && !tx);
        @(negedge uart_clk); pause_uart=1;
        @(negedge clk); #1; uart_rst_n=0; reset_at=sys_edges;
        #1;
        if (tx!==1 || dut.u_apb.u_uart.sys_transport_online) $fatal(1,"paused UART failed to flush asynchronously");
        stale_guard=1;
        repeat (8) @(negedge clk);
        if (committed!=9 || !dma_irq || ownership)
            $fatal(1,"TX abort did not retain its committed FIFO prefix");
        uart_rst_n=1;
        repeat (12) @(negedge clk);
        if (link_ready) $fatal(1,"recovery with UART clock paused");
        restart_at=sys_edges; uart_at=uart_edges;
        pause_uart=0;
        wait (link_ready);
        $display("METRIC tx_reset_sys_cycles_before_restart=%0d uart_link_recovery_sys_cycles=%0d uart_edges=%0d",
                 sys_edges-reset_at,sys_edges-restart_at,uart_edges-uart_at);
        wait (phase==3 && rx_stalled);
        send(8'h71); send(8'h8c);
        wait (completed==3 && phase==4);
        allow_tx=1; receive(8'h71); receive(8'h8c);
        wait (pass);
        if (completed!=4 || !dut.tx_idle || dma_irq || !link_ready)
            $fatal(1,"post-reset TX did not finish cleanly");
        $display("COV reset 1 2");
        $display("METRIC rx_abort_prefix=3 tx_abort_prefix=9 rx_abort_sys_cycles=%0d tx_abort_sys_cycles=%0d",
                 rx_abort_cycles,tx_abort_cycles);
        $display("PASS: UART-only reset, committed DMA prefixes, SRAM DMA continuity, paused clock and clean UART retry");
        $finish;
    end
    initial begin #2500000; $fatal(1,"CDC SoC watchdog phase=%d committed=%d ready=%b armed=%b",phase,committed,link_ready,rx_armed); end
endmodule
