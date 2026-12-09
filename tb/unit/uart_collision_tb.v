`timescale 1ns/1ps
module uart_collision_tb;
    localparam BIT_CYCLES = 16;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n = 0, rx = 1, wen = 0, ren = 0;
    reg [2:0] addr = 0;
    reg [7:0] wdata = 0;
    wire [7:0] rdata;
    integer failures = 0;
    wire rx_arrival = dut.rx_valid_w;
    wire frame_event = dut.frame_err_w;

    initial if ($test$plusargs("collision-vcd")) begin
        $dumpfile("uart-collisions.vcd");
        $dumpvars(1, uart_collision_tb);
    end

    uart_top #(.CLKS_PER_BIT(BIT_CYCLES)) dut (
        .clk(clk), .rst_n(rst_n), .addr(addr), .wdata(wdata), .rdata(rdata),
        .wen(wen), .ren(ren), .uart_rx(rx), .uart_tx(), .irq()
    );

    task drive_bit(input value);
        begin
            @(negedge clk);
            rx = value;
            repeat (BIT_CYCLES - 1) @(negedge clk);
        end
    endtask

    task frame(input [7:0] value, input stop);
        integer i;
        begin
            drive_bit(0);
            for (i = 0; i < 8; i = i + 1) drive_bit(value[i]);
            drive_bit(stop);
            @(negedge clk);
            rx = 1;
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst_n = 1;
        frame(8'h34, 1);
        fork
            frame(8'h56, 1);
            begin
                @(posedge dut.rx_valid_w);
                @(negedge clk);
                addr = 1;
                ren = 1;
                #1;
                if (rdata !== 8'h34) $fatal(1, "old head not returned on simultaneous pop/push");
                @(negedge clk);
                ren = 0;
                addr = 2;
                #1;
                if (rdata[3] !== 1) begin
                    $display("FAIL RX collision: simultaneous read lost the arriving byte");
                    failures = failures + 1;
                end else begin
                    addr = 1;
                    #1;
                    if (rdata !== 8'h56) $fatal(1, "wrong RX replacement byte");
                    $display("PASS RX collision: read old head and retained arrival");
                end
            end
        join
        fork
            frame(8'h21, 0);
            begin
                @(posedge dut.frame_err_w);
                @(negedge clk);
                addr = 2;
                wdata = 8'h10;
                wen = 1;
                @(negedge clk);
                wen = 0;
                #1;
                if (rdata[4] !== 1) begin
                    $display("FAIL W1C collision: clearing STATUS lost the new framing error");
                    failures = failures + 1;
                end else $display("PASS W1C collision: new framing error survives clear");
            end
        join
        if (failures) $fatal(1, "%0d UART collision failures", failures);
        $finish;
    end
    initial begin #100000; $fatal(1, "UART collision watchdog"); end
endmodule
