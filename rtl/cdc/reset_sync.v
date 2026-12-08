// Assert asynchronously. Release only after two rising edges of this clock.
module reset_sync (
    input wire clk, arst_n,
    output wire reset_n
);
    (* async_reg = "true", keep = "true" *) reg reset_meta, reset_local;
    always @(posedge clk or negedge arst_n) begin
        if (!arst_n) begin
            reset_meta <= 0;
            reset_local <= 0;
        end else begin
            reset_meta <= 1;
            reset_local <= reset_meta;
        end
    end
    assign reset_n = reset_local;
endmodule
