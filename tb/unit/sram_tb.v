`timescale 1ns/1ps
module sram_tb;
`ifndef TEST_MEM_IMPL
`define TEST_MEM_IMPL 0
`endif
    localparam IMPL = `TEST_MEM_IMPL;
    localparam [31:0] BASE = 32'h00010000;
    reg clk = 0, rst_n = 0, valid = 0, wr = 0;
    reg [31:0] addr = 0, data = 0;
    reg [2:0] size = 0;
    wire ready;
    wire [31:0] rdata;
    reg [31:0] expected [0:255];
    integer i, lane, reads = 0, writes = 0, read_cycles, write_cycles;
    always #10 clk = ~clk;
    sram_ahbl #(.MEM_IMPL(IMPL)) dut (
        .clk(clk), .rst_n(rst_n), .valid(valid), .write_access(wr),
        .addr(addr), .wdata(data), .size(size), .ready(ready), .rdata(rdata)
    );

    // Called at a falling edge. Completion returns on the next falling edge
    // so callers can issue another data phase without an extra idle bubble.
    task access(input write_it, input [31:0] a, input [2:0] bytes_code,
                input [31:0] d, input [3:0] mask);
        integer b, cycles, index;
        begin
            index = (a - BASE) >> 2;
            addr = a; size = bytes_code; data = d; wr = write_it; valid = 1;
            cycles = 1;
            @(posedge clk);
            while (!ready) begin
                cycles = cycles + 1;
                @(posedge clk);
            end
            if (cycles != (IMPL == 0 ? 1 : 2))
                $fatal(1, "unexpected memory completion latency %0d", cycles);
            if (write_it) begin
                write_cycles = cycles;
                for (b=0; b<4; b=b+1)
                    if (mask[b]) expected[index][b*8 +: 8] = d[b*8 +: 8];
                writes = writes + 1;
            end else begin
                read_cycles = cycles;
                if (rdata !== expected[index])
                    $fatal(1, "SRAM[%0d] got %h expected %h", index, rdata, expected[index]);
                reads = reads + 1;
            end
            $display("COV memory %0d %0d %0d %0d",IMPL,bytes_code,cycles,write_it);
            @(negedge clk); #1;
            valid = 0;
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        #1; rst_n = 1;
        for (i=0; i<256; i=i+1) access(1, BASE+4*i, 2, 32'hc0ffee00 ^ (i*257), 15);
        for (i=255; i>=0; i=i-1) access(0, BASE+4*i, 2, 0, 0);
        for (lane=0; lane<4; lane=lane+1) begin
            access(1, BASE+4+lane, 0, 32'hd359a621, 4'b0001 << lane);
            access(0, BASE+4, 2, 0, 0);
        end
        access(1, BASE+4, 1, 32'h11223344, 4'b0011);
        access(1, BASE+6, 1, 32'hba5678fd, 4'b1100);
        access(0, BASE+4, 2, 0, 0);
        for (lane=0; lane<4; lane=lane+1) access(0, BASE+4+lane, 0, 0, 0);
        access(0, BASE+4, 1, 0, 0);
        access(0, BASE+6, 1, 0, 0);

        // Reset before a launch must suppress an unaccepted write.
        addr = BASE+4; data = 32'hdecafbad; size = 2; valid = 1; wr = 1;
        #2 rst_n = 0;
        repeat (2) @(negedge clk);
        #1;
        if (ready) $fatal(1, "ready asserted in reset");
        valid = 0; rst_n = 1;
        access(0, BASE+4, 2, 0, 0);

        if (IMPL != 0) begin
            // Abort a read in the registered wait window.
            addr = BASE+8; valid = 1; wr = 0; size = 2;
            @(posedge clk);
            if (ready) $fatal(1, "pending read completed too early");
            #1 rst_n = 0; valid = 0;
            @(negedge clk); #1;
            if (ready) $fatal(1, "stale response during reset");
            repeat (2) @(negedge clk);
            #1; rst_n = 1;
            access(0, BASE+4, 2, 0, 0);
            // Once launched, a physical macro write cannot be undone.
            addr = BASE+4; valid = 1; wr = 1; data = 32'h1234abcd;
            @(posedge clk); #1;
            rst_n = 0; valid = 0;
            repeat (2) @(negedge clk);
            expected[1] = 32'h1234abcd;
            #1; rst_n = 1;
            access(0, BASE+4, 2, 0, 0);
        end
        $display("METRIC mem_impl=%0d read_cycles=%0d write_cycles=%0d reads=%0d writes=%0d",
                 IMPL, read_cycles, write_cycles, reads, writes);
        $display("PASS: SRAM address/data scoreboard, all byte masks, back-to-back accesses and reset");
        $finish;
    end
    initial begin #100000; $fatal(1, "SRAM watchdog"); end
endmodule
