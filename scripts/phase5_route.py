"""Reproduce global congestion and route one macro-reg qualification build."""

import argparse
from contextlib import redirect_stdout
import os
import json
import subprocess
import sys

from check_cdc_constraints import route_environment, timing_environment
from phase2_physical import synthesize
from preflight import ROOT, linux_preflight, macro_views, required_file, sha256, tool
from run_openlane import run_logged


BUILD = ROOT / "build/phase5/macro-reg"


def map_soc(config, variant, macro, views, app):
    directory = BUILD / app / "mapped"
    directory.mkdir(parents=True, exist_ok=True)
    rom_dir = ROOT / "build/firmware"
    if app != "uart_smoke":
        rom_dir /= app
    rom = required_file(rom_dir / "boot_rom.v")
    # Yosys already emits the complete transcript as a CI artifact.
    with open(os.devnull, "w") as quiet, redirect_stdout(quiet):
        synthesize(config, variant, directory, macro, views, rom=rom)
    print("PASS mapped macro-reg for Phase 5")
    return required_file(directory / "soc_top.v")


def route_soc(config, variant, macro, views, app, stage, netlist):
    directory = BUILD / app / stage
    directory.mkdir(parents=True, exist_ok=True)
    env = route_environment(timing_environment(config, directory, views), variant, macro, directory)
    env.update(MAPPED_VERILOG=str(netlist), ROUTE_STAGE=stage)
    (directory / "configuration.json").write_text(json.dumps({
        **variant,
        "app": app,
        "mapped_netlist_sha256": sha256(netlist),
        "placement_density": 0.50,
        "halo_um": 4,
        "routing_adjustment": 0.30,
        "signal_layers": "met1-met4",
        "clock_layers": "met3-met4",
    }, indent=2) + "\n")
    run_logged([tool("openroad"), "-no_init", "-exit", "scripts/route_macro_soc.tcl"],
               directory / "openroad.log", env)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=("baseline", "map", "route", "compare"))
    parser.add_argument("app", choices=("uart_smoke", "gls_smoke"))
    parser.add_argument("--reuse-map", action="store_true")
    args = parser.parse_args()
    try:
        linux_preflight()
        config = json.loads((ROOT / "openlane/soc/config.json").read_text())
        variant = json.loads((ROOT / "openlane/soc/variants/macro-reg.json").read_text())
        macro, views = macro_views()
        if args.stage == "map" or not args.reuse_map:
            netlist = map_soc(config, variant, macro, views, args.app)
        else:
            netlist = required_file(BUILD / args.app / "mapped/soc_top.v")
        if args.stage in ("baseline", "compare"):
            route_soc(config, variant, macro, views, args.app, "baseline", netlist)
        if args.stage in ("route", "compare"):
            overlay = json.loads((ROOT / "openlane/soc/variants/macro-reg-phase5.json").read_text())
            route_soc(config, {**variant, **overlay}, macro, views, args.app, "route", netlist)
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"FAIL macro-reg {args.stage}: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
