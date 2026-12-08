`timescale 1ns/1ps
module uart_mmio_tb;
    localparam BIT_CYCLES = 16, BIT_NS = 160;
    localparam [31:0] TX = 32'h20000000, RX = TX + 4, STATUS = TX + 8, CTRL = TX + 12;
    reg clk = 0, rst_n = 0, serial_rx = 1, valid = 0;
    reg [31:0] addr = 0, wdata = 0;
    reg [3:0] strobe = 0;
    wire ready, uart_ready, wen, ren, serial_tx, irq;
    wire [2:0] uart_addr;
    wire [7:0] uart_wdata, uart_rdata;
    wire [31:0] rdata;
    always #5 clk = ~clk;

    soc_bus bus_dut (
        .rst_n(rst_n), .mem_valid(valid), .mem_ready(ready), .mem_addr(addr),
        .mem_wdata(wdata), .mem_wstrb(strobe), .mem_rdata(rdata),
        .rom_addr(), .rom_rdata(32'b0), .sram_cs(), .sram_we(), .sram_wstrb(),
        .sram_addr(), .sram_wdata(), .sram_rdata(32'b0), .uart_addr(uart_addr),
        .uart_wdata(uart_wdata), .uart_rdata(uart_rdata), .uart_wen(wen),
        .uart_ren(ren), .uart_ready(uart_ready)
    );
    uart_top #(.CLKS_PER_BIT(BIT_CYCLES)) uart (
        .clk(clk), .rst_n(rst_n), .addr(uart_addr), .wdata(uart_wdata),
        .rdata(uart_rdata), .wen(wen), .ren(ren), .ready(uart_ready),
        .uart_rx(serial_rx), .uart_tx(serial_tx), .irq(irq)
    );

    integer tx_count = 0, rx_count = 0, stalls = 0, i;
    always @(posedge clk) if (rst_n) begin
        if (valid && ready && addr == TX && strobe[0]) tx_count = tx_count + 1;
        if (valid && ready && addr == RX && strobe == 0 && !uart.rx_empty)
            rx_count = rx_count + 1;
        if (valid && !ready && addr == TX && strobe[0]) stalls = stalls + 1;
    end

    task request(input [31:0] a, input [31:0] d, input [3:0] lanes, output [31:0] data);
        begin
            @(negedge clk);
            addr = a; wdata = d; strobe = lanes; valid = 1;
            @(posedge clk);
            while (!ready) @(posedge clk);
            data = rdata;
            @(negedge clk);
            valid = 0;
        end
    endtask

    task write_reg(input [31:0] a, input [31:0] d, input [3:0] lanes);
        reg [31:0] unused;
        begin request(a, d, lanes, unused); end
    endtask

    task expect_read(input [31:0] a, input [7:0] value, input [7:0] mask);
        reg [31:0] data;
        begin
            request(a, 0, 0, data);
            if (data[31:8] !== 0 || (data[7:0] & mask) !== value)
                $fatal(1, "read %h expected %h mask %h got %h", a, value, mask, data);
        end
    endtask

    task incoming(input [7:0] data, input mode, input parity, input stop);
        integer bit_index;
        begin
            @(negedge clk);
            serial_rx = 0;
            #(BIT_NS);
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                serial_rx = data[bit_index];
                #(BIT_NS);
            end
            if (mode) begin serial_rx = parity; #(BIT_NS); end
            serial_rx = stop;
            #(BIT_NS);
            serial_rx = 1;
        end
    endtask

    task outgoing(input [7:0] value, input mode, input parity);
        integer bit_index;
        reg [7:0] data;
        begin
            @(negedge serial_tx);
            #(BIT_NS + BIT_NS/2);
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                data[bit_index] = serial_tx;
                #(BIT_NS);
            end
            if (mode) begin
                if (serial_tx !== parity) $fatal(1, "wrong TX parity for %h", value);
                #(BIT_NS);
            end
            if (serial_tx !== 1 || data !== value)
                $fatal(1, "TX expected %h got %h stop=%b", value, data, serial_tx);
        end
    endtask

    task wait_idle_line;
        begin repeat (BIT_CYCLES * 12) @(negedge clk); end
    endtask

    initial begin
        repeat (4) @(negedge clk);
        rst_n = 1;
        expect_read(RX, 0, 8'hff);
        expect_read(STATUS, 8'h80, 8'h88);
        write_reg(CTRL, 4, 4'b1111);
        write_reg(CTRL, 32'hffffffff, 4'b0010);
        write_reg(CTRL, 32'hffffffff, 4'b0100);
        write_reg(CTRL, 32'hffffffff, 4'b1000);
        write_reg(CTRL, 32'hffffffff, 4'b1100);
        expect_read(CTRL, 4, 8'hff);
        write_reg(TX, 32'hffffffff, 4'b0010);
        write_reg(TX, 32'hffffffff, 4'b0100);
        write_reg(TX, 32'hffffffff, 4'b1000);
        expect_read(STATUS, 8'h02, 8'h03);
        if (tx_count != 0 || serial_tx !== 1) $fatal(1, "upper lane wrote TX");

        fork
            begin
                for (i = 0; i < 11; i = i + 1)
                    write_reg(TX, 32'h40 + i, i == 1 ? 4'b0011 : 4'b0001);
            end
            begin : decode_burst
                integer j;
                for (j = 0; j < 11; j = j + 1) outgoing(8'h40 + j[7:0], 0, 0);
            end
        join
        if (stalls == 0 || tx_count != 11) $fatal(1, "TX stall or exactly-once invariant failed");
        $display("METRIC full_tx_stall_cycles=%0d tx_accepted=%0d", stalls, tx_count);

        // Eight queued frames, then a ninth arrives concurrently with a read.
        for (i = 0; i < 8; i = i + 1) incoming(i[7:0], 0, 0, 1);
        expect_read(STATUS, 8'h08, 8'hc8);
        if (!irq) $fatal(1, "RX FIFO did not assert its level IRQ");
        fork
            incoming(8'h88, 0, 0, 1);
            begin
                @(posedge uart.rx_valid_w);
                expect_read(RX, 0, 8'hff);
            end
        join
        incoming(8'h99, 0, 0, 1);
        expect_read(STATUS, 8'h48, 8'hc8);
        for (i = 1; i < 8; i = i + 1) expect_read(RX, i[7:0], 8'hff);
        expect_read(RX, 8'h88, 8'hff);
        expect_read(RX, 0, 8'hff);
        expect_read(STATUS, 8'hc0, 8'hc8);
        if (irq) $fatal(1, "empty RX FIFO kept IRQ asserted");
        write_reg(STATUS, 0, 4'b0001);
        write_reg(STATUS, 32'hffffffff, 4'b1110);
        expect_read(STATUS, 8'h40, 8'h40);
        write_reg(STATUS, 8'h40, 4'b0011);
        expect_read(STATUS, 0, 8'h40);
        $display("METRIC rx_fifo_capacity=8 first_overrun_on_unserviced_arrival=9 rx_accepted=%0d", rx_count);

        // Independent and simultaneous parity/framing faults.
        write_reg(CTRL, 5, 4'b0001);
        incoming(8'h00, 1, 1, 1);
        expect_read(STATUS, 8'h20, 8'h70);
        write_reg(STATUS, 8'h20, 4'b0001);
        incoming(8'h00, 1, 0, 0);
        expect_read(STATUS, 8'h10, 8'h70);
        write_reg(STATUS, 8'h10, 4'b0001);
        wait_idle_line;
        incoming(8'h00, 1, 1, 0);
        expect_read(STATUS, 8'h30, 8'h70);
        write_reg(STATUS, 8'h30, 4'b0001);
        wait_idle_line;
        expect_read(STATUS, 8'h80, 8'hf0);

        // Write CTRL on the exact candidate-start edge, after RX synchronizes.
        fork
            incoming(8'h03, 1, 0, 1);
            begin
                wait (uart.u_rx.rx_sync == 0);
                @(negedge clk);
                if (uart.u_rx.state !== 0 || uart.u_rx.rx_sync !== 0)
                    $fatal(1, "CTRL write did not line up with RX candidate start");
                addr = CTRL; wdata = 4; strobe = 4'b0001; valid = 1;
                @(negedge clk);
                valid = 0;
            end
        join
        expect_read(RX, 3, 8'hff);
        incoming(8'h00, 0, 0, 1);
        expect_read(STATUS, 8'h08, 8'hb8);
        expect_read(RX, 0, 8'hff);

        // Change enable on the serializer acceptance boundary, then change
        // odd/even while the second frame is active. Each keeps its own format.
        write_reg(CTRL, 5, 4'b0001);
        fork
            begin
                write_reg(TX, 0, 4'b0001);
                // write_reg returns at the first falling edge after enqueue.
                if (!uart.tx_take) $fatal(1, "CTRL write missed TX serializer acceptance");
                addr = CTRL; wdata = 7; strobe = 4'b0001; valid = 1;
                @(negedge clk);
                valid = 0;
                write_reg(TX, 0, 4'b0001);
                @(posedge serial_tx);
                @(negedge serial_tx);
                write_reg(CTRL, 4, 4'b0001);
                write_reg(TX, 0, 4'b0001);
            end
            begin outgoing(0, 1, 0); outgoing(0, 1, 1); outgoing(0, 0, 0); end
        join
        $display("PASS: lanes, TX stalls, RX full replacement, overrun, W1C and parity boundaries");
        $finish;
    end
    initial begin #150000; $fatal(1, "UART MMIO watchdog"); end
endmodule
