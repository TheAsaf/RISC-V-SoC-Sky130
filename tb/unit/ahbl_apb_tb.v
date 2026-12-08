`timescale 1ns/1ps
module ahbl_apb_tb;
    localparam [31:0] SRAM = 32'h0001_0000, UART = 32'h2000_0000;
    reg clk=0, rst_n=0, native_mode=0, apb_hold=0;
    always #5 clk=~clk;

    reg [31:0] m_addr [0:1], m_data [0:1];
    reg [2:0] m_size [0:1], m_burst [0:1];
    reg [1:0] m_trans [0:1];
    reg [1:0] m_write=0;
    reg mem_valid=0;
    reg [31:0] mem_addr=0, mem_wdata=0;
    reg [3:0] mem_wstrb=0;
    wire mem_ready, p_hwrite;
    wire [31:0] mem_rdata, p_haddr, p_hwdata;
    wire [2:0] p_hsize;
    wire [1:0] p_htrans, hready, hresp;
    wire [63:0] hrdata;
    wire [3:0] t_valid, t_write, t_ready, t_error;
    wire [127:0] t_addr, t_wdata, t_rdata;
    wire [11:0] t_size;
    wire [31:0] paddr, pwdata;
    wire psel, penable, pwrite;
    wire [3:0] pstrb;
    wire pready = psel && penable && !apb_hold;
    wire pslverr = pready && paddr[3:2] == 3;
    wire [31:0] prdata = 32'h55000000 | {28'b0,paddr[3:0]};

    pico_ahbl_adapter u_pico (
        .clk(clk), .rst_n(rst_n), .mem_valid(mem_valid), .mem_addr(mem_addr),
        .mem_wdata(mem_wdata), .mem_wstrb(mem_wstrb), .mem_ready(mem_ready), .mem_rdata(mem_rdata),
        .haddr(p_haddr), .hwdata(p_hwdata), .hsize(p_hsize), .htrans(p_htrans),
        .hwrite(p_hwrite), .hready(hready[0]), .hresp(hresp[0]), .hrdata(hrdata[31:0])
    );

    ahbl_fabric fabric (
        .clk(clk), .rst_n(rst_n),
        .haddr({m_addr[1],native_mode ? p_haddr : m_addr[0]}),
        .hwdata({m_data[1],native_mode ? p_hwdata : m_data[0]}),
        .hsize({m_size[1],native_mode ? p_hsize : m_size[0]}),
        .hburst({m_burst[1],native_mode ? 3'b0 : m_burst[0]}),
        .htrans({m_trans[1],native_mode ? p_htrans : m_trans[0]}),
        .hwrite({m_write[1],native_mode ? p_hwrite : m_write[0]}),
        .hrdata(hrdata), .hready(hready), .hresp(hresp),
        .t_valid(t_valid), .t_write(t_write), .t_addr(t_addr), .t_wdata(t_wdata), .t_size(t_size),
        .t_rdata(t_rdata), .t_ready(t_ready), .t_error(t_error)
    );
    assign t_ready[0]=t_valid[0];
    assign t_rdata[31:0]=32'hfade0000 ^ t_addr[31:0];
    assign t_error[1:0]=0;
    sram_ahbl #(.MEM_IMPL(1)) ram (
        .clk(clk), .rst_n(rst_n), .valid(t_valid[1]), .write_access(t_write[1]),
        .addr(t_addr[63:32]), .wdata(t_wdata[63:32]), .size(t_size[5:3]),
        .ready(t_ready[1]), .rdata(t_rdata[63:32])
    );
    ahbl_to_apb bridge (
        .clk(clk), .rst_n(rst_n), .valid(t_valid[2]), .write_access(t_write[2]),
        .addr(t_addr[95:64]), .wdata(t_wdata[95:64]), .size(t_size[8:6]),
        .ready(t_ready[2]), .error(t_error[2]), .rdata(t_rdata[95:64]),
        .paddr(paddr), .pwdata(pwdata), .pwrite(pwrite), .psel(psel), .penable(penable),
        .pstrb(pstrb), .pready(pready), .pslverr(pslverr), .prdata(prdata)
    );
    ahbl_default_slave bad (.valid(t_valid[3]), .ready(t_ready[3]), .error(t_error[3]));
    assign t_rdata[127:96]=0;

    integer apb_writes=0, setups=0, wait_cycles=0, sram_writes=0, order_count=0;
    reg [31:0] owner_addr [0:15];
    reg [31:0] saved_addr, saved_wdata;
    reg saved_write, has_setup=0, rom_sram_overlap=0;
    reg [3:0] saved_strb, last_strobe;
    always @(posedge clk) if (rst_n) begin
        if (&t_valid[1:0]) rom_sram_overlap=1;
        if (t_valid[1] && t_ready[1] && t_write[1]) begin
            owner_addr[order_count]=t_addr[63:32];
            order_count=order_count+1;
            sram_writes=sram_writes+1;
        end
        if (psel && !penable) begin
            {saved_addr,saved_wdata,saved_write,saved_strb}={paddr,pwdata,pwrite,pstrb};
            has_setup=1;
            setups=setups+1;
        end
        if (psel && penable) begin
            if (!has_setup || {paddr,pwdata,pwrite,pstrb} !== {saved_addr,saved_wdata,saved_write,saved_strb})
                $fatal(1, "APB controls changed in ACCESS");
            if (!pready) wait_cycles=wait_cycles+1;
            else begin
                last_strobe=pstrb;
                has_setup=0;
                if (pwrite && !pslverr) apb_writes=apb_writes+1;
            end
        end
    end

    task automatic ahb(input integer port_id, input [31:0] a, input wr, input [2:0] size,
                       input [2:0] burst, input [31:0] d, input err, input [31:0] expect_data);
        integer error_cycles;
        begin
            @(negedge clk); #1;
            m_addr[port_id]=a; m_size[port_id]=size; m_burst[port_id]=burst;
            m_trans[port_id]=2; m_write[port_id]=wr;
            m_data[port_id]=32'hdeadbeef;
            @(posedge clk);
            while (!hready[port_id]) @(posedge clk);
            if (hresp[port_id]) $fatal(1, "error in address phase");
            @(negedge clk); #1;
            m_trans[port_id]=0; m_data[port_id]=d;
            m_addr[port_id]=32'hffff0000; m_write[port_id]=!wr;
            error_cycles=0;
            @(posedge clk);
            while (!hready[port_id]) begin
                if (hresp[port_id]) error_cycles=error_cycles+1;
                @(posedge clk);
            end
            if (hresp[port_id] !== err || error_cycles != (err ? 1 : 0))
                $fatal(1, "bad AHB ERROR sequencing on port %0d address %h", port_id, a);
            if (!wr && hrdata[port_id*32 +: 32] !== expect_data)
                $fatal(1, "bad read routing for port %0d address %h", port_id, a);
        end
    endtask

    task automatic native(input [31:0] a, input [3:0] lanes, input [31:0] d, input [31:0] expected);
        begin
            @(negedge clk); #1;
            mem_addr=a; mem_wstrb=lanes; mem_wdata=d; mem_valid=1;
            @(posedge clk);
            while (!mem_ready) @(posedge clk);
            if (mem_rdata !== expected) $fatal(1, "native response for %h got %h wanted %h", a, mem_rdata, expected);
            @(negedge clk); #1; mem_valid=0;
        end
    endtask

    integer i, before_count;
    initial begin
        for (i=0;i<2;i=i+1) begin
            m_addr[i]=0; m_data[i]=0; m_size[i]=0; m_burst[i]=0; m_trans[i]=0;
        end
        repeat (3) @(negedge clk);
        #1; rst_n=1;
        // Distinct destinations can complete while the APB port is stalled.
        apb_hold=1;
        fork
            ahb(0,UART,1,2,0,32'h10203040,0,0);
            begin
                ahb(1,32'h1ffc,0,2,0,0,0,32'hfade1ffc);
                ahb(1,SRAM,1,2,0,32'haabbccdd,0,0);
                if (apb_writes != 0) $fatal(1, "APB write completed while stalled");
                repeat (3) @(negedge clk);
                #1; apb_hold=0;
            end
        join
        if (apb_writes != 1 || wait_cycles < 3) $fatal(1, "APB write count or wait coverage wrong");

        // The previous SRAM winner was port 1. On dual requests port 0
        // wins first, then port 1, with data in the phase after the address.
        fork
            ahb(0,SRAM+4,1,2,0,32'h11223344,0,0);
            ahb(1,SRAM+8,1,2,0,32'h56789abc,0,0);
        join
        if (owner_addr[1] !== SRAM+4 || owner_addr[2] !== SRAM+8 || sram_writes != 3)
            $fatal(1, "round robin did not follow the previous owner");
        ahb(0,SRAM+12,1,2,0,32'h98765432,0,0);
        fork
            ahb(0,SRAM+16,1,2,0,1,0,0);
            ahb(1,SRAM+20,1,2,0,2,0,0);
        join
        if (owner_addr[4] !== SRAM+20 || owner_addr[5] !== SRAM+16)
            $fatal(1, "round robin did not reverse order");
        fork
            ahb(0,SRAM+8,0,2,0,0,0,32'h56789abc);
            ahb(1,SRAM+4,0,2,0,0,0,32'h11223344);
        join

        fork
            ahb(0,32'h1ff8,0,2,0,0,0,32'hfade1ff8);
            ahb(1,SRAM,0,2,0,0,0,32'haabbccdd);
        join
        if (!rom_sram_overlap) $fatal(1, "ROM fetch and DMA SRAM access did not overlap");

        // Exercise APB peripheral errors and unmapped/alignment errors on
        // both initiators while the other port receives its own response.
        fork
            ahb(0,UART+12,1,2,0,32'h99,1,0);
            ahb(1,SRAM,0,2,0,0,0,32'haabbccdd);
        join
        fork
            ahb(0,32'h20001000,0,2,0,0,1,0);
            ahb(1,UART+12,0,2,0,0,1,0);
        join
        ahb(1,SRAM+1,1,1,0,0,1,0);
        ahb(0,SRAM,0,2,1,0,1,0);
        if (apb_writes != 1 || sram_writes != 6) $fatal(1, "an erroneous write had a side effect");

        @(negedge clk); #1; native_mode=1;
        before_count=setups;
        native(UART,4'b0101,0,0);
        if (setups != before_count) $fatal(1, "illegal Pico strobe reached APB");
        native(32'h20000100,0,0,1);
        native(32'h20000100,2,32'hffffffff,1);
        native(32'h20000100,0,0,1);
        native(32'h20000100,1,1,1);
        native(32'h20000100,0,0,0);
        for (i=0;i<4;i=i+1) begin
            native(UART,4'b0001 << i,32'h11223344,0);
            if (last_strobe != (4'b0001 << i) || paddr !== UART+i || pwdata !== 32'h11223344)
                $fatal(1, "incorrect native byte-to-APB mapping");
        end
        native(UART,4'b0011,32'h11,0);
        if (last_strobe !== 4'b0011 || paddr !== UART) $fatal(1, "lower halfword mapping");
        native(UART,4'b1100,32'h22,0);
        if (last_strobe !== 4'b1100 || paddr !== UART+2) $fatal(1, "upper halfword mapping");
        native(UART,4'b1111,32'h33,0);
        if (last_strobe !== 4'b1111 || paddr !== UART) $fatal(1, "word mapping");
        native(UART,0,0,32'h55000000);
        if (last_strobe != 0 || paddr !== UART) $fatal(1, "read must use full word with zero PSTRB");
        native(UART+12,0,0,0);
        native(32'h20000100,0,0,1);
        if (apb_writes != 8) $fatal(1, "accepted APB writes did not commit exactly once");
        $display("METRIC apb_wait_cycles=%0d committed_apb_writes=%0d committed_sram_writes=%0d",
                 wait_cycles,apb_writes,sram_writes);
        $display("PASS: dual AHB ownership, per-target round robin, two-cycle errors, APB waits and lane mapping");
        $finish;
    end
    initial begin #100000; $fatal(1, "AHB/APB watchdog"); end
endmodule
