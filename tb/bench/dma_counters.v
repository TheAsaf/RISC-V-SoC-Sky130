// Count on the fabric's fabric-local address grant and data completion edges.
module dma_counters (
    input wire clk, init_counts, observe,
    input integer case_id,
    input wire [3:0] active, complete, owner, grant0, grant1,
    input wire [1:0] pending, granted,
    input wire [3:0] selected_target,
    input wire [1:0] hready
);
    integer cycles, busy_cycles [0:3], completions [0:1], stalls [0:1];
    integer age [0:1], losses [0:1], worst_losses, contended_requests;
    reg [1:0] was_eligible, existing_transfer;
    wire [1:0] eligible = pending & ~granted;
    integer i, p, t, stream;
    initial begin
        stream = $fopen("dma-arbitration.csv", "w");
        if (!stream) $fatal(1, "cannot create DMA arbitration data");
        $fdisplay(stream, "case,port,target,cycles");
    end

    always @(posedge clk) begin
        if (init_counts) begin
            cycles = 0;
            worst_losses = 0;
            contended_requests = 0;
            was_eligible = 0;
            existing_transfer = 0;
            for (i=0; i<4; i=i+1) busy_cycles[i] = 0;
            for (p=0; p<2; p=p+1) begin
                age[p] = 0;
                losses[p] = 0;
                completions[p] = 0;
                stalls[p] = 0;
            end
        end else if (observe) begin
            cycles = cycles + 1;
            for (i=0; i<4; i=i+1) begin
                if (active[i]) busy_cycles[i] = busy_cycles[i] + 1;
                if (complete[i]) completions[owner[i]] = completions[owner[i]] + 1;
            end
            for (p=0; p<2; p=p+1) begin
                if (pending[p] && !hready[p]) stalls[p] = stalls[p] + 1;
                if (eligible[p]) begin
                    t = {30'b0, selected_target[p*2+:2]};
                    if (!was_eligible[p]) begin
                        losses[p] = 0;
                        existing_transfer[p] = active[t];
                        if ((active[t] && owner[t] != (p != 0)) ||
                            (eligible[1-p] && t == {30'b0, selected_target[(1-p)*2+:2]}))
                            contended_requests = contended_requests + 1;
                    end
                    age[p] = age[p] + 1;
                    if (complete[t]) begin
                        if (!existing_transfer[p] && owner[t] != (p != 0)) losses[p] = losses[p] + 1;
                        existing_transfer[p] = 0;
                        if (losses[p] > worst_losses) worst_losses = losses[p];
                        if (losses[p] > 1) $fatal(1,"round robin fairness lost on %0d port %0d",t,p);
                    end
                    if (p == 0 ? grant0[t] : grant1[t]) begin
                        $fdisplay(stream, "%0d,%0d,%0d,%0d",case_id,p,t,age[p]);
                        age[p] = 0;
                    end
                end else age[p] = 0;
            end
            was_eligible = eligible;
        end
    end
endmodule
