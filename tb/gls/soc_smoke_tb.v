`timescale 1ns/1ps
module soc_smoke_tb #(
    parameter integer SYSTEM_PERIOD_NS = 20,
    parameter integer UART_PERIOD_NS = 22
);
    localparam integer BIT_NS = UART_PERIOD_NS * 434;
    reg clk = 0, uart_clk = 0, rst_n = 1, uart_rst_n = 1, uart_rx = 1;
    wire uart_tx, irq_out;
    integer irq_edges = 0;
    always #(SYSTEM_PERIOD_NS / 2.0) clk = ~clk;
    always #(UART_PERIOD_NS / 2.0) uart_clk = ~uart_clk;
    always @(posedge irq_out) if (rst_n) irq_edges = irq_edges + 1;

`ifdef GLS_RTL
    soc_top #(.MEM_IMPL(2)) dut (
`else
    soc_top dut (
`endif
        .clk(clk), .uart_clk(uart_clk), .rst_n(rst_n), .uart_rst_n(uart_rst_n),
        .uart_rx(uart_rx), .uart_tx(uart_tx), .irq_out(irq_out)
    );

    task send_byte(input [7:0] value);
        integer i;
        begin
            @(negedge uart_clk);
            uart_rx = 0;
            #(BIT_NS);
            for (i = 0; i < 8; i = i + 1) begin
                uart_rx = value[i];
                #(BIT_NS);
            end
            uart_rx = 1;
            #(BIT_NS);
        end
    endtask

    task receive_byte(input [7:0] expected);
        reg [7:0] value;
        integer i;
        begin
            @(negedge uart_tx);
            #(BIT_NS/2);
            if (uart_tx !== 1'b0) $fatal(1, "bad UART start bit");
            for (i = 0; i < 8; i = i + 1) begin
                #(BIT_NS);
                value[i] = uart_tx;
            end
            #(BIT_NS);
            if (uart_tx !== 1'b1 || value !== expected)
                $fatal(1, "UART expected %02x saw %02x stop=%b irq_edges=%0d",
                       expected, value, uart_tx, irq_edges);
        end
    endtask

    function [7:0] dma_payload(input integer i);
        reg [63:0] payload;
        begin
            payload = 64'h42ff137e81a500de;
            dma_payload = payload[8*i +: 8];
        end
    endfunction

    initial begin
        $dumpfile("soc-smoke.vcd");
        $dumpvars(1, soc_smoke_tb);
        #1;
        rst_n = 0;
        uart_rst_n = 0;
        repeat (20) @(negedge clk);
        rst_n = 1;
        repeat (4) @(negedge uart_clk);
        uart_rst_n = 1;
        receive_byte("U");
        receive_byte("V");
        // RX arming requires eleven UART bit times after reset.
        #(2*BIT_NS);
        fork
            send_byte(8'ha5);
            receive_byte("P");
        join
        receive_byte("C");
        receive_byte("R");
        fork
            begin
                #(BIT_NS);
                for (integer tx_i = 0; tx_i < 8; tx_i = tx_i + 1)
                    send_byte(dma_payload(tx_i));
            end
            begin
                for (integer rx_i = 0; rx_i < 8; rx_i = rx_i + 1)
                    receive_byte(dma_payload(rx_i));
                receive_byte("D");
                receive_byte("O");
                receive_byte("N");
                receive_byte("E");
            end
        join
        if (irq_out !== 1'b0 || irq_edges != 4)
            $fatal(1, "expected one UART IRQ and three DMA IRQs, saw %0d, level %b", irq_edges, irq_out);
        $display("PASS signature UVPCR, byte-exact DMA loopback, DONE, four acknowledged IRQs");
        $finish;
    end

    initial begin
        #(320*BIT_NS);
        $fatal(1, "GLS watchdog expired, IRQ edges %0d", irq_edges);
    end
endmodule
