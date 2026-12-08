// Little-endian byte strobes for this 32-bit AHB-Lite subset.
module ahbl_lanes (
    input wire [1:0] offset,
    input wire [2:0] size,
    output reg [3:0] lanes
);
    always @* begin
        case (size)
            3'd0: lanes = 4'b0001 << offset;
            3'd1: lanes = offset[0] ? 4'b0 : (offset[1] ? 4'b1100 : 4'b0011);
            3'd2: lanes = offset == 0 ? 4'b1111 : 4'b0;
            default: lanes = 4'b0;
        endcase
    end
endmodule
