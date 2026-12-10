# DMA-enabled RISC-V SoC on Sky130

![Sky130 SoC. Upper metal rendered from the pinned closure GDS](docs/images/phase6-closure-layout.png)

*Actual met3–met5 geometry from the pinned 25 MHz system / 10 MHz UART closure route. The dashed outline is the SRAM. [Figure source and reproduction](docs/portfolio.md#routed-gds).*

A PicoRV32 RV32I SoC boots firmware from on-chip ROM and uses a two-initiator AHB-Lite fabric to connect the CPU and DMA to SRAM and an independently clocked UART.

| Measured result | Evidence |
|---|---|
| **78/78 verification bins** across 64 seeds | [Coverage, proofs and replay commands](docs/verification/coverage.md) |
| **4,788 CPU cycles saved** by DMA on a contended 256-byte SRAM copy | [Matched benchmark and DMA contract](docs/spec/dma.md) |
| **+14.7606 ns setup**, **+0.1398 ns hold** at 25/10 MHz, TT nominal | [Extracted timing and raw reports](docs/physical/signoff-closure.md#pinned-linux-closure-candidate) |
| **5,261 → 0 detailed-router markers** on the physical baseline | [Routing change and signoff findings](docs/physical/timing-closure.md#congestion-and-routing) |
| **0 antenna violations** and a unique **`soc_top` LVS match** on one routed GDS | [Physical signoff evidence](docs/physical/signoff-closure.md#pinned-linux-closure-candidate) |

| Reviewer | Start here |
|---|---|
| RTL Design | [DMA registers, transfer scheduling and benchmark](docs/spec/dma.md) · [Mapped CDC schematic](docs/portfolio.md#mapped-schematic) |
| Verification | [Original UART failure, corrected proof and waveform](docs/verification/formal-bugs.md) · [Verification matrix](docs/verification/coverage.md) |
| Physical Design | [Layout, SRAM access, congestion and timing figures](docs/portfolio.md) · [Signoff closure evidence](docs/physical/signoff-closure.md) |

## Architecture

```mermaid
flowchart TD
    CPU["PicoRV32 · IRQ 3 UART, IRQ 4 DMA"] --> AHB["AHB-Lite · per-target round robin"]
    DMA["DMA engine · byte/word transfers"] --> AHB
    AHB --> ROM["8 KiB boot ROM"]
    AHB --> RAM["1 KiB SRAM"]
    AHB --> APB["AHB-Lite to APB bridge"]
    APB --> DMA
    APB --> REG["UART registers · system clock"]
    DMA <-->|Byte streams| REG
    REG <-->|Gray-pointer FIFOs and acknowledged crossings| UART["UART TX and RX · UART clock"]
```

| Address | Region |
|---|---|
| `0x0000_0000–0x0000_1fff` | Boot ROM |
| `0x0001_0000–0x0001_03ff` | Byte-addressable SRAM |
| `0x2000_0000–0x2000_000f` | UART TX, RX, status and control |
| `0x2000_0100` | CPU sticky bus-fault status |
| `0x2000_1000–0x2000_101f` | DMA control and status |

The DMA supports SRAM-to-SRAM word copies, UART RX-to-SRAM byte transfers and SRAM-to-UART TX byte transfers. It waits for UART FIFO handshakes without holding the AHB-Lite fabric. UART-only reset aborts UART DMA and preserves its committed-byte count. SRAM-only copies continue during this reset. [Memory map and boot](docs/spec/memory-map.md) · [CDC and reset contract](docs/spec/cdc-reset.md)

## Measured benchmarks

Matched Phase 3 `macro-reg` SRAM copies at a 50 MHz simulation clock include DMA setup and completion overhead in the CPU cycle savings. The CSVs cover all three modes, CPU and DMA elapsed cycles, background work, throughput, and separate FIFO-commit and last-stop-bit timing for UART TX. [Phase 3 commit `e114ade` and CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48173299890) · [Bench logs and waveforms](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48173299890/artifacts/16223578144)

| SRAM copy bytes | CPU cycles saved, quiet | CPU cycles saved, contended | DMA elapsed cycles, quiet / contended |
|---|---:|---:|---:|
| 16 | -483 | -432 | 921 / 921 |
| 64 | 357 | 612 | 998 / 1,002 |
| 256 | 3,717 | 4,788 | 1,382 / 1,424 |

[Macro-reg benchmark CSV](docs/results/phase3-macro-reg-dma.csv) · [FF-reg benchmark CSV](docs/results/phase3-ff-reg-dma.csv)

![VCD excerpt. CPU instruction fetches continue while DMA waits on the UART](docs/images/phase3-dma-overlap.png)

*CPU fetches continue during the shaded UART wait. The DMA reasserts its AHB request when the peripheral is ready. [Trace and reproduction](docs/portfolio.md#dma-and-cdc-waveforms).*

![VCD excerpt. UART-only reset interrupts peripheral DMA and retains the committed prefix](docs/images/phase4-cdc-reset.png)

*UART reset drops link readiness and aborts the peripheral transfer. The committed byte count remains available for software. [Trace and reproduction](docs/portfolio.md#dma-and-cdc-waveforms).*

The reset waveform is from Phase 4 commit `7d2e489856acacc7a884b023c674378685101dd5`. [Phase 4 CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48254591016) · [Trace and CDC audit](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48254591016/artifacts/16261275353)

## Routed implementation

The `macro-reg` candidate closed routing and TT timing at 25 MHz system / 10 MHz UART. It passed the CDC constraint audit and the two post-route functional simulation modes. The measured die area is 0.8075 mm², including 0.1907 mm² for the SRAM. The matching reset path improved from −16.7960 ns to +32.7319 ns after buffering and upsizing. [Signoff report and timing case study](docs/physical/timing-closure.md) · [Pinned CI and raw artifacts](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414617)

The pinned Linux closure build passes Magic/Netgen LVS, antenna, extracted timing, CDC and both post-route GLS modes. The GDS deck reports **79,522 markers**, all reproduced in the locked standalone SRAM, with **zero assembly-only markers**. The SRAM DRC result blocks the PPA sweep and `v2.0.0`. [Closure report](docs/physical/signoff-closure.md#pinned-linux-closure-candidate) · [Configuration, hashes and exit codes](docs/results/phase6-closure-candidate.json)

## Reproduce

Use the locked OpenLane Nix environment, Sky130A revision and RV32 toolchain. [Setup and PDK instructions](openlane/soc/README.md) · [Upgrade plan](docs/upgrade-plan.md)

```sh
make preflight PROFILE=physical-linux
make reproduce-bug BUG=uart-rx-read-arrival
make formal
make coverage-check SEEDS=8
make bench SUITE=dma MEM=macro-reg
make gls STAGE=route VARIANT=macro-reg
make firmware APP=gls_smoke
python3 scripts/phase6_physical.py
make check-physical VARIANT=macro-reg PROFILE=release
```
