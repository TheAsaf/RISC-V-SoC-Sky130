module dma_regs (
    input wire clk, rst_n, access, pwrite,
    input wire [11:0] paddr,
    input wire [31:0] pwdata,
    input wire [3:0] pstrb,
    output wire pready, pslverr,
    output reg [31:0] prdata,
    output reg [31:0] src_addr, dst_addr, length,
    output reg [15:0] timeout_cycles,
    output wire start,
    output wire [7:0] start_ctrl,
    input wire busy, finished, failed,
    input wire [3:0] fault_code,
    input wire [31:0] bytes_done, fault_addr,
    output wire irq
);
    localparam [11:0] SRC=0, DST=4, LEN=8, CTRL=12, STATUS=16, DONE_BYTES=20,
                      FAULT=24, TIMEOUT=28;
    reg [7:1] ctrl;
    reg [1:0] sticky, irq_enable;
    wire legal_read = paddr[1:0] == 0 && paddr <= TIMEOUT;
    wire configurable = paddr == SRC || paddr == DST || paddr == LEN ||
                        paddr == CTRL || paddr == TIMEOUT;
    wire legal_write = pstrb == 4'b1111 && (paddr == STATUS || (configurable && !busy));
    wire write_reg = access && pwrite && !pslverr;
    wire ack = write_reg && paddr == STATUS;
    assign pready = access;
    assign pslverr = access && (pwrite ? !legal_write : !legal_read);
    assign start = write_reg && paddr == CTRL && pwdata[0];
    assign start_ctrl = pwdata[7:0];
    assign irq = |(sticky & irq_enable);

    always @* begin
        case (paddr)
            SRC: prdata = src_addr;
            DST: prdata = dst_addr;
            LEN: prdata = length;
            CTRL: prdata = {24'b0, ctrl, 1'b0};
            STATUS: prdata = {24'b0, fault_code, irq, sticky[1], sticky[0], busy};
            DONE_BYTES: prdata = bytes_done;
            FAULT: prdata = fault_addr;
            TIMEOUT: prdata = {16'b0, timeout_cycles};
            default: prdata = 0;
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            src_addr <= 0;
            dst_addr <= 0;
            length <= 0;
            ctrl <= 0;
            timeout_cycles <= 16'hffff;
            sticky <= 0;
            irq_enable <= 0;
        end else begin
            if (write_reg) begin
                case (paddr)
                    SRC: src_addr <= pwdata;
                    DST: dst_addr <= pwdata;
                    LEN: length <= pwdata;
                    CTRL: ctrl <= pwdata[7:1];
                    TIMEOUT: timeout_cycles <= pwdata[15:0];
                    default: ;
                endcase
            end
            if (start) begin
                sticky <= 0;
                irq_enable <= pwdata[7:6];
            end else begin
                sticky <= (sticky & ~(ack ? pwdata[2:1] : 2'b0)) | {failed, finished};
            end
        end
    end
endmodule
