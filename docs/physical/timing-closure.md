# Physical implementation evidence

The initial release target is **25 MHz system and 10 MHz UART**. The locked SRAM views are LEF, GDS, a functional Verilog model, SPICE, and the **TT 1.8 V / 25 °C** Liberty. Whole-design timing with this macro is scoped to TT with nominal interconnect RC. [SRAM view hashes](../../toolchain/sram.lock.json) · [Phase 2 macro qualification](sram-integration.md)

## Congestion and routing

The matched `uart_smoke` experiment moved only the SRAM from `[115, 110]` to `[115, 206]` µm. Its global overflow fell from **113 to 0**. Resource usage fell from **26.60% to 21.83%**. The marked edges are from the router’s congestion report. [Matched run](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48265825273) · [Raw evidence](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48265825273/artifacts/16265556489)

![DEF floorplans and upper-metal power grid before and after the SRAM move](../images/phase5-floorplan.png)

![Router overflow before and after the SRAM move](../images/phase5-congestion.png)

The Phase 5 `gls_smoke` routed baseline had **5,261 detailed-router DRC markers**, including shorts, and passed post-route zero-delay GLS on the pinned runner. The first Phase 6 implementation added met1 follow-pin power rails, applied one site of padding on each side of standard cells, lowered placement density from 0.50 to 0.46 and let the detailed router continue through repair iteration 7. At 25/10 MHz the pinned detailed router reported **zero markers**, and the routed database, DEF and Verilog were exported. Its timing reporting step exited `1` because the locked OpenSTA expects `-group_count`. That checkpoint is used for subsequent independent checks. [Phase 5 baseline `74fcd9b`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48297092648) · [Phase 6 route `84690af`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48303574821) · [Routed database and raw reports](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48303574821/artifacts/16284564392)

## Routed checkpoint

![Upper metal rendered from the streamed GDS of the zero-router-DRC checkpoint](../images/phase6-checkpoint-layout.png)

The pinned checkpoint replay passed the CDC audit and functional post-route GLS at both zero delay and a 1 ps sequential unit delay. The standalone layout deck reported **79,522 markers**. Running the same deck on the locked standalone SRAM GDS reproduced **all 79,522 markers exactly** by cell, rule and marker geometry. There were no additional markers in the assembled checkpoint under that deck. The dominant rule was `m1.4` with 68,650 markers. The full-layout LVS comparison returned a mismatch. The cross-reference lists the schematic `sky130_fd_sc_hd__conb_1` without an extracted peer and skips the `soc_top` comparison. [Pinned checkpoint artifact](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48306411861/artifacts/16286257085) · [Machine-readable evidence](../results/phase6-checkpoint-summary.json)

| Checkpoint area | µm² |
|---|---:|
| Die | 807,500.0 |
| Standard-cell masters | 146,112.6 |
| SRAM macro | 190,712.6 |

The pinned replay measured setup worst slack of **−16.7960 ns**, setup TNS of **−4675.9980 ns**, and hold worst slack of **+0.1501 ns** at TT/nominal RC. The antenna checker identified **128 nets and 171 pins**. The raw constraint report lists **12 endpoints**. OpenDB inspection matched three to the reset synchronizers’ tie-high data pins and nine to disabled SRAM port 1 inputs. The disabled port 1 clock is tied low. [Pinned replay](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48307592195) · [Timing, antenna and constraint reports](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48307592195/artifacts/16287461744)

The area values come from the pinned routed OpenDB’s instance masters. The GDS render uses real shapes on met3–met5 and denotes the macro outline.

Router DRC, extracted setup and hold, standalone layout-deck DRC, LVS, antenna, CDC and GLS each have separate acceptance criteria. The release gate requires a single implementation that passes them together. The rest of the PPA sweep follows that gate.

```sh
make firmware APP=gls_smoke
python3 scripts/phase6_physical.py
make check-physical VARIANT=macro-reg PROFILE=release
```
