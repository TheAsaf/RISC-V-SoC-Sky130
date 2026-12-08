// Isolated AHB-Lite ports. Each port captures one address; each target
// independently arbitrates the queued addresses and owns a data phase.
module ahbl_fabric #(parameter ENABLE_DMA = 0) (
    input wire clk, rst_n,
    input wire [63:0] haddr, hwdata,
    input wire [5:0] hsize, hburst,
    input wire [3:0] htrans,
    input wire [1:0] hwrite,
    output wire [63:0] hrdata,
    output wire [1:0] hready, hresp,

    output wire [3:0] t_valid, t_write,
    output wire [127:0] t_addr, t_wdata,
    output wire [11:0] t_size,
    input wire [127:0] t_rdata,
    input wire [3:0] t_ready, t_error
);
    localparam [1:0] ROM = 0, SRAM = 1, APB = 2, DEFAULT = 3;
    reg [1:0] pending, granted, error_final;
    reg [31:0] address [0:1];
    reg [2:0] size [0:1];
    reg [1:0] write_access;
    reg [1:0] target [0:1];
    wire [3:0] complete;
    wire [3:0] owner, grant0, grant1;

    function [1:0] decode;
        input [31:0] addr;
        input wr;
        begin
            if (!wr && addr[31:13] == 0)
                decode = ROM;
            else if (addr[31:10] == 22'h40)
                decode = SRAM;
            else if (addr[31:4] == 28'h2000000 ||
                     (ENABLE_DMA != 0 && addr[31:12] == 20'h20001))
                decode = APB;
            else
                decode = DEFAULT;
        end
    endfunction

    genvar n;
    generate for (n=0; n<4; n=n+1) begin : g_target
        localparam [1:0] INDEX = n;
        reg busy, data_owner, prefer_port1;
        wire want0 = pending[0] && !granted[0] && target[0] == INDEX;
        wire want1 = pending[1] && !granted[1] && target[1] == INDEX;
        assign grant0[n] = !busy && want0 && (!want1 || !prefer_port1);
        assign grant1[n] = !busy && want1 && (!want0 || prefer_port1);
        assign owner[n] = data_owner;
        assign complete[n] = t_valid[n] && t_ready[n];

        assign t_valid[n] = rst_n && busy;
        assign t_addr[n*32 +: 32] = address[data_owner];
        assign t_wdata[n*32 +: 32] = data_owner ? hwdata[63:32] : hwdata[31:0];
        assign t_size[n*3 +: 3] = size[data_owner];
        assign t_write[n] = write_access[data_owner];

        always @(posedge clk) begin
            if (!rst_n) begin
                busy <= 0;
                data_owner <= 0;
                prefer_port1 <= 0;
            end else if (complete[n]) begin
                busy <= 0;
                prefer_port1 <= !data_owner;
            end else if (grant0[n] || grant1[n]) begin
                busy <= 1;
                data_owner <= grant1[n];
            end
        end
    end endgenerate

    genvar p;
    generate for (p=0; p<2; p=p+1) begin : g_port
        wire [31:0] in_addr = haddr[p*32 +: 32];
        wire [2:0] in_size = hsize[p*3 +: 3];
        wire [1:0] in_trans = htrans[p*2 +: 2];
        wire [3:0] legal_lanes;
        ahbl_lanes u_alignment (.offset(in_addr[1:0]), .size(in_size), .lanes(legal_lanes));
        wire valid_single = in_trans == 2'b10 && hburst[p*3 +: 3] == 0 && legal_lanes != 0;
        wire own_completion = granted[p] && complete[target[p]] && owner[target[p]] == (p != 0);
        wire first_error = own_completion && t_error[target[p]];
        wire success = own_completion && !t_error[target[p]];
        wire won = p == 0 ? |grant0 : |grant1;
        assign hready[p] = rst_n && (!pending[p] || success || error_final[p]);
        assign hresp[p] = rst_n && (first_error || error_final[p]);
        assign hrdata[p*32 +: 32] = success ? t_rdata[target[p]*32 +: 32] : 32'b0;

        always @(posedge clk) begin
            if (!rst_n) begin
                pending[p] <= 0;
                granted[p] <= 0;
                error_final[p] <= 0;
                address[p] <= 0;
                size[p] <= 0;
                write_access[p] <= 0;
                target[p] <= DEFAULT;
            end else begin
                if (won) granted[p] <= 1;
                if (first_error) error_final[p] <= 1;
                if (hready[p]) begin
                    pending[p] <= in_trans[1];
                    granted[p] <= 0;
                    error_final[p] <= 0;
                    if (in_trans[1]) begin
                        address[p] <= in_addr;
                        size[p] <= in_size;
                        write_access[p] <= hwrite[p];
                        target[p] <= valid_single ? decode(in_addr, hwrite[p]) : DEFAULT;
                    end
                end
            end
        end
    end endgenerate
endmodule
