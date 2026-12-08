#!/usr/bin/env python3
"""Map like-for-like Phase 2 variants and qualify the macro SoC floorplan."""
import argparse
from collections import Counter
import json
import os
import re
import subprocess
import sys

from preflight import ROOT, linux_preflight, macro_views, required_file, tool
from run_openlane import run_logged, sc_view, SC


def synthesize(config, variant, build, macro_name, views, *, dma=None, rom=None):
    rtl = [(ROOT / "openlane/soc" / name.removeprefix("dir::")).resolve()
           for name in config["VERILOG_FILES"]]
    baseline_rom = ROOT / "build/firmware/boot_rom.v"
    rtl = [required_file(rom if rom is not None and path == baseline_rom else path) for path in rtl]
    dma_param = "" if dma is None else f" -chparam ENABLE_DMA {dma}"
    liberty = sc_view("lib", f"{SC}__tt_025C_1v80.lib")
    commands = [f'read_liberty -lib "{liberty}"']
    if views:
        commands.append(f'read_liberty -lib "{views["liberty_tt"]}"')
    commands.extend([
        "read_verilog " + " ".join(f'"{path}"' for path in rtl),
        f"hierarchy -check -top soc_top -chparam MEM_IMPL {variant['mem_impl']}{dma_param}",
        "synth -top soc_top -flatten -noabc",
        f'dfflibmap -liberty "{liberty}"',
        f'abc -liberty "{liberty}"',
        "delete t:$scopeinfo",
        f"hilomap -singleton -hicell {SC}__conb_1 HI -locell {SC}__conb_1 LO",
        "clean",
        "check -assert",
        f'tee -o {build.relative_to(ROOT)}/stats.json stat -json -liberty "{liberty}"',
        f'write_json "{build / "mapped.json"}"',
        f'write_verilog -noattr "{build / "soc_top.v"}"',
    ])
    recipe = build / "synth.ys"
    recipe.write_text("\n".join(commands) + "\n")
    run_logged([tool("yosys"), "-Q", "-T", "-s", recipe], build / "synth.log")
    top = json.loads((build / "mapped.json").read_text())["modules"]["soc_top"]
    counts = Counter(cell["type"] for cell in top["cells"].values())
    unknown = set(counts) - {macro_name} - {name for name in counts if name.startswith(f"{SC}__")}
    if unknown or counts.get(macro_name, 0) != (1 if views else 0):
        raise ValueError(f"unexpected mapped cells: {unknown}, macro count {counts.get(macro_name, 0)}")

    storage_bits = {
        bit
        for name, net in top["netnames"].items()
        if re.search(r"u_sram\.g_ff\.u_mem\.mem\[\d+\]$", name)
        for bit in net["bits"]
    }
    mapped_ff_outputs = {
        bit
        for cell in top["cells"].values()
        if re.search(r"__s?(?:df|edf)", cell["type"])
        for name, bits in cell["connections"].items()
        if cell["port_directions"][name] == "output"
        for bit in bits
    }
    storage_count = len(storage_bits & mapped_ff_outputs)
    if storage_count != (0 if views else 8192):
        raise ValueError(f"mapped SRAM storage has {storage_count} FF bits")
    stats = json.loads((build / "stats.json").read_text())["design"]
    output = {
        "mapped_storage_ffs": storage_count,
        "mapped_standard_cells": sum(counts.values()) - counts.get(macro_name, 0),
        "mapped_standard_cell_area_um2": stats["area"],
        "mapped_sram_macros": counts.get(macro_name, 0),
    }
    (build / "metrics.json").write_text(json.dumps(output, indent=2) + "\n")
    print("METRIC " + " ".join(f"{key}={val}" for key, val in output.items()))


def floorplan(config, variant, build, macro_name, views):
    env = {
        **os.environ,
        "SKY130_TECH_LEF": str(sc_view("techlef", f"{SC}__nom.tlef")),
        "SKY130_SC_LEF": str(sc_view("lef", f"{SC}.lef")),
        "SKY130_SC_LIB": str(sc_view("lib", f"{SC}__tt_025C_1v80.lib")),
        "SRAM_LIB": str(views["liberty_tt"]),
        "SRAM_LEF": str(views["lef"]),
        "SRAM_CELL": macro_name,
        "MAPPED_VERILOG": str(build / "soc_top.v"),
        "FLOORPLAN_DIR": str(build),
        "CLOCK_PERIOD": str(config["CLOCK_PERIOD"]),
        **{key: " ".join(map(str, variant[field])) for key, field in (
            ("DIE_AREA", "die_area_um"), ("CORE_AREA", "core_area_um"),
            ("MACRO_LOCATION", "macro_location_um"))},
    }
    run_logged([tool("openroad"), "-no_init", "-exit", "scripts/phase2_floorplan.tcl"],
               build / "floorplan.log", env)
    required_file(build / "floorplan.odb")
    required_file(build / "floorplan.def")
    # The small companion design connects and places every macro signal
    # while the full SoC floorplan keeps its standard cells unplaced.
    (ROOT / "build/macro").mkdir(parents=True, exist_ok=True)
    pin_log = build / "macro-pin-access.log"
    run_logged([tool("openroad"), "-no_init", "-exit", "scripts/macro_floorplan.tcl"], pin_log, env)
    if not re.search(r"(?m)^#macroNoAp\s*=\s*0\s*$", pin_log.read_text()):
        raise ValueError("macro pin-access analysis did not report zero inaccessible pins")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("variant", choices=("ff-comb", "ff-reg", "macro-reg"))
    parser.add_argument("stage", choices=("synth", "floorplan"))
    args = parser.parse_args()
    try:
        linux_preflight()
        config = json.loads((ROOT / "openlane/soc/config.json").read_text())
        variant = json.loads((ROOT / f"openlane/soc/variants/{args.variant}.json").read_text())
        macro_name, views = macro_views() if args.variant == "macro-reg" else ("", {})
        if args.stage == "floorplan" and not views:
            raise ValueError("Phase 2 floorplan qualification targets macro-reg")
        build = ROOT / "build/phase2" / args.variant
        build.mkdir(parents=True, exist_ok=True)
        synthesize(config, variant, build, macro_name, views)
        if args.stage == "floorplan":
            floorplan(config, variant, build, macro_name, views)
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as exc:
        print(f"FAIL {args.variant}/{args.stage}: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
