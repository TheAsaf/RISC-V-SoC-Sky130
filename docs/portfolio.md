# Design evidence

The figures use measured tool output. The links identify the tested RTL, firmware and physical build behind each figure. Download the indicated Actions artifact before running its reproduction command. The portable Python figure scripts use Matplotlib.

## Routed GDS

![Upper metal of the routed SoC and SRAM outline](images/phase6-closure-layout.png)

The dashed rectangle outlines the SRAM instance. Blue, green, and gold show actual met3, met4, and met5 geometry. This pinned 25 MHz system / 10 MHz UART build passes Magic/Netgen LVS, antenna, timing, CDC and GLS at TT nominal RC. The whole-GDS deck reports 79,522 SRAM-internal markers. [Tested commit `d972d12`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/commit/d972d129dc363824ff8fd0b8b74d9783056b60ae) · [CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48514479645) · [GDS and original SVG](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48514479645/artifacts/16395300918) · [Closure report](physical/signoff-closure.md#pinned-linux-closure-candidate)

```sh
SIGNOFF_BUILD="$PWD/closure-artifact/phase6/antenna-post-pass-2" \
  SRAM_CELL=sky130_sram_1kbyte_1rw1r_32x256_8 \
  klayout -b -r scripts/render_klayout.py
rsvg-convert -w 960 closure-artifact/phase6/antenna-post-pass-2/routed-layout.svg -o routed-layout.png
```

## Floorplan and congestion

![Placed SRAM and upper-metal grid before and after the move](images/phase5-floorplan.png)

Both views use the same die scale. The SRAM moved 96 µm north, opening space south of the macro. The stripes trace the PDN in the corresponding DEF files. [Tested commit `e2194bb`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/commit/e2194bb93a4232de3d14a745cdd6757f00420512) · [CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48265825273) · [Paired DEFs and logs](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48265825273/artifacts/16265556489)

![Same-scale router congestion before and after the SRAM move](images/phase5-congestion.png)

Red marks demand on edges with zero available tracks. Purple marks demand beyond capacity on other edges. The matched experiment reduced aggregate overflow from 113 to zero. [Tested commit `e2194bb`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/commit/e2194bb93a4232de3d14a745cdd6757f00420512) · [CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48265825273) · [Congestion reports](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48265825273/artifacts/16265556489)

```sh
python3 scripts/render_floorplan.py phase5-congestion.zip floorplan.png
python3 scripts/render_congestion.py --bundle phase5-congestion.zip --app uart_smoke --output congestion.png
```

### SRAM pins and supplies

![DEF and LEF close-ups of SRAM signal pins, supply lands and vias](images/sram-pin-power.png)

The left panel shows selected ports on the SRAM’s west and south edges in die coordinates. The right panel shows the west-side met4 supply lands and where DEF-defined met5 straps drop vias onto them. Gold is VDD and purple is VSS. The panel crops the SRAM to make the pin shapes and via landings legible. [Tested commit `02d8844`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/commit/02d8844e79178bc3cad7760c8d035f0c4d6580ea) · [CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414617) · [Floorplan DEF and power-grid logs](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414617/artifacts/16291873902) · [Locked LEF](../toolchain/sram.lock.json)

```sh
python3 scripts/render_signoff_evidence.py sram \
  physical-artifact/phase6/macro-reg/floorplan.def \
  "$PDK_ROOT/sky130A/libs.ref/sky130_sram_macros/lef/sky130_sram_1kbyte_1rw1r_32x256_8.lef" \
  --output sram-pin-power.png
```

## DMA and CDC waveforms

![CPU instruction fetches while the DMA waits on UART](images/phase3-dma-overlap.png)

The CPU keeps fetching instructions in both shaded UART-wait windows. The DMA requests and briefly owns AHB once a byte or a TX FIFO slot is available. [Tested commit `e114ade`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/commit/e114adee0b6fe3d176f741a071b1d9c7d640e34c) · [CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48173299890) · [DMA VCD and benchmarks](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48173299890/artifacts/16223578144)

![UART reset and DMA abort captured in the CDC regression](images/phase4-cdc-reset.png)

UART reset flushes the CDC link, aborting the transfer while preserving the committed byte count. The trace also shows readiness returning after reset. [Tested commit `7d2e489`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/commit/7d2e489856acacc7a884b023c674378685101dd5) · [CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48254591016) · [Reset VCD and CDC audit](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48254591016/artifacts/16261275353)

```sh
python3 scripts/render_dma_overlap.py phase3-dma.zip dma-overlap.png
python3 scripts/render_cdc_reset.py phase4-cdc.zip cdc-reset.png
```

## Mapped schematic

![Actual Sky130 flip-flop instances on the TX FIFO Gray-pointer crossing](images/tx-gray-netlist.png)

Follow bit 0 of the TX write pointer as it leaves the system clock domain and passes through the two mapped UART-clock flip-flops. The figure script reads and validates the actual D-to-Q connections in the netlist. [Tested commit `02d8844`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/commit/02d8844e79178bc3cad7760c8d035f0c4d6580ea) · [CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414617) · [Mapped netlist](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414617/artifacts/16291873902)

```sh
python3 scripts/render_signoff_evidence.py synchronizer \
  physical-artifact/phase5/macro-reg/gls_smoke/mapped/soc_top.v --output tx-gray-netlist.png
```

## Formal counterexample

![SMTBMC trace showing the original UART drops the new framing error on a W1C collision](images/uart-w1c-counterexample.png)

The trace presents the collision at step 42 and the low flag and readback at step 43. SMTBMC reports the failed sampled assertion at step 44. The original simulation and formal run expose the failure, and the corrected RTL gives the arriving event priority. [Original RTL `7de97c7`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/commit/7de97c73699fdbdb86e2729457f9f2758f9071a9) · [Verification commit `57fa8bd` and CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48307453764) · [Raw BMC trace and proof logs](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48307453764/artifacts/16285952387)

```sh
git fetch --no-tags --depth=1 origin 7de97c73699fdbdb86e2729457f9f2758f9071a9
python3 scripts/verify_phase5.py formal-counterexample
python3 scripts/render_signoff_evidence.py counterexample docs/verification/uart-w1c-original.vcd \
  --output uart-w1c-counterexample.png
make formal FORMAL_CASE=uart_regs
```

## Reset timing

![Measured setup path arrival and required times before and after reset fanout repair](images/reset-timing-path.png)

At the same 40 ns system period and TT nominal RC, the path from `_27893_/Q` to `_27526_/D` improves from −16.7960 ns to +32.7319 ns. The solid bar is data arrival. The dashed mark is required time. The direct launch fanout falls from 610 loads to seven after buffering and drive-strength changes. [Original route `84690af` and CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48307592195) · [Original STA](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48307592195/artifacts/16287461744) · [Repaired route `02d8844` and CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414617) · [Repaired STA](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414617/artifacts/16291873902)

```sh
python3 scripts/render_signoff_evidence.py timing docs/physical/evidence/reset-before-setup.rpt \
  docs/physical/evidence/reset-candidate-setup.rpt --output reset-timing-path.png
```
