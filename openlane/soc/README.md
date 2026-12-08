# SoC implementation checks

## Linux reference flow

Use an x86-64 Linux host or VM with Nix and the locked OpenLane 2.3.10 flake. The upstream flake locks the EDA dependencies. Install the Sky130A PDK revision recorded in `toolchain/versions.lock` and set `PDK_ROOT` to its parent. The configuration uses the Classic flow, a 20 ns clock constraint, and the Sky130 HD standard-cell library.

```sh
nix develop github:chipfoundry/openlane2/b89f7866fd3d19da470220baf89d0e7804962941
make preflight PROFILE=physical-linux
make synth VARIANT=ff-comb
make physical VARIANT=macro-reg STAGE=floorplan
```

The lock also records Nix package attributes for the bare-metal RISC-V compiler, simulators and Z3. The listed package revisions are the proposed Linux baseline for those tools.

The Linux preflight checks the platform, OpenLane version and required flow executables. Host diagnostics can use preinstalled EDA binaries through `YOSYS`, `OPENROAD`, `KLAYOUT` and `VERILATOR`. The Linux reference flow is a separate qualification gate.

## SRAM qualification

```sh
make preflight PROFILE=sky130-macro
make macro-floorplan
```

The cache must contain the exact Sky130A macro views recorded in `toolchain/sram.lock.json`. The check inspects the GDS and LEF footprint, checks pin interfaces, and tests the executable model with Verilator. Yosys derives a synthesis black box from the same model. The macro floorplan connects every signal port and checks the routed VDD and VSS grids, then runs the detailed router's pin-access analysis. Find the floorplan log, DEF and OpenDB database under `build/macro/`.

The cached macro Liberty covers the typical corner. The SRAM harness has a single macro, ideal test ports and its own floorplan. Its results establish initial integration feasibility. They cover model behavior and physical interfaces in that harness. Whole-SoC routing, macro internal DRC and LVS, and additional timing corners require separate runs.

See the [Phase 2 SRAM qualification](../../docs/physical/sram-integration.md) for the three variants and evidence scope.
