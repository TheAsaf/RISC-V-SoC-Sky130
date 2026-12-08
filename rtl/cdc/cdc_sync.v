// WIDTH > 1 is used for registered Gray pointers only.
module cdc_sync #(parameter WIDTH=1) (
    input wire clk, reset_n,
    input wire [WIDTH-1:0] async_data,
    output wire [WIDTH-1:0] data
);
    (* async_reg = "true", keep = "true" *) reg [WIDTH-1:0] sync_meta, sync_local;
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            sync_meta <= 0;
            sync_local <= 0;
        end else begin
            sync_meta <= async_data;
            sync_local <= sync_meta;
        end
    end
    assign data = sync_local;
endmodule
