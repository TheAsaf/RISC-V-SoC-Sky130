#!/usr/bin/env python3
"""Audit live CDC timing exceptions on the pinned, technology-mapped SoC."""
import argparse
import json
import os
import re
import subprocess
import sys

from phase2_physical import synthesize
from preflight import ROOT, linux_preflight, macro_views, required_file, sky130_root, tool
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


def route_environment(env, variant, macro, build):
    pdk = sky130_root()
    rules = required_file(pdk / "libs.tech/openlane/rules.openrcx.sky130A.nom.calibre")
    return {
        **env,
        "SRAM_CELL": macro,
        "FLOORPLAN_DIR": str(build),
        "CDC_RCX_RULES": str(rules),
        **{key: " ".join(map(str, variant[field])) for key, field in (
            ("DIE_AREA", "die_area_um"), ("CORE_AREA", "core_area_um"),
            ("MACRO_LOCATION", "macro_location_um"))},
    }


GRAY_CLOCKS = {
    "u_tx_fifo.wr_gray": ("clk", "uart_clk"),
    "u_tx_fifo.rd_gray": ("uart_clk", "clk"),
    "u_rx_fifo.wr_gray": ("uart_clk", "clk"),
    "u_rx_fifo.rd_gray": ("clk", "uart_clk"),
    "tx_sent_gray": ("uart_clk", "clk"),
}


def validate_reports(log, sdc, *, routed=False):
    report = log.read_text()
    active = sdc.read_text()
    if re.search(r"(?m)^\s*set_clock_groups\b", active):
        raise ValueError("broad clock-group exception would mask constrained CDC paths")
    summary = {"stage": "route" if routed else "synth", "gray": {}, "bundles": {}}
    for kind, count, records in (("GRAY", 20, summary["gray"]), ("BUNDLE", 4, summary["bundles"])):
        blocks = re.findall(rf"(?ms)^CDC_{kind}_BEGIN (\S+)[^\n]*\n(.*?)^CDC_{kind}_END ", report)
        if len(blocks) != count:
            raise ValueError(f"expected {count} {kind} timing reports, found {len(blocks)}")
        for name, block in blocks:
            if ("No paths found" in block or not re.search(r"\bmax_delay\b", block) or
                    not re.search(r"\bmin_delay\b", block)):
                raise ValueError(f"missing active max/min exception on {name}")
            if "slack (VIOLATED)" in block:
                raise ValueError(f"active CDC delay window violated on {name}")
            path_bounds = {}
            for delay, path in zip(("max", "min"), block.split("Startpoint:")[1:], strict=True):
                arrival = re.search(r"(?m)^\s*(-?\d+\.\d+)\s+data arrival time", path)
                slack = re.search(r"(?m)^\s*(-?\d+\.\d+)\s+slack", path)
                if arrival is None or slack is None:
                    raise ValueError(f"incomplete {delay} report for {name}")
                path_bounds[delay] = {"arrival_ns": float(arrival[1]), "slack_ns": float(slack[1])}
                if kind == "GRAY":
                    clocks = tuple(re.findall(r"clocked by (\w+)", path)[:2])
                    group = name.removeprefix("u_apb.u_uart.").split("[")[0]
                    if clocks != GRAY_CLOCKS[group]:
                        raise ValueError(f"wrong launch or capture clock on {name}: {clocks}")
            records[name] = path_bounds
    summary["gray_bus_arrival_windows_ns"] = {}
    for group in GRAY_CLOCKS:
        prefix = f"u_apb.u_uart.{group}["
        bits = [paths for name, paths in summary["gray"].items() if name.startswith(prefix)]
        if len(bits) != 4:
            raise ValueError(f"expected four active bits in {group}")
        low = min(bit["min"]["arrival_ns"] for bit in bits)
        high = max(bit["max"]["arrival_ns"] for bit in bits)
        first = re.search(rf"(?m)^CDC_GRAY_BEGIN {re.escape(prefix)}[^\n]+ budget_ns=(\d+(?:\.\d+)?)", report)
        if first is None or not 0 <= low <= high <= float(first[1]):
            raise ValueError(f"Gray arrivals exceed the common delay window on {group}")
        summary["gray_bus_arrival_windows_ns"][group] = {
            "earliest": low, "latest": high, "span_upper_bound": round(high - low, 4)
        }

    if report.count("PASS scalar first stage cut and second stage timed:") != 8:
        raise ValueError("expected eight timed scalar synchronizer second stages")
    if "PASS UART RX pad first stage cut and second stage timed" not in report:
        raise ValueError("missing RX pad synchronizer evidence")
    if "PASS negative control: a broad asynchronous clock group masked all 20 Gray paths" not in report:
        raise ValueError("missing STA masking negative control")
    if routed:
        placements = dict(re.findall(r"(?m)^CDC_PLACED (\S+) .* stage_spacing_um=([.0-9]+)$", report))
        if len(placements) != 29:
            raise ValueError(f"expected 29 physically placed and wired synchronizers, found {len(placements)}")
        summary["routing_scope"] = "synchronizer data nets on the placed SoC"
        summary["stage_spacing_um"] = {name: float(distance) for name, distance in placements.items()}
    (log.parent / "cdc-summary.json").write_text(json.dumps(summary, indent=2) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=("synth", "route"))
    parser.add_argument("variant", choices=("macro-reg",))
    args = parser.parse_args()
    try:
        linux_preflight()
        config = json.loads((ROOT / "openlane/soc/config.json").read_text())
        variant = json.loads((ROOT / f"openlane/soc/variants/{args.variant}.json").read_text())
        macro, views = macro_views()
        build = ROOT / "build/phase4" / args.variant / args.stage
        build.mkdir(parents=True, exist_ok=True)
        synthesize(config, variant, build, macro, views)
        env = timing_environment(config, build, views)
        routed = args.stage == "route"
        if routed:
            env = route_environment(env, variant, macro, build)
            run_logged([tool("openroad"), "-no_init", "-exit", "scripts/route_cdc.tcl"], build / "route.log", env)
            env["CDC_READ_DB"] = str(required_file(build / "routed.odb"))
            required_file(build / "routed.spef")
        log = build / "cdc-sta.log"
        run_logged([tool("openroad"), "-no_init", "-exit", "scripts/audit_cdc_sta.tcl"], log, env)
        validate_reports(log, required_file(build / "active.sdc"), routed=routed)
        print("PASS: pinned STA reports contain active min/max exceptions for every Gray bit and bundled-data class")
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as exc:
        print(f"FAIL CDC: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
