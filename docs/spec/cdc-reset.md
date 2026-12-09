# UART clock crossing and reset

The APB registers, DMA and interconnect use `clk`. The UART serializers
use `uart_clk`. At the standard 50 MHz UART clock the default 434-cycle
divisor gives approximately 115200 baud. Testbenches can use shorter divisors.

## Queues and controls

TX crosses system to UART. RX crosses UART to system. Each queue has eight
bytes of storage and one extra Gray-pointer bit for wrap detection. Writes,
reads, full and empty are decided in their own clock domains. A serial byte
arriving when RX is locally full is dropped and sets overrun. A concurrent
system pop becomes visible after pointer synchronization.

A lane-0 control write completes over APB after the UART domain acknowledges
the parity settings. The payload stays fixed until acknowledgement. The
serializers capture parity settings at the start of each frame. Error flags
use a separate acknowledged bitmap. Errors that arrive during an outstanding
report accumulate for the next report. The system register applies
`(old_flags & ~w1c_mask) | delivered_flags` on each system edge.

| Register | Phase 4 behavior |
|---|---|
| STATUS bit 0 | TX outstanding. Clears after the last stop-bit completion crosses back via a Gray counter. |
| STATUS bit 1 | TX FIFO empty from the system-side pointer view. |
| STATUS bit 2 | TX FIFO full from the system-side pointer view. |
| CTRL bits 7 and 6 | Read-only transport online and RX armed. Bits 2:0 retain their existing meaning. |

## Reset and DMA

`rst_n` resets the system and flushes UART. `uart_rst_n` flushes UART alone.
Either assertion asynchronously invalidates both FIFO pointers and resets
mailboxes, status and parity to defaults. Local release needs two local
clock edges. Each side observes the other side's release before accepting
traffic. The system additionally synchronizes the transport notification
used by APB and DMA. A paused clock can delay recovery indefinitely.

A partial transmitted frame is truncated and the pad returns high. The RX
engine requires eleven consecutive bit periods of high line after a
flush so an old frame tail cannot become a new byte. A new peer exchange
should begin once CTRL reports RX armed. APB status and control reads remain
available during reset recovery. Data-register accesses and control writes
return APB ERROR while the transport is offline. A stalled transfer resolves
as an error when the offline indication reaches the system.

UART-only reset aborts either DMA peripheral direction with fault code 7.
The reported count is the committed SRAM prefix for RX and the number
already accepted by the TX FIFO for TX. UART reset can discard TX bytes
already counted in that FIFO. A launched SRAM write drains and, if it
succeeds, is included in the committed prefix. SRAM-to-SRAM transfers
continue through UART-only reset. A system reset clears the DMA itself.

## Physical constraints

The SoC SDC creates both clocks. It applies asynchronous exceptions to
reset ports and to the first D pin of each scalar synchronizer. The
second-stage synchronizer paths retain conventional same-clock timing.
Every Gray bit has a direct launch-to-first-stage max delay of the faster
clock period and a nonnegative min constraint. This common delay window
bounds the spread across each bus. Bundled data to the other domain has
the same delay window. Both FIFO payloads and both mailboxes are covered.

`make cdc-check STAGE=synth VARIANT=macro-reg` verifies connectivity and
prints live max and min timing paths for every Gray bit and the grouped
payload classes. It exports the applied SDC before a negative control
demonstrates how a broad asynchronous clock-group exception masks the Gray
paths. This negative control is confined to the audit process.

`make cdc-check STAGE=route VARIANT=macro-reg` places the complete mapped SoC,
builds both clock trees and detail-routes the synchronizer data nets with the
surrounding cells, macro and PDN in place. The audit verifies the placed
first- and second-stage registers and their input wires. STA uses extracted
nominal parasitics for the selected wires and records Gray arrival spans
and stage spacing. Whole-SoC routing and full timing signoff are separate
physical implementation deliverables.
