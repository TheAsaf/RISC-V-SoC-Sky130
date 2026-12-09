`timescale 1ns/1ps
module dma_matrix_tb;
    localparam [31:0] SRAM = 32'h10000, UART_RX = 32'h20000004, UART_TX = 32'h20000000;
    reg clk=0, rst_n=0, start=0, accept=0, response=0, error=0;
    reg rx_valid=0, tx_ready=0;
    reg [7:0] ctrl=0, rx_data=0;
    reg [31:0] src=0, dst=0, len=0, rdata=0;
    wire busy, finished, failed, request, write_access, rx_ready, tx_valid;
    wire [31:0] bytes_done, fault_addr, addr, wdata;
    wire [3:0] fault_code;
    wire [2:0] size;
    wire [7:0] tx_data;
    always #5 clk = !clk;
    dma_engine dut (
        .clk(clk), .rst_n(rst_n), .start(start), .ctrl(ctrl),
        .src_addr(src), .dst_addr(dst), .length(len), .timeout_cycles(16'd0),
        .busy(busy), .finished(finished), .failed(failed), .bytes_done(bytes_done),
        .fault_addr(fault_addr), .fault_code(fault_code), .request(request),
        .write_access(write_access), .addr(addr), .wdata(wdata), .size(size),
        .accept(accept), .response(response), .error(error), .rdata(rdata),
        .uart_online(1'b1), .rx_valid(rx_valid), .tx_ready(tx_ready), .rx_data(rx_data),
        .rx_ready(rx_ready), .tx_valid(tx_valid), .tx_data(tx_data), .own_rx(), .own_tx()
    );

    task automatic bus(input bit write_op, input [31:0] address, data,
                       input [2:0] access_size, input integer stall, input bit fault);
        begin
            while (!request) @(negedge clk);
            repeat (stall) begin
                if (!request || addr !== address || write_access !== write_op ||
                    (write_op && wdata !== data))
                    $fatal(1,"DMA request changed under backpressure");
                @(negedge clk);
            end
            if (!request || addr !== address || write_access !== write_op || size !== access_size ||
                (write_op && wdata !== data))
                $fatal(1,"unexpected DMA bus request");
            accept=1;
            @(negedge clk);
            accept=0; response=1; error=fault; rdata=data;
            @(negedge clk);
            response=0; error=0;
        end
    endtask

    task automatic serial(input bit outwards, input [7:0] payload, input integer stall);
        begin
            while (!(outwards ? tx_valid : rx_ready)) @(negedge clk);
            repeat (stall) begin
                if (request || !(outwards ? tx_valid : rx_ready))
                    $fatal(1,"serial backpressure held a bus request or lost the handshake");
                if (outwards && tx_data !== payload) $fatal(1,"stalled TX data changed");
                @(negedge clk);
            end
            if (outwards && tx_data !== payload) $fatal(1,"wrong DMA TX payload");
            if (outwards) tx_ready=1;
            else begin rx_data=payload; rx_valid=1; end
            @(negedge clk);
            tx_ready=0; rx_valid=0;
        end
    endtask

    integer seed, mode, src_stall, dst_stall, fault, beat, step, src_wait, dst_wait;
    reg [31:0] rng, payload, source_address, dest_address;
    reg [7:0] byte_value;
    initial begin
        if (!$value$plusargs("seed=%d",seed) || seed < 1) $fatal(1,"use +seed=N with N >= 1");
        rng=seed;
        repeat (3) @(negedge clk);
        rst_n=1;
        for (mode=0; mode<3; mode=mode+1)
        for (src_stall=0; src_stall<2; src_stall=src_stall+1)
        for (dst_stall=0; dst_stall<2; dst_stall=dst_stall+1)
        for (fault=0; fault<2; fault=fault+1) begin
            step=mode==0 ? 4 : 1;
            src=mode==1 ? UART_RX : SRAM;
            dst=mode==2 ? UART_TX : SRAM+32'h80;
            len=step*2;
            case(mode)
                0: ctrl=8'h38;
                1: ctrl=8'h22;
                2: ctrl=8'h14;
            endcase
            start=1;
            @(negedge clk); start=0;
            for (beat=0;beat<2;beat=beat+1) begin
                rng=rng^(rng<<13); rng=rng^(rng>>17); rng=rng^(rng<<5);
                payload=rng;
                byte_value=(mode==2 && beat==1) ? payload[15:8] : payload[7:0];
                src_wait=src_stall ? 1+int'(rng[1:0]) : 0;
                dst_wait=dst_stall ? 1+int'(rng[3:2]) : 0;
                source_address=src+beat*step;
                dest_address=dst+beat*step;
                if (mode==1) serial(0,byte_value,src_wait);
                else bus(0,source_address,payload,mode==0 ? 3'd2 : 3'd0,src_wait,
                         mode==2 && beat==1 && fault!=0);
                if (mode==2) begin
                    if (beat==0 || fault==0) serial(1,byte_value,dst_wait);
                end else begin
                    bus(1,dest_address,mode==0 ? payload : {4{byte_value}},
                        mode==0 ? 3'd2 : 3'd0,dst_wait,beat==1 && fault!=0);
                end
                if (beat==0 && bytes_done !== step) $fatal(1,"first DMA prefix not committed");
            end
            if (bytes_done !== (fault!=0 ? step : len) ||
                finished !== (fault==0) || failed !== (fault!=0) ||
                (fault!=0 && (fault_code!==6 || fault_addr!==(mode==2 ? source_address : dest_address))))
                $fatal(1,"bad DMA completion, error or committed prefix");
            $display("COV dma %0d %0d %0d %0d",mode,src_stall,dst_stall,fault);
            @(negedge clk);
        end
        for (mode=0; mode<3; mode=mode+1) begin
            src=mode==1 ? UART_RX : SRAM;
            dst=mode==2 ? UART_TX : SRAM+32'h80;
            len=mode==0 ? 8 : 2;
            ctrl=mode==0 ? 8'h38 : mode==1 ? 8'h22 : 8'h14;
            start=1;
            @(negedge clk); start=0;
            while (!(request || rx_ready)) @(negedge clk);
            if (!busy) $fatal(1,"reset scenario did not enter a DMA transfer");
            rst_n=0;
            @(negedge clk);
            if (busy || request || rx_ready || tx_valid || bytes_done!=0)
                $fatal(1,"system reset left active DMA state");
            rst_n=1;
            @(negedge clk);
            $display("COV reset 0 %0d",mode);
        end
        $display("PASS DMA coverage seed=%0d",seed);
        $finish;
    end

    initial begin #100000; $fatal(1,"DMA coverage watchdog"); end
endmodule
