// The system regression uses the same pin-driven cold-boot checker as E2E.
`timescale 1ns/1ps
module soc_top_tb;
    cold_boot_tb test();
    initial begin
        $dumpfile("soc_top_tb.vcd");
        $dumpvars(0, soc_top_tb);
    end
endmodule
