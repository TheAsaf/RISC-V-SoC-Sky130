// Bundled data mailbox. Hold the payload from request until the returned
// acknowledgement. The request crosses two flops before the destination
// samples the payload, which has a separate physical max-delay constraint.
module cfg_mailbox #(parameter WIDTH=2) (
    input wire src_clk, src_reset_n, src_send,
    input wire [WIDTH-1:0] src_data,
    output wire src_ready,
    input wire dst_clk, dst_reset_n,
    output reg [WIDTH-1:0] dst_data,
    output reg dst_update
);
    (* keep = "true" *) reg req, ack;
    (* keep = "true" *) reg [WIDTH-1:0] payload;
    wire req_seen, ack_seen;
    cdc_sync u_req (.clk(dst_clk), .reset_n(dst_reset_n), .async_data(req), .data(req_seen));
    cdc_sync u_ack (.clk(src_clk), .reset_n(src_reset_n), .async_data(ack), .data(ack_seen));
    assign src_ready = req == ack_seen;

    always @(posedge src_clk or negedge src_reset_n) begin
        if (!src_reset_n) begin
            req <= 0;
            payload <= 0;
        end else if (src_send && src_ready) begin
            req <= !req;
            payload <= src_data;
        end
    end

    always @(posedge dst_clk or negedge dst_reset_n) begin
        if (!dst_reset_n) begin
            ack <= 0;
            dst_data <= 0;
            dst_update <= 0;
        end else begin
            dst_update <= req_seen != ack;
            if (req_seen != ack) begin
                dst_data <= payload;
                ack <= req_seen;
            end
        end
    end
endmodule
