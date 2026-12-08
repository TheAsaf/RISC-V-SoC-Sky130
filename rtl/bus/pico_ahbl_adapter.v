module pico_ahbl_adapter (
    input wire clk, rst_n,
    input wire mem_valid,
    input wire [31:0] mem_addr, mem_wdata,
    input wire [3:0] mem_wstrb,
    output wire mem_ready,
    output wire [31:0] mem_rdata,
    output reg [31:0] haddr, hwdata,
    output reg [2:0] hsize,
    output wire [1:0] htrans,
    output reg hwrite,
    input wire hready, hresp,
    input wire [31:0] hrdata
);
    localparam IDLE = 2'd0, ADDRESS = 2'd1, DATA = 2'd2;
    reg [1:0] state;
    reg sticky_fault;
    reg [2:0] size;
    reg [1:0] offset;
    reg supported;
    wire local_status = mem_addr[31:2] == (32'h2000_0100 >> 2);
    wire local_completion = state == IDLE && (local_status || !supported);

    always @* begin
        supported = 1;
        size = 3'd2;
        offset = 0;
        case (mem_wstrb)
            4'b0000, 4'b1111: begin end
            4'b0011: size = 3'd1;
            4'b1100: begin size = 3'd1; offset = 2; end
            4'b0001: begin size = 3'd0; offset = 0; end
            4'b0010: begin size = 3'd0; offset = 1; end
            4'b0100: begin size = 3'd0; offset = 2; end
            4'b1000: begin size = 3'd0; offset = 3; end
            default: supported = 0;
        endcase
    end

    assign htrans = rst_n && state == ADDRESS ? 2'b10 : 2'b00;
    assign mem_ready = rst_n && mem_valid && (local_completion || (state == DATA && hready));
    assign mem_rdata = state == DATA && !hresp && !hwrite ? hrdata :
                       (state == IDLE && local_status && supported ? {31'b0, sticky_fault} : 32'b0);

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= IDLE;
            sticky_fault <= 0;
            haddr <= 0;
            hwdata <= 0;
            hsize <= 0;
            hwrite <= 0;
        end else begin
            case (state)
                IDLE: if (mem_valid) begin
                    if (!supported)
                        sticky_fault <= 1;
                    else if (local_status) begin
                        if (mem_wstrb[0] && mem_wdata[0])
                            sticky_fault <= 0;
                    end else begin
                        haddr <= {mem_addr[31:2], offset};
                        hwdata <= mem_wdata;
                        hsize <= size;
                        hwrite <= |mem_wstrb;
                        state <= ADDRESS;
                    end
                end
                ADDRESS: if (hready) state <= DATA;
                DATA: if (hready) begin
                    if (hresp) sticky_fault <= 1;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
