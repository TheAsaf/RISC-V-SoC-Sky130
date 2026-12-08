`timescale 1ns/1ps
module dma_tb;
    localparam [31:0] SRAM=32'h10000, RX=32'h20000004, TX=32'h20000000;
    localparam [7:0] COPY=8'hf9, PERIPH_RX=8'he3, PERIPH_TX=8'hd5;
    reg clk=0, rst_n=0;
    always #5 clk = !clk;

    reg access=0, pwrite=0;
    reg [11:0] paddr=0;
    reg [31:0] pwdata=0;
    reg [3:0] pstrb=15;
    wire pready, pslverr, irq, busy, finished, failed, start;
    wire [31:0] prdata, src, dst, length, bytes_done, fault;
    wire [15:0] timeout_cycles;
    wire [7:0] ctrl;
    wire [3:0] fault_code;
    dma_regs regs (
        .clk(clk), .rst_n(rst_n), .access(access), .pwrite(pwrite), .paddr(paddr), .pwdata(pwdata),
        .pstrb(pstrb), .pready(pready), .pslverr(pslverr), .prdata(prdata), .src_addr(src),
        .dst_addr(dst), .length(length), .timeout_cycles(timeout_cycles), .start(start),
        .start_ctrl(ctrl), .busy(busy), .finished(finished), .failed(failed), .fault_code(fault_code),
        .bytes_done(bytes_done), .fault_addr(fault), .irq(irq)
    );

    reg uart_online=1, rx_valid=0, tx_ready=0;
    reg [7:0] rx_data=0;
    wire rx_ready, tx_valid, own_rx, own_tx;
    wire [7:0] tx_data;
    wire request, write_access, accept, response, error;
    wire [31:0] addr, wdata, rdata, haddr, hwdata;
    wire [2:0] size, hsize;
    wire [1:0] htrans, hready, hresp;
    wire hwrite;
    wire [63:0] hrdata;
    dma_engine engine (
        .clk(clk), .rst_n(rst_n), .start(start), .ctrl(ctrl), .src_addr(src), .dst_addr(dst),
        .length(length), .timeout_cycles(timeout_cycles), .busy(busy), .finished(finished),
        .failed(failed), .bytes_done(bytes_done), .fault_addr(fault), .fault_code(fault_code),
        .request(request), .write_access(write_access), .addr(addr), .wdata(wdata), .size(size),
        .accept(accept), .response(response), .error(error), .rdata(rdata),
        .uart_online(uart_online), .rx_valid(rx_valid), .tx_ready(tx_ready), .rx_data(rx_data),
        .rx_ready(rx_ready), .tx_valid(tx_valid), .tx_data(tx_data), .own_rx(own_rx), .own_tx(own_tx)
    );
    dma_ahbl_master master (
        .clk(clk), .rst_n(rst_n), .request(request), .write_access(write_access), .addr(addr),
        .data(wdata), .size(size), .accept(accept), .response(response), .error(error), .rdata(rdata),
        .haddr(haddr), .hwdata(hwdata), .hsize(hsize), .htrans(htrans), .hwrite(hwrite),
        .hready(hready[1]), .hresp(hresp[1]), .hrdata(hrdata[63:32])
    );

    reg [1:0] cpu_trans=0;
    wire [3:0] t_valid, t_write, t_ready, t_error;
    wire [127:0] t_addr, t_data, t_rdata;
    wire [11:0] t_size;
    reg hold_read=0, hold_write=0, inject=0;
    reg [31:0] fault_at=0;
    reg [31:0] mem [0:255];
    wire [31:0] ram_addr=t_addr[63:32];
    wire [7:0] word_index=ram_addr[9:2];
    wire [3:0] lanes;
    ahbl_lanes mask (.offset(ram_addr[1:0]), .size(t_size[5:3]), .lanes(lanes));
    ahbl_fabric fabric (
        .clk(clk), .rst_n(rst_n), .haddr({haddr, SRAM+32'hf0}), .hwdata({hwdata,32'b0}),
        .hsize({hsize,3'd2}), .hburst(6'b0), .htrans({htrans,cpu_trans}), .hwrite({hwrite,1'b0}),
        .hrdata(hrdata), .hready(hready), .hresp(hresp), .t_valid(t_valid), .t_write(t_write),
        .t_addr(t_addr), .t_wdata(t_data), .t_size(t_size), .t_ready(t_ready), .t_error(t_error),
        .t_rdata(t_rdata)
    );
    assign t_ready = {t_valid[3:2], t_valid[1] && !(t_write[1] ? hold_write : hold_read), t_valid[0]};
    assign t_error = {1'b1, 1'b0, inject && t_write[1] && ram_addr == fault_at, 1'b0};
    assign t_rdata = {64'b0, mem[word_index], 32'b0};

    reg uart_access=0, uart_write=0;
    reg [31:0] uart_addr=0;
    wire uart_pready, uart_error;
    uart_apb #(.CLKS_PER_BIT(16), .ENABLE_DMA(1)) uart_check (
        .clk(clk), .rst_n(rst_n), .uart_clk(clk), .uart_rst_n(rst_n), .paddr(uart_addr), .pwdata(32'b0),
        .psel(uart_access), .penable(uart_access), .pwrite(uart_write), .pstrb(4'b0001),
        .pready(uart_pready), .pslverr(uart_error), .prdata(), .uart_rx(1'b1), .uart_tx(), .irq(), .online(),
        .own_rx(own_rx), .own_tx(own_tx), .dma_rx_ready(1'b0), .dma_tx_valid(1'b0),
        .dma_tx_data(8'b0), .dma_rx_valid(), .dma_tx_ready(), .dma_rx_data(), .tx_idle()
    );

    integer lane, writes=0, reads=0, cpu_completions=0, rx_pops=0, tx_pushes=0;
    always @(posedge clk) if (rst_n) begin
        if (t_valid[1] && t_ready[1] && !t_error[1]) begin
            if (t_write[1]) begin
                writes = writes + 1;
                for (lane=0; lane<4; lane=lane+1)
                    if (lanes[lane]) mem[word_index][lane*8+:8] <= t_data[32+lane*8+:8];
            end else if (fabric.owner[1]) reads = reads + 1;
            else cpu_completions = cpu_completions + 1;
        end
        if (rx_valid && rx_ready) rx_pops = rx_pops + 1;
        if (tx_ready && tx_valid) tx_pushes = tx_pushes + 1;
        if (((rx_ready && !rx_valid) || (tx_valid && !tx_ready)) &&
            (htrans[1] || (t_valid[1] && fabric.owner[1])))
            $fatal(1,"UART wait occupies AHB");
    end

    task automatic wr(input [11:0] a, input [31:0] d, input expect_error);
        begin
            @(negedge clk); paddr=a; pwdata=d; access=1; pwrite=1;
            @(posedge clk);
            if (!pready || pslverr !== expect_error) $fatal(1,"APB write %h error=%b",a,pslverr);
            @(negedge clk); access=0;
        end
    endtask
    task automatic launch(input [31:0] a,b,n, input [7:0] c);
        begin
            wr(0,a,0); wr(4,b,0); wr(8,n,0); wr(12,{24'b0,c},0);
        end
    endtask
    task automatic terminal(input [3:0] code, input [31:0] expected_bytes, expected_fault);
        begin
            while (!irq) @(negedge clk);
            paddr=16; #1;
            if (prdata[7:0] !== {code,1'b1,code!=0,code==0,1'b0} ||
                bytes_done !== expected_bytes || fault !== expected_fault)
                $fatal(1,"status %h done %d fault %h expected code %d done %d fault %h",
                       prdata,bytes_done,fault,code,expected_bytes,expected_fault);
            repeat (2) @(negedge clk);
            if (!irq) $fatal(1,"completion IRQ was not sticky");
            wr(16,code ? 2 : 4,0);
            if (!irq) $fatal(1,"wrong W1C bit cleared IRQ");
            wr(16,code ? 4 : 2,0);
            if (irq) $fatal(1,"acknowledged IRQ remained asserted");
        end
    endtask
    task automatic uart_access_check(input [31:0] a, input wr_en, expect_error);
        begin
            @(negedge clk); uart_addr=a; uart_access=1; uart_write=wr_en;
            @(posedge clk);
            if (!uart_pready || uart_error !== expect_error) $fatal(1,"UART ownership %h",a);
            @(negedge clk); uart_access=0;
        end
    endtask

    reg fairness=0;
    reg [1:0] eligible_prev=0, old_transfer=0;
    wire [1:0] eligible=fabric.pending & ~fabric.granted;
    integer p, losses [0:1], competing_requests=0;
    always @(posedge clk) if (fairness) begin
        for (p=0;p<2;p=p+1) if (eligible[p]) begin
            if (!eligible_prev[p]) begin
                losses[p]=0;
                old_transfer[p]=t_valid[1];
                if (eligible[1-p] || (t_valid[1] && fabric.owner[1] != (p != 0)))
                    competing_requests=competing_requests+1;
            end
            if (t_valid[1] && t_ready[1]) begin
                if (!old_transfer[p] && fabric.owner[1] != (p != 0)) losses[p]=losses[p]+1;
                old_transfer[p]=0;
                if (losses[p] > 1) $fatal(1,"port %0d exceeded the finite-response fairness bound",p);
            end
        end
        eligible_prev=eligible;
    end

    integer i, before_writes, before_reads, previous_pops, before_cpu;
    initial begin
        for (i=0;i<256;i=i+1) mem[i]=32'habc00000+i;
        repeat (3) @(negedge clk); rst_n=1;
        wr(20,0,1); wr(12'h020,0,1);
        pstrb=1; wr(0,SRAM,1); pstrb=15;
        before_writes=writes; before_reads=reads;
        launch(SRAM,SRAM+64,4,8'hf7); terminal(1,0,0);
        launch(SRAM,SRAM+64,4,8'hf1); terminal(1,0,0);
        launch(SRAM,SRAM+64,0,COPY); terminal(2,0,0);
        launch(SRAM,SRAM+64,6,COPY); terminal(2,0,0);
        launch(SRAM+1,SRAM+64,4,COPY); terminal(3,0,SRAM+1);
        launch(SRAM,SRAM+65,4,COPY); terminal(4,0,SRAM+65);
        launch(SRAM+1020,SRAM+64,8,COPY); terminal(3,0,SRAM+1020);
        launch(SRAM,SRAM+64,32'hffffffff & ~32'd3,COPY); terminal(3,0,SRAM);
        launch(SRAM,SRAM+4,8,COPY); terminal(5,0,SRAM+4);
        launch(RX,SRAM,1,PERIPH_RX | 8'h10); terminal(3,0,RX);
        launch(SRAM,TX,1,PERIPH_TX | 8'h20); terminal(4,0,TX);
        if (writes != before_writes || reads != before_reads) $fatal(1,"invalid config touched SRAM");
        $display("PASS: APB register protection, all configuration errors and W1C IRQ");

        hold_read=1;
        launch(SRAM,SRAM+64,8,8'he9); // fixed source
        wait (t_valid[1]);
        repeat (4) @(negedge clk);
        if (bytes_done || !busy) $fatal(1,"early source completion");
        wr(12,32'hffffffff,1);
        wr(8,0,1);
        hold_write=1; hold_read=0;
        wait (t_valid[1] && t_write[1]); #1;
        repeat (5) begin
            @(negedge clk);
            if (bytes_done || t_data[63:32] !== mem[0] || ram_addr != SRAM+64)
                $fatal(1,"buffer or write address changed during stall");
        end
        cpu_trans=2;
        hold_write=0;
        terminal(0,8,0);
        @(negedge clk); cpu_trans=0;
        repeat (5) @(negedge clk);
        if (mem[16] !== mem[0] || mem[17] !== mem[0] || cpu_completions == 0)
            $fatal(1,"fixed source or CPU progress");
        launch(SRAM,SRAM+80,8,8'hd9); terminal(0,8,0);
        if (mem[20] !== mem[1]) $fatal(1,"fixed destination");

        inject=1; fault_at=SRAM+100;
        before_writes=writes;
        launch(SRAM,SRAM+96,12,COPY); terminal(6,4,SRAM+100);
        if (writes != before_writes+1 || mem[24] !== mem[0] || mem[26] !== 32'habc0001a)
            $fatal(1,"error changed uncommitted suffix");

        fault_at=SRAM+129;
        previous_pops=rx_pops;
        launch(RX,SRAM+128,3,PERIPH_RX);
        uart_access_check(RX,0,1);
        uart_access_check(TX+8,0,0);
        repeat (5) @(negedge clk);
        if (!own_rx || bytes_done != 0) $fatal(1,"RX unexpectedly completed");
        rx_data=8'ha1; rx_valid=1;
        terminal(6,1,SRAM+129);
        rx_valid=0; inject=0;
        if (rx_pops != previous_pops+2 || mem[32][7:0] !== 8'ha1)
            $fatal(1,"RX prefix or documented popped byte loss incorrect");

        launch(SRAM+1,TX,2,PERIPH_TX);
        uart_access_check(TX,1,1);
        uart_access_check(TX+8,0,0);
        wait (tx_valid);
        repeat (5) begin
            @(negedge clk);
            if (!own_tx || !tx_valid || tx_data !== mem[0][15:8] || bytes_done)
                $fatal(1,"TX buffer not stable during backpressure");
        end
        tx_ready=1;
        terminal(0,2,0);
        tx_ready=0;
        if (tx_pushes != 2) $fatal(1,"duplicate TX pushes");
        wr(28,3,0);
        launch(RX,SRAM,1,PERIPH_RX); terminal(8,0,RX);
        launch(SRAM,TX,1,PERIPH_TX); terminal(8,0,TX);
        wr(28,0,0);
        launch(RX,SRAM,1,PERIPH_RX);
        repeat (5) @(negedge clk);
        uart_online=0;
        terminal(7,0,RX);
        uart_online=1;

        before_cpu=cpu_completions;
        before_reads=reads;
        cpu_trans=2;
        fairness=1;
        launch(SRAM,SRAM+512,128,COPY);
        terminal(0,128,0);
        fairness=0;
        cpu_trans=0;
        if (cpu_completions <= before_cpu+32 || reads != before_reads+32 || competing_requests == 0)
            $fatal(1,"sustained contention coverage missing");
        $display("PASS: SRAM round-robin bound under sustained CPU and DMA requests (%0d contenders)",
                 competing_requests);

        $display("PASS: stalled source/destination, busy START rejection, concurrency, fixed endpoints, UART ownership, partial prefix, timeout and reset");
        $finish;
    end
    initial begin #30000; $fatal(1,"DMA unit watchdog"); end
endmodule
