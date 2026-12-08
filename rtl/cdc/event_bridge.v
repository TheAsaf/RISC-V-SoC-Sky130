// The mailbox holds the in-flight flags. Events observed while the mailbox
// is busy, including on the launch edge, remain pending for the next report.
module event_bridge #(parameter WIDTH=3) (
    input wire src_clk, src_reset_n, src_online,
    input wire [WIDTH-1:0] events,
    input wire dst_clk, dst_reset_n,
    output wire [WIDTH-1:0] delivered
);
    reg [WIDTH-1:0] pending;
    wire ready, update;
    wire [WIDTH-1:0] flags;
    wire send = src_online && ready && |pending;
    always @(posedge src_clk or negedge src_reset_n) begin
        if (!src_reset_n) pending <= 0;
        else pending <= (send ? {WIDTH{1'b0}} : pending) | events;
    end

    cfg_mailbox #(.WIDTH(WIDTH)) u_mailbox (
        .src_clk(src_clk), .src_reset_n(src_reset_n), .src_send(send), .src_data(pending),
        .src_ready(ready), .dst_clk(dst_clk), .dst_reset_n(dst_reset_n),
        .dst_data(flags), .dst_update(update)
    );
    assign delivered = update ? flags : {WIDTH{1'b0}};
endmodule
