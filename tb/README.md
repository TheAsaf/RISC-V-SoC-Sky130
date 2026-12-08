# Directed verification

| Command at the repository root | Coverage |
|---|---|
| `make baseline-collisions` | Confirms that the two collision probes fail on the qualified Phase 0 RTL. |
| `make unit SUITE=uart` | UART collisions, byte strobes, TX backpressure, RX overrun, parity transitions and sticky errors. |
| `make e2e TEST=cold-boot-uart MEM=ff-comb` | Boot and IRQ service with unknown and randomized initial SRAM. |
| `make e2e TEST=uart-irq-context MEM=ff-comb` | Register-context probe, repeated IRQ service and ordered echo, in both SRAM modes. |
| `make legacy-regression` | Original UART scenarios and the pin-driven SoC ROM boot harness. |

Simulation outputs are under `build/tb/`. The SoC tests consume the same generated ROM as synthesis and drive the external UART, clock and reset pins. Internal monitors record accepted bus transactions and interrupt latency.
