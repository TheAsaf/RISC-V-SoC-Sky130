# Physical signoff closure

The physical baseline is `02d8844e79178bc3cad7760c8d035f0c4d6580ea` at 40 ns system / 100 ns UART. The documentation baseline is `c796325077ce0c4a1e72f33c45e477928d1ebc93`. The source tree of the implementation files was verified against the tested commit before changing the flow. The baseline has zero detailed-router markers, TT nominal setup slack of +14.9854 ns, TT nominal hold slack of +0.0360 ns, zero TNS, and passing CDC and GLS. [Baseline CI](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414617) · [Baseline reports and exit codes](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414617/artifacts/16291873902)

The closure experiment uses the same memory interface, clock constraints, die, macro position, mapped design, and locked PDK. It supplies the complete reference for LVS and uses the detailed-route antenna report to place additional diodes before repeating global and detailed routing. [Closure CI at `f98406817e0f1426a60834e6e91870955ae62b40`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48376060205)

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

KLayout exit `0` records successful deck execution. The audited marker count determines DRC acceptance. Full macro FEOL or foundry signoff needs a qualified deck and matching views.

## LVS

The baseline OpenROAD export used `write_cdl -masters` to set the terminal order and wrote only `soc_top`, without the master definitions. This left KLayout to infer empty schematic cell interfaces. The closure flow assembles the top netlist, PDK standard-cell CDL and locked SRAM SPICE. It normalizes the optional CDL slash separator so the KLayout SPICE reader does not count it as a pin. The whole-layout comparison includes devices and the actual GDS hierarchy. A release result must also have a matching `soc_top` pair in the LVS cross-reference.

On a native replay of the baseline GDS, the complete reference made the tie discrepancy explicit. Extracted `conb_1` has three pins and no devices in its circuit. The simplified reference has four pins and two resistors. The extracted diode and tap circuits appear without matching reference circuits after simplification. The distributed cell CDL intentionally omits the tap diode device and describes the substrate/well connections in a comment. Binding the deck's substrate to the actual `VSS` rail removes the extra top substrate port and makes both `soc_top` interfaces nine pins. KLayout still exits `1` and marks `soc_top` as skipped because lower circuits do not match, including the SRAM. A passing run requires an extraction/reference pair that agrees on tie and tap connectivity, the actual antenna diode model, and a standalone-qualified SRAM or independently verified device-level macro model.

## Antenna

The baseline report identifies 15 violating nets and 16 gate pins after detailed routing. It includes a met2 side-area ratio of 1008.51 with a 400 limit at `_14947_/A2`. Global-route estimates missed those violations. The closure run verifies that each measured sink still belongs to its original net, adds a parallel diode near that sink, legalizes the cells and reroutes. It runs the antenna check on the resulting detailed-route geometry.

A native OpenROAD diagnostic on the baseline global ODB, with the exact 16 sinks protected, completed detailed routing with zero router DRC markers and none of the original 15 violating nets. It reported 43 different violating nets and 62 gate pins. The different router version and new metal geometry make it a diagnostic, with release conclusions taken from the pinned run.

## Release gate

DRC, LVS, antenna, extracted setup and hold, CDC and post-route GLS must all pass on the same implementation. The planned memory, utilization, frequency and synthesis-strategy PPA sweep remains gated on that build. [Target points and methodology](../upgrade-plan.md#phase-6--route-the-design-sweep-ppa-and-close-a-real-failing-path)
