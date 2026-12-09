`timescale 1ns/1ps
module cdc_fifo_case #(
    parameter ID=0, WR_HALF=3, RD_HALF=8, DRIFT=0
) (output reg done=0);
    reg wclk=0, rclk=0, wr_rst_n=0, rd_rst_n=0, pause_rd=0;
    always #(WR_HALF) wclk=!wclk;
    integer half_edges=0;
    always begin
        #(RD_HALF + ((DRIFT && half_edges%7==0) ? 1 : 0));
        if (!pause_rd) rclk=!rclk;
        half_edges=half_edges+1;
    end
    wire wl, rl, wo, ro, full, empty;
    reg wen=0, ren=0;
    reg [7:0] wdata=0;
    wire [7:0] rdata;
    uart_reset_link linkup (
        .sys_clk(wclk), .uart_clk(rclk), .sys_reset_n(wr_rst_n), .uart_reset_n(rd_rst_n),
        .sys_local_n(wl), .uart_local_n(rl), .sys_online(wo), .uart_online(ro)
    );
    async_fifo_gray fifo (
        .wr_clk(wclk), .wr_reset_n(wl), .wr_enable(wo), .wr_en(wen),
        .wr_data(wdata), .wr_full(full), .wr_empty(),
        .rd_clk(rclk), .rd_reset_n(rl), .rd_enable(ro), .rd_en(ren), .rd_data(rdata), .rd_empty(empty)
    );

    function [7:0] pattern(input integer n, input bit epoch);
        pattern = n[7:0] ^ (epoch ? 8'hcd : 8'h39);
    endfunction

    integer put=0, got=0, rd_ticks=0, launch_tick=-1, first_visible=-1;
    integer full_samples=0, idle_samples=0, recovered=0;
    reg epoch=0;
    always @(posedge wclk) if (wo) begin
        if (wen && !full) begin
            if (put==0) launch_tick=rd_ticks;
            put=put+1;
        end
        if (full) full_samples=full_samples+1;
    end
    always @(posedge rclk) begin
        rd_ticks=rd_ticks+1;
        if (ro) begin
            if (ren && !empty) begin
                if (got>=put || rdata !== pattern(got,epoch))
                    $fatal(1,"FIFO case %0d epoch %0d item %0d got %h expected %h",ID,epoch,got,rdata,pattern(got,epoch));
                got=got+1;
            end
            if (empty) idle_samples=idle_samples+1;
            #1;
            if (!empty && launch_tick>=0 && first_visible<0)
                first_visible=rd_ticks-launch_tick;
        end
    end

    task automatic emit(input integer goal);
        begin
            while (put<goal) begin
                @(negedge wclk);
                wdata=pattern(put,epoch); wen=put<goal;
            end
            wen=0;
        end
    endtask

    integer first_latency, reset_tick;
    time window_start, elapsed_ns;
    initial begin
        repeat (4) @(negedge wclk);
        wr_rst_n=1; rd_rst_n=1;
        wait (wo && ro);
        emit(8);
        if (!full || put!=8 || got!=0) $fatal(1,"full transition missing case %0d",ID);
        @(negedge rclk); pause_rd=1;
        repeat (8) @(negedge wclk);
        if (!full) $fatal(1,"paused consumer freed FIFO space");
        pause_rd=0;
        repeat (3) @(negedge rclk);
        if (empty || first_visible<2 || first_visible>4) $fatal(1,"visibility case %0d latency %0d",ID,first_visible);
        first_latency=first_visible;
        @(negedge rclk); ren=1;
        wait (got==8);
        @(negedge rclk);
        if (!empty) $fatal(1,"empty after draining capacity");
        window_start=$time;
        emit(104);
        wait (got==104);
        elapsed_ns=$time-window_start;
        @(negedge rclk); ren=0;
        if (!empty || !full_samples || !idle_samples) $fatal(1,"wrap/transition coverage");

        emit(112); // A full queue that must be forgotten on reset.
        @(negedge rclk); pause_rd=1;
        @(negedge wclk); #1;
        if (ID==1) rd_rst_n=0;
        else wr_rst_n=0;
        #1;
        if (wo || ro || !empty || full) $fatal(1,"either reset failed asynchronous invalidation");
        put=0; got=0; epoch=1; first_visible=-1; launch_tick=-1;
        repeat (3) @(negedge wclk);
        wr_rst_n=1; rd_rst_n=1;
        repeat (8) @(negedge wclk);
        if (wo || ro) $fatal(1,"opened link with paused reset domain");
        reset_tick=rd_ticks;
        pause_rd=0;
        wait (wo && ro);
        recovered=rd_ticks-reset_tick;
        @(negedge rclk);
        if (!empty) $fatal(1,"old contents after reset");
        ren=1;
        emit(48);
        wait (got==48);
        @(negedge rclk);
        if (!empty) $fatal(1,"reset generation empty transition");
        $display("METRIC fifo_case=%0d wr_nominal_ns=%0d rd_nominal_ns=%0d drift=%0d enqueue_to_visible_rd_cycles=%0d recovery_rd_cycles=%0d streaming_bytes=96 streaming_elapsed_ns=%0d",
                 ID,2*WR_HALF,2*RD_HALF,DRIFT,first_latency,recovered,elapsed_ns);
        done=1;
    end
endmodule

module cdc_serial_case #(
    parameter ID=0, SYS_HALF=5, HALF_UART=7, DRIFT=0
) (output reg done=0);
    localparam [31:0] BASE=32'h20000000;
    localparam BIT_NS=16*2*HALF_UART;
    reg clk=0, uart_clk=0, rst_n=0, uart_rst_n=0, pause_sys=0, pause_uart=0;
    reg rx=1;
    integer sys_edges=0;
    always begin
        #(SYS_HALF + ((DRIFT && sys_edges%9==0) ? 1 : 0));
        if (!pause_sys) clk=!clk;
        sys_edges=sys_edges+1;
    end
    always #(HALF_UART) if (!pause_uart) uart_clk=!uart_clk;
    reg sel=0, en=0, write_op=0;
    reg [31:0] address=0, wdata=0;
    wire ready, error, irq, tx, online, tx_idle;
    wire [31:0] rdata;
    uart_apb #(.CLKS_PER_BIT(16)) dut (
        .clk(clk), .rst_n(rst_n), .uart_clk(uart_clk), .uart_rst_n(uart_rst_n),
        .paddr(address), .pwdata(wdata), .psel(sel), .penable(en), .pwrite(write_op), .pstrb(4'b0001),
        .pready(ready), .pslverr(error), .prdata(rdata), .uart_rx(rx), .uart_tx(tx), .irq(irq),
        .online(online), .own_rx(1'b0), .own_tx(1'b0), .dma_rx_ready(1'b0),
        .dma_tx_valid(1'b0), .dma_tx_data(8'b0), .dma_rx_valid(), .dma_tx_ready(),
        .dma_rx_data(), .tx_idle(tx_idle)
    );

    task automatic apb(input bit wr, input integer offset, input [7:0] data,
                       input bit bad, output [7:0] value);
        begin
            @(negedge clk);
            sel=1; en=0; address=BASE+offset; write_op=wr; wdata={24'b0,data};
            @(negedge clk); en=1;
            @(posedge clk);
            while (!ready) @(posedge clk);
            if (error !== bad) $fatal(1,"APB offset=%0d write=%b error=%b expected=%b",offset,wr,error,bad);
            value=rdata[7:0];
            @(negedge clk); sel=0; en=0;
        end
    endtask

    task automatic drive(input [7:0] data, input bit parity, odd, corrupt, bad_stop);
        integer b;
        begin
            @(negedge uart_clk); rx=0;
            #(BIT_NS);
            for (b=0;b<8;b=b+1) begin rx=data[b]; #(BIT_NS); end
            if (parity) begin rx=(^data)^odd^corrupt; #(BIT_NS); end
            rx=!bad_stop; #(BIT_NS);
            rx=1; #(BIT_NS);
        end
    endtask
    task automatic decode(input [7:0] expected, input bit odd);
        integer b;
        reg [7:0] seen;
        begin
            @(negedge tx);
            #(BIT_NS+BIT_NS/2);
            for (b=0;b<8;b=b+1) begin seen[b]=tx; #(BIT_NS); end
            if (seen!==expected || tx!==((^expected)^odd))
                $fatal(1,"TX parity/data changed in flight, data %h expected %h",seen,expected);
            #(BIT_NS);
            if (tx!==1) $fatal(1,"bad TX stop");
        end
    endtask

    task automatic rx_matrix;
        integer mode, queued, outcome, count, pos, expected;
        reg [7:0] status, data, config_bits;
        begin
            for (mode=0; mode<3; mode=mode+1)
            for (queued=0; queued<3; queued=queued+1)
            for (outcome=0; outcome<4; outcome=outcome+1) begin
                // 8N1 never enters S_PARITY.
                if (mode!=0 || (outcome & 1)==0) begin
                    config_bits=mode==0 ? 8'h04 : mode==1 ? 8'h05 : 8'h07;
                    apb(1,12,config_bits,0,data);
                    apb(1,8,8'h70,0,data);
                    count=queued==0 ? 0 : queued==1 ? 2 : 8;
                    for (pos=0; pos<count; pos=pos+1)
                        drive(8'h40+pos[7:0],mode!=0,mode==2,0,0);
                    drive(8'h73,mode!=0,mode==2,outcome[0],outcome[1]);
                    apb(0,8,0,0,status);
                    expected=outcome==0 && count<8 ? count+1 : count;
                    if (status[6:4] !== {outcome==0 && count==8,outcome[0],outcome[1]} ||
                        status[7] !== (expected==0))
                        $fatal(1,"UART covered state mismatch mode=%0d queue=%0d outcome=%0d status=%h",
                               mode,queued,outcome,status);
                    for (pos=0;pos<expected;pos=pos+1) begin
                        apb(0,4,0,0,data);
                        if (data !== (pos<count ? 8'h40+pos[7:0] : 8'h73))
                            $fatal(1,"UART covered byte order changed");
                    end
                    apb(0,8,0,0,status);
                    if (!status[7]) $fatal(1,"UART RX queue did not drain");
                    $display("COV uart %0d %0d %0d",mode,queued,outcome);
                end
            end
        end
    endtask

    reg [7:0] value, spare;
    integer i, flags_reports=0;
    reg no_stale_tx=0;
    always @(negedge tx)
        if (no_stale_tx) $fatal(1,"case %0d pre-reset byte appeared after system-only reset",ID);
    always @(posedge clk) if (dut.u_uart.new_events != 0) flags_reports=flags_reports+1;
    initial begin
        if (ID==0) begin
            $dumpfile("uart-cdc-unit.vcd");
            $dumpvars(0,clk,uart_clk,rst_n,uart_rst_n,online,tx,rx,ready,irq);
        end
        repeat (5) @(negedge clk);
        rst_n=1; uart_rst_n=1;
        wait (dut.u_uart.rx_armed_sys && online);
        apb(1,12,8'h05,0,value);
        fork
            begin decode(8'ha3,0); decode(8'h72,1); end
            begin
                apb(1,0,8'ha3,0,value);
                @(negedge tx);
                repeat (40) @(negedge uart_clk);
                apb(1,12,8'h07,0,value);
                apb(1,0,8'h72,0,value);
            end
        join
        wait (tx_idle);

        fork
            drive(8'h5a,1,1,0,0);
            begin
                @(negedge rx);
                repeat (45) @(negedge uart_clk);
                apb(1,12,8'h05,0,value);
            end
        join
        apb(0,4,0,0,value);
        if (value !== 8'h5a) $fatal(1,"RX parity changed in flight");
        apb(0,8,0,0,value);
        if (value[6:4]) $fatal(1,"valid parity test flagged an error");
        $display("PASS: serial case %0d acknowledged configuration and per-frame TX/RX parity",ID);

        @(negedge clk); pause_sys=1;
        drive(8'h9a,1,0,1,0);
        drive(8'hc1,1,0,0,1);
        if (!dut.u_uart.u_events.pending[0]) $fatal(1,"event while acknowledgement pending was lost");
        pause_sys=0;
        wait (dut.u_uart.errors[1:0] == 2'b11);
        if (flags_reports<2) $fatal(1,"acknowledged error event reports missing");

        fork
            drive(8'h13,1,0,1,0);
            begin
                while (!(dut.u_uart.new_events[1] && dut.u_uart.errors[1])) @(negedge clk);
                address=BASE+8; sel=1; en=1; write_op=1; wdata=32'h30;
                @(posedge clk);
                if (!ready || error) $fatal(1,"W1C not accepted");
                @(negedge clk); sel=0; en=0;
                if (dut.u_uart.errors[1:0] !== 2'b10) $fatal(1,"new error lost against W1C");
            end
        join
        apb(1,8,8'h70,0,value);
        apb(1,12,8'h04,0,value);
        for (i=0;i<10;i=i+1) drive(8'h20+i[7:0],0,0,0,0);
        apb(0,8,0,0,value);
        if (!value[6] || !irq) $fatal(1,"RX overrun or IRQ missing");
        for (i=0;i<8;i=i+1) begin
            apb(0,4,0,0,value);
            if (value !== 8'h20+i[7:0]) $fatal(1,"RX overrun changed FIFO order");
        end
        if (irq) $fatal(1,"RX IRQ remained after queue drained");
        $display("PASS: serial case %0d paused destination, pending errors, W1C priority and RX overrun",ID);

        @(negedge uart_clk); pause_uart=1;
        fork
            apb(1,12,8'h03,1,spare);
            begin
                wait (dut.u_uart.cfg_inflight);
                @(negedge clk); #1; uart_rst_n=0;
                repeat (4) @(negedge clk);
                uart_rst_n=1;
                repeat (5) @(negedge clk);
                if (online) $fatal(1,"link resumed with paused UART clock");
                pause_uart=0;
            end
        join
        wait (online);
        apb(0,12,0,0,value);
        if (value[2:0] || !value[7]) $fatal(1,"old config after mailbox reset");
        apb(0,8,0,0,value);
        if (!value[7] || value[6:4] || !tx_idle) $fatal(1,"old status after transport reset");


        // Keep old bytes in both directions and pulse only system reset.
        wait (dut.u_uart.rx_armed_sys);
        drive(8'h91,0,0,0,0);
        apb(0,8,0,0,value);
        if (value[7]) $fatal(1,"case %0d RX not populated",ID);
        @(negedge uart_clk); pause_uart=1;
        apb(1,0,8'h35,0,value);
        apb(1,0,8'h52,0,value);
        if (tx_idle) $fatal(1,"case %0d TX not populated",ID);
        @(negedge clk); #1;
        no_stale_tx=1; rst_n=0;
        repeat (5) @(negedge clk);
        rst_n=1;
        repeat (6) @(negedge clk);
        if (online) $fatal(1,"case %0d early release after system-only reset",ID);
        pause_uart=0;
        wait (online && dut.u_uart.rx_armed_sys);
        apb(0,8,0,0,value);
        if (!value[7] || !tx_idle || irq) $fatal(1,"case %0d old FIFO state after system-only reset",ID);
        drive(8'h6e,0,0,0,0);
        apb(0,4,0,0,value);
        if (value !== 8'h6e) $fatal(1,"case %0d stale RX after system-only reset",ID);
        $display("PASS: serial case %0d both queues flushed on system-only reset",ID);
        if (ID==0 && $test$plusargs("coverage")) rx_matrix();
        $display("METRIC serial_case=%0d sys_nominal_ns=%0d uart_nominal_ns=%0d drift=%0d event_reports=%0d",
                 ID,2*SYS_HALF,2*HALF_UART,DRIFT,flags_reports);
        done=1;
    end
endmodule

module uart_cdc_tb;
    wire [2:0] fifo_done, serial_done;
    cdc_fifo_case #(.ID(0),.WR_HALF(3),.RD_HALF(8)) fast_slow (fifo_done[0]);
    cdc_fifo_case #(.ID(1),.WR_HALF(9),.RD_HALF(4)) slow_fast (fifo_done[1]);
    cdc_fifo_case #(.ID(2),.WR_HALF(6),.RD_HALF(7),.DRIFT(1)) drifting (fifo_done[2]);
    cdc_serial_case #(.ID(0),.SYS_HALF(3),.HALF_UART(8)) serial_fast_slow (serial_done[0]);
    cdc_serial_case #(.ID(1),.SYS_HALF(9),.HALF_UART(4)) serial_slow_fast (serial_done[1]);
    cdc_serial_case #(.ID(2),.SYS_HALF(6),.HALF_UART(7),.DRIFT(1)) serial_drifting (serial_done[2]);
    initial begin
        wait (&fifo_done && &serial_done);
        $display("PASS: fast/slow and drifting FIFO and UART scoreboards, wraparound, paused clocks and reset recovery");
        $finish;
    end
    initial begin
        if ($test$plusargs("coverage")) #2500000; else #350000;
        $fatal(1,"CDC unit watchdog serial=%b fifo=%b",serial_done,fifo_done);
    end
endmodule
