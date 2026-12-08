`timescale 1ns/1ps

module sram_model_tb;
    reg clk0 = 0;
    reg clk1 = 0;
    reg csb0 = 1;
    reg csb1 = 1;
    reg web0 = 1;
    reg [7:0] addr0 = 8'h13;
    reg [7:0] addr1 = 8'h13;
    reg [3:0] wmask0 = 0;
    reg [31:0] din0 = 0;
    wire [31:0] dout0, dout1;
    reg [31:0] before0, before1;
    localparam [31:0] EXPECTED = 32'h12ad56ef;
    supply1 vccd1;
    supply0 vssd1;

    sky130_sram_1kbyte_1rw1r_32x256_8 #(.VERBOSE(0)) dut (
        .vccd1(vccd1), .vssd1(vssd1), .clk0(clk0), .clk1(clk1),
        .csb0(csb0), .csb1(csb1), .web0(web0), .addr0(addr0), .addr1(addr1),
        .wmask0(wmask0), .din0(din0), .dout0(dout0), .dout1(dout1)
    );

    task issue_write;
        input [31:0] data;
        input [3:0] mask;
        begin
            din0 = data;
            wmask0 = mask;
            csb0 = 0;
            web0 = 0;
            #5 clk0 = 1;
            // Change inputs after sampling to check that the write uses latched values.
            #2 din0 = ~data;
            wmask0 = 0;
            csb0 = 1;
            #3 clk0 = 0;
            #5;
        end
    endtask

    initial begin
        issue_write(32'h12345678, 4'b1111);
        issue_write(32'hdeadbeef, 4'b0101);

        csb0 = 0;
        csb1 = 0;
        web0 = 1;
        #5;
        clk0 = 1;
        clk1 = 1;
        #2 addr0 = 8'h2a;
        addr1 = 8'h2a;
        before0 = dout0;
        before1 = dout1;
        if (before0 === EXPECTED || before1 === EXPECTED)
            $fatal(1, "new read data appeared before the falling edge");
        #3;
        clk0 = 0;
        clk1 = 0;
        #2;
        if (dout0 !== before0 || dout1 !== before1)
            $fatal(1, "read outputs changed before the model delay elapsed");
        #2;
        if (dout0 !== EXPECTED || dout1 !== EXPECTED)
            $fatal(1, "masked readback differs: dout0=%h dout1=%h", dout0, dout1);
        $display("PASS: SRAM samples on rising edge, updates on falling edge, and preserves masked bytes");
        $finish;
    end

    initial begin
        #1000;
        $fatal(1, "SRAM model watchdog");
    end
endmodule
