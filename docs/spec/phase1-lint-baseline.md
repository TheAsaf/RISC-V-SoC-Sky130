# Phase 0 lint baseline for Phase 1

Reviewed the OpenLane Verilator lint job for commit `7de97c73699fdbdb86e2729457f9f2758f9071a9` before editing RTL. [Raw baseline CI artifact](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48095902520/artifacts/16184875165).

| Severity | Rule | Count | Assessment |
|---|---|---:|---|
| Warning | TIMESCALEMOD | 441 | Generated Sky130 black-box stubs. Their declarations do not contain functional timing delays. |
| Warning | UNUSEDSIGNAL | 19 | 15 PicoRV32 debug/internal signals, TX completion, two unused bus inputs and the native address low bits. The native bus presents word-aligned addresses, so write-side byte semantics must use the strobes. |
| Warning | BLKSEQ | 19 | Upstream PicoRV32 sequential temporaries and IRQ accumulation. Blocking order can matter to behavior. Check the IRQ entry, pending mask and resume behavior in the new tests. |
| Warning | PINCONNECTEMPTY | 13 | Deliberately unused FIFO count and CPU outputs. |
| Warning | GENUNNAMED | 7 | Upstream PicoRV32 hierarchy naming. |
| Warning | PINMISSING | 2 | PicoRV32 trace outputs. Trace is disabled. |
| Error | All rules | 0 | Lint completed. |

The review found no synthesis-blocking diagnostic. Phase 1 keeps upstream PicoRV32 intact.
