# Single-channel DMA

The DMA is AHB-Lite initiator 1. The CPU programs it through the APB window at
`0x2000_1000`. UART register and DMA register accesses share the APB bridge.
The transfer engine accesses SRAM through AHB-Lite and the UART data queues
through dedicated byte streams. It issues no AHB request while waiting for a
UART byte or for TX FIFO space. IRQ 4 is level-sensitive.

| Offset | Register | Semantics |
|---:|---|---|
| 0x00 | SRC_ADDR | Source byte address |
| 0x04 | DST_ADDR | Destination byte address |
| 0x08 | LEN_BYTES | Number of destination bytes to commit |
| 0x0c | CTRL | Write bit 0 to START. Bits 2:1 select SRAM copy (0), RX (1), TX (2). Bit 3 selects word width. Bits 4 and 5 increment source and destination. Bits 6 and 7 enable DONE and ERROR IRQ. |
| 0x10 | STATUS | BUSY bit 0, sticky DONE bit 1, sticky ERROR bit 2, IRQ bit 3, fault code bits 7:4. Write ones to bits 1 and 2 to acknowledge. |
| 0x14 | BYTES_DONE | Committed destination bytes |
| 0x18 | FAULT_ADDR | Failing endpoint address, or zero for mode or length errors |
| 0x1c | TIMEOUT | UART-stream stall limit in cycles, low 16 bits. Reset value 65535. Zero disables the limit. |

Use aligned word accesses and full write strobes. Reads from unmapped offsets
and writes to read-only registers return APB ERROR. While BUSY, any
configuration write including a second START returns APB ERROR. STATUS W1C
remains accessible. The Pico adapter returns zero and sets its existing sticky
bus fault on APB ERROR. A rejected START leaves the active snapshot,
counters, and eventual IRQ intact. An accepted START clears the prior terminal
status and snapshots the registers. A new completion wins over concurrent W1C.

SRAM copy requires width 4, word-aligned endpoints, and a positive length
divisible by 4. RX and TX require byte width with fixed UART endpoints at
`0x2000_0004` and `0x2000_0000`, respectively. SRAM window bounds and
non-wrapping ranges are checked up front, as is overlap between two
incrementing SRAM ranges. Fixed SRAM endpoints repeat the same address.
Validation failure reports zero progress.

| Fault code | Meaning |
|---:|---|
| 1 | Unsupported mode or width |
| 2 | Zero or invalid length |
| 3 | Invalid source address, range, alignment, or increment |
| 4 | Invalid destination address, range, alignment, or increment |
| 5 | Overlapping incrementing SRAM ranges |
| 6 | AHB-Lite transfer ERROR |
| 7 | UART goes offline |
| 8 | UART-stream stall timeout |

The DMA owns the selected UART queue while active. CPU accesses to its
RX data read or TX data write return APB ERROR during ownership. CPU status
reads remain available. UART RX IRQ 3 is masked while the DMA owns RX.
DMA DONE in TX mode means that the last byte entered the FIFO. Software can
wait for an empty FIFO and inactive serializer using UART STATUS bits 1 and 0.
An RX byte accepted into the buffer can be lost if its SRAM write fails.
On a UART offline indication, an issued AHB transfer drains before reporting
the committed prefix. A UART-only reset aborts DMA peripheral modes and
leaves SRAM-to-SRAM mode active. A system reset clears DMA state.
[UART reset and recovery](cdc-reset.md)

## Benchmarks

The matched runs use the same payloads and 50 MHz simulation clock, with
434 cycles per UART bit and 8N1. Cold reset, buffer initialization and the
testbench's command byte are before the measured start. Quiet DMA runs execute
register-only background work. Contended runs use a background SRAM
increment loop. The software reference interleaves the same SRAM increment
between beats and while waiting for UART. Counts describe the background
work completed by each path under its own schedule.

CPU service for software includes transfer instructions and UART polling.
It excludes the time in the background work subroutine. DMA service includes
register setup, interrupt entry, acknowledgement, and return to the
foreground. The background loop does not poll for completion. DMA work counts
run until interrupt preemption. Elapsed cycles run from the start marker to
the foreground completion marker, including the completion service. Throughput
uses the observed last SRAM commit or last TX FIFO push. TX wire throughput
uses the serializer's last stop-bit completion. The testbench decodes every
TX byte independently.

The utilization window starts at the firmware start marker and ends at the
last payload commit. Occupancy is reported separately for ROM, SRAM, APB
and the default target. Arbitration latency is the number of cycles from
capture of an eligible request to the target address grant. p95 uses the
nearest-rank rule. The monitor checks the one-other-completion bound after
any already active transfer finishes. The matched area comparison uses the
same benchmark boot ROM, memory, constraints, PDK views and mapping strategy,
with `ENABLE_DMA` as the build parameter.
