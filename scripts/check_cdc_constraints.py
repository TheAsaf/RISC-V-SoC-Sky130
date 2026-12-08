#!/usr/bin/env python3
"""Audit live CDC timing exceptions on the pinned, technology-mapped SoC."""
import argparse
import json
import os
import re
import subprocess
import sys

from phase2_physical import synthesize
from preflight import ROOT, linux_preflight, macro_views, required_file, tool
from run_openlane import SC, run_logged, sc_view


def timing_environment(config, build, views):
    return {
        **os.environ,
        "SKY130_TECH_LEF": str(sc_view("techlef", f"{SC}__nom.tlef")),
        "SKY130_SC_LEF": str(sc_view("lef", f"{SC}.lef")),
        "SKY130_SC_LIB": str(sc_view("lib", f"{SC}__tt_025C_1v80.lib")),
        "SRAM_LEF": str(views["lef"]),
        "SRAM_LIB": str(views["liberty_tt"]),
        "MAPPED_VERILOG": str(build / "soc_top.v"),
        "CLOCK_PERIOD": str(config["CLOCK_PERIOD"]),
        "CDC_OUT": str(build),
    }


def validate_reports(log, sdc):
    report = log.read_text()
    active = sdc.read_text()
    if re.search(r"(?m)^\s*set_clock_groups\b", active):
        raise ValueError("broad clock-group exception would mask constrained CDC paths")
    required = {"GRAY": 20, "BUNDLE": 4}
    for kind, count in required.items():
        blocks = re.findall(rf"(?ms)^CDC_{kind}_BEGIN [^\n]*\n(.*?)^CDC_{kind}_END ", report)
        if len(blocks) != count:
            raise ValueError(f"expected {count} {kind} timing reports, found {len(blocks)}")
        for block in blocks:
            if ("No paths found" in block or not re.search(r"\bmax_delay\b", block) or
                    not re.search(r"\bmin_delay\b", block)):
                raise ValueError(f"missing active max/min exception in {kind} timing report")
    if report.count("PASS scalar first stage cut and second stage timed:") != 8:
        raise ValueError("expected eight timed scalar synchronizer second stages")
    if "PASS UART RX pad first stage cut and second stage timed" not in report:
        raise ValueError("missing RX pad synchronizer evidence")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=("synth",))
    parser.add_argument("variant", choices=("macro-reg",))
    args = parser.parse_args()
    try:
        linux_preflight()
        config = json.loads((ROOT / "openlane/soc/config.json").read_text())
        variant = json.loads((ROOT / f"openlane/soc/variants/{args.variant}.json").read_text())
        macro, views = macro_views()
        build = ROOT / "build/phase4" / args.variant
        build.mkdir(parents=True, exist_ok=True)
        synthesize(config, variant, build, macro, views)
        env = timing_environment(config, build, views)
        log = build / "cdc-sta.log"
        run_logged([tool("openroad"), "-no_init", "-exit", "scripts/audit_cdc_sta.tcl"], log, env)
        validate_reports(log, required_file(build / "active.sdc"))
        print("PASS: pinned STA reports contain active min/max exceptions for every Gray bit and bundled-data class")
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as exc:
        print(f"FAIL CDC: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
