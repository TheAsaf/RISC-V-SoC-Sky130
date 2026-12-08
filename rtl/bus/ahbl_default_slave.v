// The fabric expands this completion into the two-cycle AHB-Lite ERROR.
module ahbl_default_slave (
    input wire valid,
    output wire ready, error
);
    assign ready = valid;
    assign error = valid;
endmodule
