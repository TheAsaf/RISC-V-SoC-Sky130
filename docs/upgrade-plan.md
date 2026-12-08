# DMA-Enabled RISC-V SoC: RTL Design, Formal Verification and Physical Implementation on SkyWater 130 nm

Keep PicoRV32 and make the **DMA engine, CPU/DMA arbitration, memory subsystem, and UART clock crossing** the original design work. The release should demonstrate all three DMA modes running under firmware, provide a reproducible formal counterexample and fix, and trace each physical-design result back to a routed run.

This is an execution plan. The `make` targets below are interfaces to implement in the repo. Frequencies, utilization settings, and seed ranges are proposed experiment inputs. Reported results must come from the runs.

## Phase 0 — Clean up the evidence and qualify the toolchain

**Resolve the SRAM constraint first.** The proposed macro is `sky130_sram_1kbyte_1rw1r_32x256_8`, a 256×32, byte-write, 1RW+1R design. A historical eFabless repository and shuttle snapshot contain this design, while OpenROAD-flow-scripts lists the corresponding generated configuration as broken in its build matrix. Treat the exact macro bundle and its provenance as a dependency. OpenLane can analyze a macro as a black box if timing views are missing, so a green STA summary alone is insufficient. The open SKY130 PDK is also labeled an experimental preview. Describe the result as an **open-PDK physical implementation of the SoC core** and specify the checks that ran. 

| Action | Exact repo changes |
|---|---|
| Remove unsupported claims | Edit `README.md`, `docs/physical_structure.md`, and `docs/reports/design_summary.md`. Remove the manufactured-silicon language, hardcoded timing and power claims, and synthetic layout captions. Attribute PicoRV32 upstream and identify the original RTL. |
| Remove misleading artifacts | Delete `docs/gen_gds_layout.py`, `docs/images/gds_layout.png`, `docs/images/timing_summary.png`, `docs/reports/timing_summary.txt`, and the tracked generic `docs/reports/soc_top_synth.v`. Remove hand-authored synthesis estimates in `docs/reports/synth_stats.txt`. Regenerate any retained figures from tool outputs. |
| Replace the reporting path | Rewrite `docs/gen_physical_artifacts.py` as a renderer that takes validated report JSON. Retire `docs/run_synth.ys` as the physical benchmark path. Keep a separate, explicitly generic Yosys audit in `scripts/audit_ff_baseline.ys` to count the memory’s storage bits. |
| Pin and validate the tools | Add `Makefile`, `.gitignore`, `toolchain/versions.lock`, `toolchain/sram.lock.json`, `scripts/preflight.py`, `scripts/run_openlane.py`, `scripts/collect_metrics.py`, and `schemas/run-summary.schema.json`. Migrate `openlane/soc/config.json` and `soc_top.sdc` to the pinned OpenLane 2 Classic flow. |
| Improve regression behavior | Modify `tb/Makefile`, `tb/uart_top_tb.v`, and `tb/soc_top_tb.v` so failures and watchdog timeouts return nonzero, including when a log is saved through `tee`. Send generated files to `build/`. |

Use a pinned Linux EDA environment, preferably x86-64 for the first reproducible run. Lock OpenLane, OpenROAD, Yosys, Magic, Netgen, KLayout, the PDK revision, the RISC-V compiler, simulators, and solvers. Record a source and SHA-256 for every macro view. Validate **LEF, GDS, executable Verilog model, synthesis stub, Liberty per claimed corner, and an LVS-compatible SPICE/CDL view**. Check cell names, pin directions and widths, supply names, footprint, and corner voltage/temperature compatibility. Require a small macro test to establish read latency, write-mask behavior, and the model’s actual clock-edge behavior.

Separately, compile a tiny UVM test that randomizes a transaction, samples a covergroup cross, and exports hit counts. Pin a simulator/UVM pair that passes the probe. Verilator documents cross coverage, but the chosen version and UVM subset still need to pass together. If the open stack fails the probe, qualify a licensed simulator before committing to the full UVM environment. 

```bash
make preflight PROFILE=rtl
make preflight PROFILE=uvm
make preflight PROFILE=sky130-macro
make legacy-regression
make synth VARIANT=legacy-ff
make check-reports VARIANT=legacy-ff STAGE=synth
```

**Exit gate:** The original directed regression runs from a clean checkout, and a deliberately failing check makes the shell command fail. The baseline netlist links against `sky130_fd_sc_hd` with zero unmapped functional cells. The audit separately confirms the 256×32 array’s 8,192 storage bits and records what the mapped design actually contains. Report generation fails on missing source files, unknown metric keys, or a run/commit mismatch. A failing macro preflight blocks the macro portion of the release. The FF implementation and RTL work can continue independently.

## Phase 1 — Fix UART transaction semantics and boot from reset

**Files:** Modify `rtl/uart_top.v`, `rtl/uart_rx.v`, `rtl/uart_tx.v`, `rtl/sync_fifo.v`, `rtl/soc_bus.v`, `rtl/soc_sram.v`, and `rtl/soc_top.v`. Add `rtl/mem/boot_rom.sv`, `firmware/gen_boot_rom.py`, `docs/spec/uart.md`, and `docs/spec/memory-map.md`. Modify `firmware/start.S`, `firmware/main.c`, `firmware/uart_drv.h`, `firmware/link.ld`, and `firmware/Makefile`. Add `tb/unit/uart_mmio_tb.sv` and `tb/e2e/cold_boot_tb.sv`. Retire `firmware/firmware.py` and the tracked `firmware.hex` once the ROM-based smoke test replaces the legacy image.

1. **Make side effects occur exactly once.** Define `accept = request && ready`. A TX write waits while the TX FIFO is full and enqueues once upon acceptance. RX reads pop only on acceptance. Keep an empty RX read nonblocking, return zero, and use `STATUS.RX_EMPTY` to distinguish an empty read from a valid zero byte.
2. **Replace the RX latch with an eight-entry FIFO.** With one stored byte and a simultaneous pop/push, return the old head and retain the new byte. A synchronous full FIFO can accept a replacement when a pop frees a slot on the same edge. If the incoming serial byte cannot be accepted, preserve queued data, drop the new byte, and set sticky overrun. UART RX has no wire-level backpressure in this design.
3. **Make W1C set-dominant.** Compute sticky status as `(old & ~accepted_clear_mask) | new_events`. Test that writing zero, or writing an unselected byte lane, leaves the flag unchanged. Test parity and framing errors independently and together.
4. **Lock parity per frame.** TX snapshots parity mode when it accepts a byte into the serializer. RX snapshots it on candidate start detection and uses it through frame validation. A control write during a frame takes effect on a subsequent frame. Test the boundary cycle explicitly.
5. **Honor MMIO byte lanes.** Preserve the four existing UART word offsets. Define the existing eight-bit fields in lane 0. Upper-lane-only writes cause no enqueue, configuration change, or W1C clear. Test all four byte lanes, aligned word accesses, and the supported subword forms.
6. **Boot from synthesizable ROM.** Link reset and IRQ vectors into ROM. Generate deterministic synthesizable ROM contents from the linked firmware and run code from ROM, with stack and writable data in SRAM. Initialize `.data` and `.bss` in startup code. Add linker assertions for the stack and writable sections. Convert the SoC testbench to drive the external clocks, reset, and UART pins without loading or forcing the DUT’s memory. Audit the PicoRV32 IRQ configuration and ABI. Use external IRQ bits 3 and 4 for UART and DMA, configure them as level-sensitive, and test that the ISR preserves interrupted execution. PicoRV32 exposes `LATCHED_IRQ` to select level versus latched behavior. [A Size-Optimized RISC-V CPU · GitHub](https://github.com/YosysHQ/picorv32?utm_source=chatgpt.com)

```bash
make firmware APP=uart_smoke
make unit SUITE=uart
make e2e TEST=cold-boot-uart MEM=ff-comb
make e2e TEST=uart-irq-context MEM=ff-comb
```

**Exit gate:** Targeted tests reproduce the old RX and W1C failures on the pre-fix RTL and pass on the fixed RTL. A full-TX write completes exactly once after space opens. Back-to-back frames, parity changes, lane masking, and overrun match the written specification. Cold boot reaches a firmware signature and services an external UART IRQ with SRAM initially unknown and with a second run using randomized SRAM contents. Record cold-boot cycles, accepted TX/RX bytes, full-write stall length, RX overrun threshold, and IRQ-to-first-handler-access latency.

## Phase 2 — Introduce AHB-Lite/APB and the SRAM macro

**Files:** Add `rtl/bus/pico_ahbl_adapter.sv`, `ahbl_fabric.sv`, `ahbl_to_apb.sv`, `ahbl_default_slave.sv`, and `uart_apb.sv` under `rtl/bus/`. Add `rtl/mem/sram_ahbl.sv`, `sram_ff.sv`, and `sram_sky130.sv`. Modify `rtl/soc_top.v`, remove `rtl/soc_bus.v` and `rtl/soc_sram.v` once their replacements pass the regressions, and update `openlane/soc/config.json`. Add `openlane/soc/variants/{ff-comb,ff-reg,macro-reg}.json`, `openlane/soc/pdn_macro.tcl`, `docs/spec/bus.md`, `docs/physical/sram-integration.md`, and `tb/unit/{ahbl_apb_tb,sram_tb}.sv`.

Use **two isolated AHB-Lite initiator ports** for PicoRV32 and DMA, with per-target round-robin arbitration inside the fabric. Bring up the CPU port first and exercise the other port with a testbench requester. Support `SINGLE` transfers with one outstanding transaction per initiator. Preserve address/data phase ownership through waits and route completion to the original requester. Separate ROM and SRAM targets so a CPU executing from ROM can overlap a DMA access to SRAM. Map unmapped accesses to the AHB-Lite error response and define the Pico adapter’s fault behavior explicitly, since PicoRV32’s native memory interface has no error-response input. Add a visible sticky fault with deterministic completion for CPU accesses. [documentation-service.arm.com](https://documentation-service.arm.com/static/64258237314e245d086bc8c6?utm_source=chatgpt.com#page=22)

Use APB with `PSTRB`, `PREADY`, and `PSLVERR`. Derive AHB `HSIZE` and byte address from legal PicoRV32 write strobes, then derive APB `PSTRB` from the captured AHB transfer. Preserve full-word reads on the Pico side and verify how the core extracts subwords. Reject unsupported strobe patterns before they reach a peripheral. Preserve APB controls during `SETUP`, `ACCESS`, and extended waits. 

Place ROM at `0x0000_0000` through `0x0000_1FFF`, 1 KiB SRAM at `0x0001_0000` through `0x0001_03FF`, UART at `0x2000_0000`, and reserve `0x2000_1000` for DMA configuration. Update the linker and reset/IRQ vectors accordingly. Use the macro’s RW port and explicitly tie off its unused read port. Complete a macro read only after the wrapper can sample valid data. Route byte enables into the macro write mask and verify read-after-write, back-to-back accesses, each lane, and reset during a pending access. Connect named macro power pins to the SoC PDN, and check connectivity, routing obstructions, and pin access in a small test floorplan before routing the full design.

```bash
make unit SUITE=bus
make unit SUITE=sram MEM=ff-comb
make unit SUITE=sram MEM=ff-reg
make unit SUITE=sram MEM=macro-reg
make e2e TEST=cold-boot-uart MEM=macro-reg
make physical VARIANT=macro-reg STAGE=floorplan
```

**Exit gate:** Both initiators pass simultaneous-request, stalled-response, and injected-error tests. Responses return to the correct owner, and every accepted write has exactly one side effect. All memory variants pass the same address/data scoreboard and ROM-boot test. The macro links against a real Liberty view in the qualified corner and appears with connected supply pins in the floorplan database. Record read/write cycles, firmware workload cycles, mapped storage FF count, mapped standard-cell area, macro footprint, and floorplan area. Keep the legacy baseline separate from the three like-for-like V2 variants.

## Phase 3 — Implement DMA and measure the architectural tradeoff

**Files:** Add `rtl/dma/{dma_engine,dma_regs,dma_ahbl_master,dma_uart_mux}.sv`, `docs/spec/dma.md`, `tb/unit/dma_tb.sv`, `tb/e2e/dma_soc_tb.sv`, `tb/bench/dma_counters.sv`, `firmware/apps/{dma_smoke,dma_bench}.c`, and `scripts/collect_bench.py`. Modify the top, fabric, UART integration, and firmware headers.

- **Programmer interface.** Define `SRC_ADDR`, `DST_ADDR`, `LEN_BYTES`, `CTRL`, `STATUS`, `BYTES_DONE`, and `FAULT_ADDR`. Snapshot configuration at accepted `START`. Expose busy and sticky done/error, plus IRQ enables. Specify what a second `START` returns while busy and test that it leaves the active transfer intact.
- **Datapath.** Start with one channel, a one-beat data buffer, and one outstanding AHB transaction. Support aligned 32-bit memory-to-memory copies and byte-wide UART transfers. Implement independent fixed/increment settings on memory endpoints. UART endpoints are fixed and use local `valid/ready` byte streams. Prevalidate zero length, alignment, overflow, out-of-range addresses, unsupported mode/width combinations, and overlapping incrementing memory ranges.
- **Backpressure and ownership.** Hold accepted source data stable until the destination accepts it. Grant DMA exclusive ownership of the relevant UART queue during a peripheral transfer. Keep CPU status reads available and return an APB error for conflicting data-register accesses. Route peripheral data through streams so waiting for RX or TX space consumes no AHB grant.
- **Completion and errors.** Count only committed destination bytes. Terminate on AHB/APB configuration errors, peripheral reset, or programmable endpoint timeout, and report the committed prefix. In peripheral-to-memory mode, specify that a byte already popped into the DMA buffer may be lost if its write fails. In memory-to-peripheral mode, `DONE` means the last byte entered the TX FIFO. Expose serializer idle separately so firmware can wait for the final stop bit. Raise a level IRQ until acknowledged by W1C.

```bash
make unit SUITE=dma
make e2e TEST=dma-all-modes MEM=ff-reg
make e2e TEST=dma-all-modes MEM=macro-reg
make bench SUITE=dma MEM=ff-reg
make bench SUITE=dma MEM=macro-reg
```

**Exit gate:** Firmware completes all three modes and matches CPU-copy or CPU-driven UART output byte-for-byte. Directed tests cover stalled source/destination, concurrent CPU requests, fixed addresses, error after partial completion, and IRQ acknowledgement. Under finite slave response and sustained competing requests, each requester wins within one competing completed transfer per target after the current transfer finishes. An overlap trace shows the CPU making forward progress while a DMA transfer is active.

Use identical payloads of **16, 64, and 256 bytes**, with quiet and contended cases. Keep the payload, compiler flags, clock, and memory variant fixed within each comparison.

| Benchmark | Exact measurement |
|---|---|
| CPU cycles saved | CPU cycles spent on the software transfer path minus DMA setup and completion-service cycles. Charge any polling to the DMA path. Also report background work completed during the transfer and total elapsed cycles. |
| Throughput | Committed bytes divided by elapsed cycles. Convert to bytes/s at the stated frequency. For TX, publish both FIFO enqueue completion and last-stop-bit completion. |
| Bus utilization | Per target, occupied cycles divided by observation cycles. Also record completion and wait cycles per initiator so stalls remain visible. |
| Arbitration latency | Cycles from an eligible request to address acceptance. Report median, p95, and max for CPU and DMA under the same workload. |
| Area overhead | Map matched builds with and without DMA, retaining the same memory, clock constraints, benchmarks’ firmware ROM, and synthesis strategy. Report absolute and percentage mapped logic delta. Separately report routed area if measured. |

## Phase 4 — Put UART in its own clock domain

**Files:** Add `rtl/cdc/{async_fifo_gray,reset_sync,uart_reset_link,cfg_mailbox,event_bridge}.sv`, `rtl/uart_cdc_bridge.sv`, `openlane/soc/cdc.sdc`, `scripts/check_cdc_constraints.py`, `docs/spec/cdc-reset.md`, and `tb/unit/uart_cdc_tb.sv`. Modify `rtl/soc_top.v`, the UART front end and engine connections, DMA abort wiring, and the top-level SDC.

Replace the synchronous queues at the boundary with two power-of-two-depth Gray-pointer FIFOs. TX crosses system→UART; RX crosses UART→system. Synchronize Gray pointers and derive full/empty locally. At the serial RX boundary, a locally full FIFO drops the arriving byte and flags overrun. A system pop may take synchronizer latency to become visible on the UART side. Transfer parity configuration using a request/acknowledge mailbox with stable payload. Deliver UART errors through an acknowledged event bridge that retains a new pending event during acknowledgement. Apply hardware-set-over-W1C priority in the system domain.

Give the system and UART domains independent reset inputs and synchronous local deassertion. Adopt an explicit **flush-on-either-reset** contract for the shared UART transport: invalidate both FIFO directions, clear ownership, and block traffic until both sides acknowledge readiness. UART-only reset aborts a live peripheral DMA transfer, preserves its committed count, and leaves memory-to-memory DMA unaffected. Firmware can detect the abort and retry. Define partial serial frames as discarded on UART reset.

Constrain and audit both clocks, synchronizer paths, and Gray-pointer path delay/skew in the actual STA tool. Check that asynchronous exceptions do not override the intended Gray-bus constraints. Verify synchronizer preservation and placement on the routed netlist. Simulation and formal can exercise digital CDC behavior under modeled assumptions. Physical review covers the synchronizer structure and constraints.

```bash
make unit SUITE=cdc
make e2e TEST=cdc-reset-dma MEM=macro-reg
make cdc-check STAGE=synth VARIANT=macro-reg
```

**Exit gate:** Scoreboards preserve byte order across fast-to-slow, slow-to-fast, and drifting-phase clocks. Tests cover pointer wrap, FIFO full/empty transitions, a paused clock, either reset alone, and reset during a stalled or active transfer. No pre-reset payload emerges after restart. Record enqueue-to-visible latency in destination clocks, recovery time, throughput, and RX error behavior under clock-ratio and phase sweeps.

## Phase 5 — Close verification with reproducible evidence

Build the directed tests and local properties alongside each RTL phase. Use this phase to close the requirement matrix and run the integrated regressions.

**Files:** Add `dv/uvm/{agents,env,sequences,tests}/`, `dv/uvm/coverage.sv`, `dv/uvm/files.f`, `dv/assertions/`, `formal/{uart_regs,sync_fifo,async_fifo,ahbl_arbiter,dma}.sby`, `formal/harness/`, `tb/gls/soc_smoke_tb.sv`, `scripts/run_gls.py`, `.github/workflows/{ci,physical}.yml`, `docs/verification/{test-plan,coverage,formal-bugs}.md`, and `dv/seeds.txt`.

| Layer | Acceptance evidence |
|---|---|
| UVM and functional coverage | APB, AHB-Lite, and UART agents with monitors, a reference model, and a scoreboard. Cross DMA mode × backpressure × outcome; memory mode × transfer size × response latency; and UART mode × parity/framing error × queue state. Add targeted reset × ownership scenarios. Close every bin in the requirements matrix or document why it is unreachable and show the supporting property or protocol rule. |
| SVA and formal | Assert request stability, single ownership, response routing, one side effect per accepted MMIO transfer, FIFO occupancy and order, W1C priority, and DMA accounting. Use a supported formal syntax for each property, with shared intent between SVA simulation assertions and SBY harnesses. Run induction-based proofs for scoped safety properties, cover tasks for collisions/wrap/reset/dual requests, and bounded progress checks with explicit fairness and clock assumptions. Use `multiclock on` for the async FIFO. Report proof status, bounds, assumptions, and proved parameterizations. SBY distinguishes `prove`, `bmc`, and `cover`. [YosysHQ SBY documentation](https://yosyshq.readthedocs.io/projects/sby/en/latest/reference.html?utm_source=chatgpt.com) |
| Bug report | Reproduce the old RX read/arrival race or W1C priority failure with a property and retain the actual failing trace. Document the old commit, failing property, cycle-by-cycle cause, fix commit, regression, and after-fix proof. Make the reproducer check for the expected property failure so a compile error cannot satisfy it. |
| Firmware and gate-level smoke | Run cold boot, IRQ context preservation, and a short transaction in all three DMA modes on RTL, mapped synthesis, and routed netlists. Use the PDK cell Verilog and functional macro model with an external-interface testbench. Label zero-delay GLS explicitly. Run SDF-annotated checks only if the pinned simulator successfully annotates a validated netlist/SDF pair, and report annotation coverage if claimed. |
| CI | PRs run unit, firmware, lint, formal, and seeds `1–8`. Nightly or release CI runs seeds `1–64`, coverage merge, and qualified physical/GLS jobs. Emit JUnit, simulator version, test name, resolved seed, and exact replay command. Preserve failing waveforms as CI artifacts. |

```bash
make lint unit
make e2e TEST=all MEM=macro-reg
make uvm SEEDS=1-64
make coverage-check
make formal
sby -f formal/async_fifo.sby prove cover
make reproduce-bug BUG=uart-rx-read-arrival
make gls STAGE=synth VARIANT=macro-reg
make gls STAGE=route VARIANT=macro-reg
```

**Exit gate:** No unexpected errors, unknown results, or timeouts in required jobs. Every required functional bin is hit or has a reviewed exclusion. The pre-fix counterexample replays, the fix passes, and both gate-level stages produce the expected firmware signature. Record required bins hit/total, property outcomes by proof mode, and UVM seed replay data.

## Phase 6 — Route the design, sweep PPA, and close a real failing path

**Files:** Add `openlane/soc/experiments.yaml`, `openlane/soc/report_sta.tcl`, `openlane/soc/report_power.tcl`, `scripts/run_sweep.py`, `scripts/check_physical.py`, `docs/physical/{methodology,timing-closure}.md`, and generated `docs/results/{ppa.csv,signoff.json,timing-paths.md}`. Modify the top-level and CDC SDCs with reviewed clock, reset, GPIO/UART I/O, and path constraints.

Run a staged sweep that changes one factor at a time. Make **25 MHz system / 10 MHz UART** the initial release target. Test **40 and 50 MHz** system stress points with UART fixed. Sweep **30%, 40%, and 50%** target utilization where legal, and compare the area and speed synthesis strategies supported by the pinned flow. Report achieved utilization and effective die area. Retune firmware/UART configuration only where the experiment calls for a clock change.

1. **Isolate memory effects.** Compare `ff-comb` against `ff-reg` to measure the read register’s effect. Compare `ff-reg` against `macro-reg` to isolate the storage implementation with the same visible read latency. Run a common-footprint comparison where all variants fit and a separate smallest-clean-floorplan comparison. Publish both standard-cell and macro area so a drop in cell count cannot be mistaken for a drop in total area.
2. **Collect raw evidence automatically.** Parse mapped cell and macro area from the netlist/physical database, overflow and congestion from global routing, buffer and clock-buffer counts from the implemented netlist/database, and insertion delay/skew per clock from CTS and routed STA. Parse post-route setup and hold WNS/TNS per qualified PVT/RC combination, constraint coverage, DRC counts/deck, LVS mismatches/scope, and antenna reports. Record which checks cover macro internals versus the top-level hierarchy. OpenLane Classic has steps for these implementation and verification checks, and its corner model distinguishes device conditions from interconnect corners. 
3. **Estimate power from switching activity.** Use matched post-route gate-level VCD windows for idle, CPU copy, and DMA plus background work. Load matching Liberty, routed netlist, SDC and SPEF into STA, then check VCD scope and activity annotation before running the power report. Publish leakage, internal and switching power, the workload window, PVT, clock rates, annotation coverage, and energy per completed transfer. Label results as estimates. If the macro Liberty lacks usable power models, report the comparable logic-only power and withhold whole-SoC power comparisons. [GitHub](https://github.com/The-OpenROAD-Project/OpenSTA/blob/master/doc/Examples.md?utm_source=chatgpt.com)
4. **Document one real timing fix.** Save an actual negative-slack report from the sweep. Record launch/capture pins, domain, corner, clock period, required and arrival times, and the cell-versus-route contribution. Make one justified change, such as registering a memory return or moving a macro to reduce a route-dominated path. Rerun at the **same period and corner** and record the before/after path, WNS/TNS, hold impact, congestion, area, and any added cycles. If the initial sweep yields no violation, tighten the clock until an actual failing stress run exists. Keep the release operating point separate from that stress experiment.

```bash
make physical VARIANT=ff-comb STAGE=route
make physical VARIANT=ff-reg STAGE=route
make physical VARIANT=macro-reg STAGE=route
make sweep MATRIX=openlane/soc/experiments.yaml
make power VARIANT=macro-reg WORKLOAD=dma-overlap
make gls STAGE=route VARIANT=macro-reg
make check-physical VARIANT=macro-reg PROFILE=release
```

**Exit gate:** At the declared release point, setup and hold WNS are nonnegative and TNS is zero for every qualified, published corner. SRAM timing arcs are active for each macro-corner claim. There are zero unexplained unconstrained endpoints, zero unresolved DRC and antenna violations, and a matching LVS result with explicit macro treatment. The routed design passes GLS. The timing case study includes real before/after reports under the same constraints. If only a typical macro library qualifies, publish macro timing as **typical-corner evidence** and keep the FF multi-corner results distinct. Failed sweep points stay in the CSV with their failure stage and reason.

## GitHub release and presentation

Keep `rtl/`, `firmware/`, `tb/`, `dv/`, `formal/`, `openlane/`, `toolchain/`, `scripts/`, and `docs/` in git. Commit pinned manifests, configuration, verification inputs, reports parsed into compact JSON/CSV, and curated images. Ignore `build/`, simulator outputs, tool caches, full wave dumps, OpenLane run directories, and local PDK copies. Attach a compact evidence bundle to `v2.0.0` with selected raw excerpts, full critical-path reports, the formal counterexample, report summaries, and `SHA256SUMS`. Include a routed GDS or netlist if the dependency licenses permit redistribution. Record the commit, design variant, run ID, source hashes, tool versions, and input configuration in every generated summary.

### Generate visuals from run artifacts

| Visual | Generation method |
|---|---|
| Routed layout and floorplan | Add `scripts/render_klayout.py` and a checked-in layer-properties file. Render final stream-out GDS in batch KLayout. Export the annotated macro outline, pins and PDN from actual DEF/ODB geometry via `scripts/render_floorplan.tcl`. Use the real die boundary and scale. |
| Protocol and DMA overlap | Add `docs/waves/{ahbl-apb,dma-overlap,cdc-reset}.gtkw` and `scripts/vcd_to_wavedrom.py`. Extract cycle windows from the passing VCD and render WaveDrom SVGs. Show CPU progress, DMA data movement, arbitration, waits, and IRQ. Keep the waveform preset and event-window command beside each figure. |
| Block and CDC diagrams | Add `docs/diagrams/{soc,cdc}.mmd`. Label clock domains, reset scope, the APB control path, streaming queues, and SRAM. Check named instances and signals against the elaborated hierarchy. Label these figures as architecture diagrams. |
| PPA charts | Have `docs/gen_physical_artifacts.py` consume validated PPA CSV/JSON. Show cell and macro area separately, setup and hold by corner, and workload cycles or energy at matched conditions. Mark failed or unsupported runs distinctly. |

Use `#FCFBF9` for main canvases, `#FAF8F5` for inset panels, `#56ab90` for accents, and dark charcoal for text. Use serif headings in exported figures and slides, with monospace signal and register labels. Keep KLayout’s layer distinctions legible. Use labels and shapes alongside color for pass/fail and for clock-domain boundaries.

### Make each reviewer’s first three minutes count

The README should open with a one-sentence description, a compact measured-results panel sourced from the release manifest, the architecture diagram, and three direct evidence links. Put setup, full methodology, and limitations below those links.

| Interviewer | First link | What they can verify |
|---|---|---|
| RTL design | `docs/spec/dma.md` | Register contract → `dma_engine.sv` and arbiter → captured firmware overlap waveform and throughput result. |
| Verification | `docs/verification/formal-bugs.md` | Failing trace → property and fix → proof, coverage matrix, and exact seeded replay command. |
| Physical design | `docs/physical/timing-closure.md` | Routed layout → raw before/after path reports → parsed corner table, macro qualification, and DRC/LVS/antenna evidence. |

Before tagging, run `make release-check` from a clean checkout. It should verify report provenance and hashes, rerun the required fast checks, confirm that published coverage and GLS match the release commit, scan tracked files for build junk, and validate the README’s evidence links. Then review each of the three paths on GitHub as a logged-out visitor. Publish `v2.0.0` once a reviewer can follow every headline claim to the exact RTL, test, or tool report that supports it.