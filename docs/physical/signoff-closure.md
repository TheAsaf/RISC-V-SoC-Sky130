# Physical signoff closure

The physical baseline is `02d8844e79178bc3cad7760c8d035f0c4d6580ea` at 40 ns system / 100 ns UART. The documentation baseline is `c796325077ce0c4a1e72f33c45e477928d1ebc93`. The source tree of the implementation files was verified against the tested commit before changing the flow. The baseline has zero detailed-router markers, TT nominal setup slack of +14.9854 ns, TT nominal hold slack of +0.0360 ns, zero TNS, and passing CDC and GLS. [Baseline CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414617) · [Baseline reports and exit codes](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414617/artifacts/16291873902)

The closure experiment uses the same memory interface, clock constraints, die, macro position, mapped design, and locked PDK. It supplies the complete reference for LVS and uses the detailed-route antenna report to place additional diodes before repeating global and detailed routing. [Closure CI at `f98406817e0f1426a60834e6e91870955ae62b40`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48376060205) · [Raw implementation artifact](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48376060205/artifacts/16323978048)

## Pinned Linux closure candidate

Pinned Linux x86-64 CI tested `d972d129dc363824ff8fd0b8b74d9783056b60ae` and selected `phase6/antenna-post-pass-2`. All checks in the table use that implementation. The build uses OpenLane 2.3.10, OpenROAD `edf00dff`, Sky130A `0fe599b2`, a 950 × 850 µm die, a placement density setting of 0.46, and the SRAM origin at (115, 206) µm. The 40 ns system and 100 ns UART periods use extracted nominal RC and the SRAM TT 1.8 V / 25 °C Liberty. The LEF, GDS, Verilog and SPICE views are locked by hash. [Tested commit](https://github.com/TheAsaf/RISC-V-SoC-Sky130/commit/d972d129dc363824ff8fd0b8b74d9783056b60ae) · [CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48514479645) · [Raw reports and implementation](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48514479645/artifacts/16395300918) · [Configuration, hashes and exits](../results/phase6-closure-candidate.json)

| Check | Result on `antenna-post-pass-2` |
|---|---|
| Detailed-router DRC and antenna | **Pass.** Zero detailed-router markers, zero violating nets, zero violating pins. |
| Streamed supply isolation | **Pass.** Separate VDD and VSS networks across li1–met5. Both grids are connected, and the DEF has zero routed li1 wire segments. |
| Extracted setup and hold | **Pass.** +14.7606 ns setup and +0.1398 ns hold worst slack. Both TNS values are 0 ns at TT nominal RC. |
| CDC and constraint coverage | **Pass.** All 20 Gray-pointer paths are timed, the negative control masks those paths, and zero timing endpoints are unexplained. |
| Post-route GLS | **Pass.** Zero-delay and 1 ps sequential unit-delay runs with the locked macro model terminate with `UVPCR`, byte-exact DMA loopback, and four acknowledged IRQs. |
| Magic/Netgen LVS | **Pass.** `soc_top` matched uniquely with 17,389 devices, 17,208 nets and all nine pins on each side. Netgen also matched the SRAM with 88,365 devices and 19,017 nets per side after device merging. |
| Whole-GDS DRC | **Open.** 79,522 markers. The same deck reproduces all 79,522 in the standalone SRAM and reports zero assembly-only markers. |
| KLayout LVS cross-check | **Diagnostic failure.** The deck exits `1` and skips the top comparison after lower-cell mismatches in its CDL/SPICE interpretation. The Magic/Netgen result above is the completed top comparison. |

The before-and-after route check compared the earlier antenna-clean build and the selected corrected build. Restoring explicit met1–met4 limits removed the earlier 9,296 li1 routing segments, the `li.3` assembly marker, and the extracted supply merge. The original baseline had 15 violating antenna nets and 16 pins. The loaded checkpoint had 29 nets and 42 pins. The measured-target runs progressed through 19/24, 11/12, and 3/4 nets/pins. The two post-detailed passes inserted 36 and two diodes and reduced the counts to 1/1 and 0/0. [Earlier GDS and failure logs](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48383043663/artifacts/16335276399) · [Corrected routing, extracted netlists and GDS](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48514479645/artifacts/16395300918)

```text
preflight pipeline=0 command=0 tee=0
antenna-targeted pipeline=1 command=1 tee=0
antenna-post-detailed pipeline=0 command=0 tee=0
signoff pipeline=1 command=1 tee=0
nix pipeline=1 nix=1 tee=0
```

The targeted stage exit records the intermediate 3-net result. The post-detailed stage closes antenna. Magic and Netgen both exited `0`. The DRC deck executed successfully, and the marker-count assertion returns the final signoff failure. To replay the preserved implementation with the pinned tools, download the CI artifact into `closure-artifact`. The workflow records the exact route repair and selection commands. [Checkpoint replay workflow](../../.github/workflows/phase6-checkpoint.yml)

```sh
make check-physical VARIANT=macro-reg PROFILE=release \
  PHYSICAL_BUILD=closure-artifact/phase6/antenna-post-pass-2
```

## GDS design rules

The current `sky130A.lydrc` uses BEOL and off-grid checks. It reads local interconnect and met1 from drawing-purpose geometry on GDS layers 67 and 68 and explicitly excludes label data type 5 and cut data type 44 from those conductor layers. It reads mcon from 67/44 and licon from 66/44. The DEF stream-out map uses 67/20 for li1, 67/44 for mcon and 68/20 for met1. Standalone verification reads each delivered macro GDS directly, independently of the DEF map and the top-level placement.

The dominant rule, `m1.4`, requires 30 nm met1 enclosure of mcon. A bank marker at approximately (267.21, 297.75) µm reports conductor and cut edges 5 nm apart. The locked macro has 50,960 `m1.4` markers in its bank and 17,684 in its replica bit-cell array. The deck's 5 nm exception names specific cell hierarchies, and the affected OpenRAM hierarchies are outside that list. A matching exception would require evidence from the PDK or macro owner. The remaining markers include local-interconnect width and spacing, licon enclosure, and mcon coverage. The baseline assembly and the locked standalone macro yield the same 79,522 markers by cell, rule and geometry. The assembly contributed zero additional markers under that deck. [Baseline DRC origin and gate results](../results/phase6-candidate.json)

| Standalone macro from the locked Sky130A package | Port geometry | Layout markers |
|---|---|---:|
| `sky130_sram_1kbyte_1rw1r_32x256_8` | 256×32, four byte masks | 79,522 |
| `sram_1rw1r_32_256_8_sky130` | 256×32, four byte masks | 79,522 |
| `sky130_sram_1kbyte_1rw1r_8x1024_8` | 1,024×8 | 79,522 |
| `sky130_sram_2kbyte_1rw1r_32x512_8` | 512×32 | 154,466 |

The inventory screen used the unmodified pinned deck. The 256×32 candidate has identical signal pin names but a distinct footprint (376.48 × 446.235 µm) and supply names (`vdd` and `gnd`). Its installed GDS, LEF, functional model, SPICE and TT Liberty are available. Using the actual alternative Verilog in the existing test wrapper passed the byte-mask and reset scoreboard plus both cold-boot cases on Verilator 5.044. That experiment changes only the simulation instance name and removes the original model's debug parameter. The candidate remains ineligible for physical integration because its own GDS fails the standalone deck. A replacement needs all five views, documented supply geometry, and a clean standalone run on an applicable deck before remapping, route, or corner qualification.

```sh
python3 scripts/audit_sram_drc.py --output build/phase6/sram-audit
python3 scripts/evaluate_sram_model.py --output build/phase6/sram-audit/alternate-integration
```

Two additional public candidates were screened. The VLSIDA OpenRAM GDS at `965df150` has byte-identical LEF, Liberty and Verilog views. Its replacement GDS retained 79,522 deck markers both standalone and when streamed into the baseline DEF. UC Berkeley's `sram22_256x32m4w8` at `de0a9a7` has one read/write port, byte masks, reset and TT/SS/FF timing views. The SoC uses only one SRAM port. The evaluation adapter connected its active-high enables and actual reset and passed the same scoreboard and cold boot using the upstream model. Both the PDK OpenRAM replacement and SRAM22 also passed the firmware regression for all three DMA modes, IRQ acknowledgement and CPU/DMA overlap. Its GDS recorded **18,203 markers**, including **15,092 `li.1`** and **2,178 `m2.4`**, on the same deck. [VLSIDA source and rule update](https://github.com/VLSIDA/sky130_sram_macros/pull/2) · [SRAM22 pinned source and views](https://github.com/ucb-substrate/sram22_sky130_macros/tree/de0a9a7cdabf941c807a5ab35864f80d97fccfea/sram22_256x32m4w8) · [Raw-input hashes and marker counts](../results/sram-alternatives.json)

The legacy [OpenLane SRAM integration guide](https://openlane.readthedocs.io/en/2023.09.07/tutorials/openram.html#drcs-inside-sram-macros) describes separate process rules for optimized SRAM cells and limitations of the open decks. The tested deck shows the markers above, and those results remain open until an applicable qualified deck or a clean compatible view set is available.

```sh
python3 scripts/evaluate_sram_model.py --sram22-checkout path/to/pinned/sram22_sky130_macros \
  --output build/phase6/sram-audit/sram22-integration
```

KLayout exit `0` records successful deck execution. The audited marker count determines DRC acceptance. A separate native Magic `drc(full)` run still flags both macro sources. It reports 1,134,500 errors for the locked OpenRAM GDS and 866,103 for SRAM22. The decks have different rule sets and counting conventions. Full macro FEOL or foundry signoff needs a qualified deck and matching views.

## LVS

The baseline OpenROAD export used `write_cdl -masters` to set the terminal order and wrote only `soc_top`, without the master definitions. This left KLayout to infer empty schematic cell interfaces. The closure flow assembles the top netlist, PDK standard-cell CDL and locked SRAM SPICE. It normalizes the optional CDL slash separator so the KLayout SPICE reader does not count it as a pin. The whole-layout comparison includes devices and the actual GDS hierarchy. A release result must also have a matching `soc_top` pair in the LVS cross-reference.

On a native replay of the baseline GDS, the complete reference made the tie discrepancy explicit. Extracted `conb_1` has three pins and no devices in its circuit. The simplified reference has four pins and two resistors. The extracted diode and tap circuits appear without matching reference circuits after simplification. The distributed cell CDL intentionally omits the tap diode device and describes the substrate/well connections in a comment. Binding the deck's substrate to the actual `VSS` rail removes the extra top substrate port and makes both `soc_top` interfaces nine pins. KLayout still exits `1` and marks `soc_top` as skipped because lower circuits do not match, including the SRAM. The independent Magic/Netgen comparison reached the top and agreed on all nine pins. It reported two extra equivalent devices from flattened endcaps, because the OpenROAD CDL skipped filler-class instances. Exporting with `-include_fillers` put all 894 `decap_3` endcaps in the reference. The Sky130 HD SPICE view includes the actual antenna diode and the endcap devices. With the same extracted GDS and complete reference, Netgen compared **17,306 devices and 17,208 nets on each side** and reported **`Circuits match uniquely.`** for `soc_top`. This native diagnostic used Magic 8.3.623 and Netgen 1.5.316. The pinned replay uses the same extraction method and keeps KLayout's transistor-level comparison as a separate diagnostic. [Native Netgen report excerpt](evidence/lvs-baseline-netgen-excerpt.rpt)

## Antenna

The baseline report identifies 15 violating nets and 16 gate pins after detailed routing. It includes a met2 side-area ratio of 1008.51 with a 400 limit at `_14947_/A2`. Global-route estimates missed those violations. The closure run verifies that each measured sink still belongs to its original net, adds a parallel diode near that sink, legalizes the cells and reroutes. It runs the antenna check on the resulting detailed-route geometry.

The first pinned reroute passed router DRC, both GLS modes, CDC, setup at +15.3113 ns and hold at +0.1043 ns. It cleared all 16 original violating pins. It reported 29 violating net names and 42 pins after rerouting, including two of the original net names at different sinks. The layout deck still reported 79,522 SRAM markers. The KLayout comparison failed on that run. The raw stage exits were preflight 0, firmware 0, route 0, signoff 2 and SRAM audit 0. Every `tee` returned 0. [Pinned route and exit codes](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48376060205/artifacts/16323978048) · [Configuration, hashes and structured results](../results/phase6-targeted-candidate.json)

In the native OpenROAD diagnostic, the baseline global ODB was rerouted with the original 16 sinks protected. The route had zero router DRC markers and none of the original 15 violating nets. It reported 43 different violating nets and 62 pins. Two further passes placed diodes at the newly measured sinks and reduced the result first to 14 nets and 20 pins, then to 6 nets and 8 pins. A fourth pass removed the eight targets but introduced 15 other violating nets and 19 pins. Router DRC remained zero. These runs used a different router version. Applying OpenROAD's post-detailed-route antenna repair to the native 6-net checkpoint inserted 56 diodes and reached **0 net and 0 pin violations** with zero router DRC markers. After cleanup and fillers, the same route met setup at **+15.3008 ns** and hold at **+0.1393 ns**, with zero TNS. The pinned flow retains the strongest checkpoint across its measured-target passes and supports a subsequent post-detailed repair.

```sh
python3 scripts/phase6_physical.py
python3 scripts/close_antenna.py --build build/phase6/macro-reg
# Run independently on the selected routed checkpoint when further repair is needed.
# python3 scripts/close_antenna.py --build build/phase6/antenna-pass-3 --post-detailed
python3 scripts/check_physical.py --build "$(cat build/phase6/macro-reg/implementation-directory.txt)"
```

[Targeted checkpoint verification](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48380628818) · [Post-detailed checkpoint verification](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48383043663)

## Antenna-clean pinned Linux checkpoint

Pinned OpenROAD `edf00dff` at commit `019a861e6db7aa5bc269c3203be1e55c0fa44853` used the best checkpoint from run `48380628818`. Across the measured-target passes, the violating net/pin count fell from 29/42 to 24/29, 5/5, and 3/3. One post-detailed pass inserted 48 diodes and cleared the final three net and pin violations.

![Actual pinned closure GDS showing the upper-metal network and central SRAM](../images/phase6-pinned-antenna-clean-layout.png)

| Check on the same pinned physical build | Outcome |
|---|---|
| Detailed-router DRC and antenna | **Pass.** Zero router markers and zero violating nets and pins. |
| Setup and hold at 25/10 MHz, TT 1.8 V, 25 °C, nominal RC | **Pass.** Setup +14.7124 ns and hold +0.1383 ns. Both TNS values are zero. |
| CDC and constraint coverage | **Pass.** Routed CDC audit passed with zero unexplained endpoints. |
| Post-route GLS | **Pass.** Zero-delay and 1 ps sequential runs use the locked SRAM model. |
| Whole-GDS DRC | **Fail.** 79,522 markers reproduce in the standalone SRAM. A separate `soc_top` `li.3` marker lies near (62.82, 802.24) µm. |
| Whole-GDS LVS | **Fail.** Magic extraction reports eight root ports. Netgen exits `0` and reports a mismatch. KLayout exits `1` and extracts one `VDD\|VSS` port. |

The conductors stay separate in a GDS connectivity probe spanning met1 through met5. Including li1 and its contacts joins the rails. The VDD and VSS continuity checks validate each rail independently in the routing database. The first measured-target reroute omitted the legacy detailed-router layer arguments and created 9,387 li1 wire segments. The antenna-clean successor retained 9,296. The intact source checkpoint and the native antenna-clean route both have zero li1 wire segments. The assembly-only `li.3` marker touches a top-level li1 segment on net `_02757_`, routed at x = 62.730 µm. In a diagnostic copy loaded into KLayout, clearing only the top-level li1 conductor shapes separates the two rails again. The source and release-check GDS files retain the complete geometry. The repair restores explicit met1–met4 limits, rejects non-contact li1 routing in the written DEF, and checks streamed VDD/VSS isolation before claiming signoff. [Layer-limit repair CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48514479645) The raw exits are preflight `0`, antenna repair `0`, aggregate signoff `1`, and Nix `1`. All `tee` exits are `0`. [Commit](https://github.com/TheAsaf/RISC-V-SoC-Sky130/commit/019a861e6db7aa5bc269c3203be1e55c0fa44853) · [Pinned CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48383043663) · [Raw GDS, reports and exit logs](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48383043663/artifacts/16335276399) · [Configuration and hashes](../results/phase6-pinned-antenna-clean.json)

![Routed local-interconnect and the one top-level DRC edge pair](../images/phase6-li3-detail.png)

The red edges in the raw `li.3` marker are 155 nm apart. The green conductor is top-level routing carried on li1 in this checkpoint. [Tested commit `019a861`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/commit/019a861e6db7aa5bc269c3203be1e55c0fa44853) · [Pinned CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48383043663) · [Source GDS and KLayout marker database](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48383043663/artifacts/16335276399)

```sh
QT_QPA_PLATFORM=offscreen \
  SIGNOFF_BUILD="$PWD/closure-artifact/phase6/antenna-post-pass-1" \
  klayout -b -r scripts/render_li_marker.py
rsvg-convert -w 650 closure-artifact/phase6/antenna-post-pass-1/li3-detail.svg -o li3-detail.png
```

To repeat the supply-isolation check on the pinned failing GDS, use the locked KLayout binary with the download extracted into `closure-artifact`.

```sh
QT_QPA_PLATFORM=offscreen \
  SIGNOFF_BUILD="$PWD/closure-artifact/phase6/antenna-post-pass-1" \
  klayout -b -r scripts/check_gds_supply_isolation.py
```

## Antenna-clean native checkpoint

![Upper metals and SRAM outline from the actual antenna-clean native GDS](../images/phase6-native-antenna-clean-layout.png)

The native post-detailed repair used the routed descendants of the pinned baseline ODB. The image shows the filled GDS from the check below. The SHA-256 manifest identifies this GDS, its routed Verilog, the route database, SPEF, DEF and constraints. [Source checkpoint CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414617/artifacts/16291873902) · [Native configuration and hashes](../results/phase6-native-antenna-clean.json) · [Raw report excerpts](evidence/native-antenna-clean.rpt)

| Check on the same native physical build | Outcome |
|---|---|
| Router DRC and antenna | **Pass.** Zero router markers, zero violating nets and pins. Both supply grids are connected. |
| Extracted timing at 25/10 MHz, TT 1.8 V, 25 °C, nominal RC | **Pass.** Setup +15.3008 ns and hold +0.1393 ns. TNS is zero for both. |
| CDC and constraint coverage | **Pass.** Routed topology passed the CDC audit with zero unexplained timing endpoints. |
| Magic and Netgen LVS | **Pass.** Nine top terminals match, with 17,397 devices and 17,208 nets on each side. Netgen reports a unique `soc_top` match and exits `0`. |
| KLayout GDS design rules | **Fail.** 79,522 markers. The locked standalone macro reproduces every marker, and the assembly contributes zero additional markers under this deck. |
| Functional post-route GLS | The native compiler exits `4` on the unchanged model's debug reads of `mem` before its declaration. Moving that declaration earlier in a diagnostic copy gives passing zero-delay and 1 ps runs on the same routed Verilog. Both replay exits are `0`. The pinned reroute above passed both modes using the locked model. |

The aggregate unmodified native checker exited `1`. The native designation is retained because the follow-up uses a different OpenROAD build and the GLS diagnostic copy. Both pinned follow-ups preserve the locked model and run the full primary checks on their selected route. [Pinned targeted repair](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48380628818) · [Pinned post-detailed replay](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48383043663)

## Release gate

DRC, LVS, antenna, extracted setup and hold, CDC and post-route GLS must all pass on the same implementation. The planned memory, utilization, frequency and synthesis-strategy PPA sweep remains gated on that build. [Target points and methodology](../upgrade-plan.md#phase-6--route-the-design-sweep-ppa-and-close-a-real-failing-path)

Run the release gate in the pinned Linux environment from a clean checkout. Point it at the selected physical implementation and the full 64-seed coverage artifact for the exact release SHA. It checks the physical results, streamed GDS hash, GLS simulation logs, coverage, and local README links, then reruns lint, formal and the original RTL replay.

```sh
make release-check PHYSICAL_BUILD=path/to/selected-implementation \
  COVERAGE_REPORT=path/to/phase5/coverage/coverage.json
```
