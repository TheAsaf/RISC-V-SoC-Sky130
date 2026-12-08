# Sky130 Phase 0 checks

The SoC combines upstream PicoRV32 with the project's RTL interconnect, behavioral SRAM and UART. The baseline uses Sky130A HD standard cells and the TT 1.8 V, 25 °C standard-cell Liberty.

```sh
make preflight PROFILE=rtl
make legacy-regression
make synth VARIANT=legacy-ff
make check-reports VARIANT=legacy-ff STAGE=synth
python3 docs/gen_physical_artifacts.py build/legacy-ff/run-summary.json
```

The directed regression uses the generated ROM from the linked firmware. The storage audit measures the inferred SRAM array independently of Sky130 technology mapping. The mapped netlist, input hashes, raw Yosys log and collected metrics are written to `build/legacy-ff/`. The installed Yosys can run this baseline diagnostic.

The [physical setup](../../openlane/soc/README.md) describes the pinned Linux reference flow and the separate one-macro floorplan. Macro model simulation, layout placement, pin access and PDN connectivity are early checks. SoC timing closure, routing, power, DRC and LVS require their own tool evidence.
