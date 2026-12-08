# Phase 2 bus transactions

The two AHB-Lite initiator ports have independent HREADY, HRESP and HRDATA channels. The SoC connects PicoRV32 to port 0 and holds port 1 idle. The bus test drives both ports, including port 1 as the future DMA requester. Each port buffers one address/control phase. Each decoded target arbitrates available addresses round-robin and retains ownership through its data phase. The initiator drives HWDATA during the following data phase and holds it while HREADY is low. An independent target can complete while another target is stalled.

The fabric accepts aligned NONSEQ SINGLE byte, halfword and word transfers. Unmapped accesses, ROM writes, unsupported bursts or sizes, and misalignment go to the default error target. The port emits an ERROR first with HREADY low and then with HREADY high. Read data on ERROR is zero.

PicoRV32 supplies a word-aligned native address. The adapter derives HSIZE and the low address bits from legal store strobes. Loads fetch a full word and PicoRV32 extracts subwords. Sparse store strobes complete locally with zero data before reaching a target. Native stores and loads that fault set sticky bit 0 at `0x2000_0100`; writing bit 0 with lane 0 selected clears it. Hardware reset clears the bit.

The APB bridge holds captured PADDR, PWRITE, PWDATA and PSTRB through SETUP, ACCESS and waits. Read PSTRB is zero. The UART sees accepted requests on ACCESS with PREADY high and ignores upper-lane-only stores. PSLVERR is sampled at APB completion and becomes an AHB ERROR to the owning initiator.

[Arm AHB-Lite specification](https://documentation-service.arm.com/static/64258237314e245d086bc8c6) · [Arm APB specification](https://developer.arm.com/documentation/ihi0024/latest/)
