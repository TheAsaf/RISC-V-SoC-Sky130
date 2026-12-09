# DMA-enabled RISC-V SoC on Sky130

A PicoRV32 RV32I SoC boots firmware from on-chip ROM and uses a two-initiator AHB-Lite fabric to connect the CPU and DMA to SRAM and an independently clocked UART.

| Measured result | Evidence |
|---|---|
| Phase 5 verification reached 78/78 functional bins with seeds 1–64. PDR and bounded DMA progress checks passed. | [Verification CI and counterexample](docs/verification/formal-bugs.md) |
| Phase 6 reached zero router DRC markers and passed setup, hold, CDC and both GLS modes at 25 MHz system / 10 MHz UART. The release gate remains open. | [Physical evidence and release status](docs/physical/timing-closure.md) |
| On the matched Phase 3 `macro-reg` benchmark, a 256-byte DMA SRAM copy saved 3,717 CPU cycles without contention and 4,788 with contention. | [DMA contract and benchmark method](docs/spec/dma.md) |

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

![VCD excerpt. UART-only reset interrupts peripheral DMA and retains the committed prefix](docs/images/phase4-cdc-reset.png)

The reset waveform is from Phase 4 commit `7d2e489856acacc7a884b023c674378685101dd5`. [Phase 4 CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48254591016) · [Trace and CDC audit](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48254591016/artifacts/16261275353)

## Routed implementation

The `macro-reg` candidate closed routing and TT timing at 25 MHz system / 10 MHz UART. It passed the CDC constraint audit and the two post-route functional simulation modes. The measured die area is 0.8075 mm², including 0.1907 mm² for the SRAM. The matching reset path improved from −16.7960 ns to +32.7319 ns after buffering and upsizing. [Signoff report and timing case study](docs/physical/timing-closure.md) · [Pinned CI and raw artifacts](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414617)

![Met3–met5 shapes rendered from the routed Phase 6 candidate GDS](docs/images/phase6-candidate-layout.png)

The release gate remains open on 79,522 layout-deck markers reproduced in the locked standalone SRAM GDS, an LVS mismatch, and antenna violations on 15 nets and 16 pins. The PPA sweep and `v2.0.0` depend on a clean signoff build. [SRAM move and congestion maps](docs/physical/timing-closure.md#congestion-and-routing) · [Candidate measurements and exit codes](docs/results/phase6-candidate.json)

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
