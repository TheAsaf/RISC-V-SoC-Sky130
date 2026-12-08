// Convert a fabric-owned AHB data phase to one APB SETUP/ACCESS transaction.
module ahbl_to_apb (
    input wire clk, rst_n, valid, write_access,
    input wire [31:0] addr, wdata,
    input wire [2:0] size,
    output wire ready, error,
    output wire [31:0] rdata,
    output reg [31:0] paddr, pwdata,
    output reg pwrite,
    output wire psel, penable,
    output reg [3:0] pstrb,
    input wire pready, pslverr,
    input wire [31:0] prdata
);
    localparam IDLE = 2'd0, SETUP = 2'd1, ACCESS = 2'd2;
    reg [1:0] state;
    wire [3:0] lanes;
    ahbl_lanes u_lanes (.offset(addr[1:0]), .size(size), .lanes(lanes));

    assign psel = rst_n && state != IDLE;
    assign penable = psel && state == ACCESS;
    assign ready = penable && pready;
    assign error = ready && pslverr;
    assign rdata = prdata;

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= IDLE;
            paddr <= 0;
            pwdata <= 0;
            pwrite <= 0;
            pstrb <= 0;
        end else begin
            case (state)
                IDLE: if (valid) begin
                    paddr <= addr;
                    pwdata <= wdata;
                    pwrite <= write_access;
                    pstrb <= write_access ? lanes : 4'b0;
                    state <= SETUP;
                end
                SETUP: state <= ACCESS;
                ACCESS: if (pready) state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end
endmodule
