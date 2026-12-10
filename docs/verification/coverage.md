# Verification matrix

The Linux x86‑64 verification run for commit `57fa8bd6aebe226c1b395c6c8a635a4cd25cc9fe` hit all 78 required bins with Icarus Verilog 12.0 and DMA seeds 1–64. Each seed changes payloads and stall lengths. The API-visible SRAM, UART and reset checks use directed stimulus. [CI run](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48307453764) · [JUnit, commands, logs and traces](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48307453764/artifacts/16285952387)

The final pinned run repeated all 64 seeds and reproduced the same coverage. [Final verification run at commit `02d8844e79178bc3cad7760c8d035f0c4d6580ea`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414543) · [Raw logs, exit codes, JUnit and VCDs](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414543/artifacts/16289316574)

| Cross | Observed / required |
|---|---:|
| DMA mode × source stalls × destination stalls × success/bus fault with committed prefix | 24 / 24 |
| Memory implementation × byte/halfword/word × response latency × read/write | 18 / 18 |
| UART 8N1/8E1/8O1 × empty/partial/full RX queue × error outcome | 30 / 30 |
| System/UART-only reset × DMA mode | 6 / 6 |

The UART mode without parity cannot reach the parity-error bins because the receiver skips `S_PARITY`. The SRAM RTL selects one-cycle completion for `ff-comb` and two-cycle completion for the registered variants. Other mode/latency combinations are excluded by construction. [UART receive FSM](../../rtl/uart_rx.v) · [SRAM interface](../../rtl/mem/sram_ahbl.v)

| Formal scope | Proof | Cover depth |
|---|---|---:|
| UART framing/parity W1C priority | PDR | 58 |
| Synchronous FIFO occupancy, flags and head order at depth 8 with 2-bit data | PDR | 24 |
| Asynchronous FIFO depth 8 capacity and Gray transitions with independent digital clocks and common flush | PDR, multiclock | 68 |
| Dual AHB-Lite initiator grants, ownership, wait-state stability and response routing | PDR | 18 |
| APB setup/access sequencing and stability through wait states | PDR | 12 |
| DMA request stability, ownership and committed bytes | PDR | 24 |
| Single-word DMA copy progress with immediate bus acceptance and a successful next-cycle response | BMC, 16 steps | 16 |

The integrated firmware passed on RTL, the technology-mapped netlist and the routed macro build. The smoke checks boot initialization and IRQ context, then performs and checks all three DMA modes. Each stage produced `UVPCR`, the exact eight-byte UART loopback, and `DONE` with four acknowledged IRQs. RTL, mapped GLS, routed GLS at 1 ps sequential delay and routed zero-delay GLS each exited `0`. [Pinned GLS at commit `74fcd9bac38838d77eac487f8609cd80846c6d80`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48297092648) · [GLS raw logs, exit codes and traces](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48297092648/artifacts/16284751847)

Scope limits include physical metastability, mixed independent FIFO reset without a common flush, and unconstrained bus liveness. End-to-end asynchronous FIFO byte order is checked by the directed clock-ratio scoreboards. [Formal results](../results/formal.json) · [Coverage JSON](../results/coverage.json) · [Formal harnesses](../../formal/harness)

```sh
make formal
make coverage-check SEEDS=8
make coverage-check SEEDS=64
```
