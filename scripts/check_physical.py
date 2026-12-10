"""Run independent physical checks and report release eligibility."""

import argparse
from collections import Counter
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from xml.etree import ElementTree

from check_cdc_constraints import timing_environment, validate_reports
from compare_macro_drc import compare
from lvs_reference import assemble_reference
from phase6_physical import BUILD
from preflight import ROOT, linux_preflight, macro_views, required_file, sha256, sky130_root, tool
from run_gls import simulate
from run_openlane import SC, run_logged, sc_view


def drc_markers(report):
    text = report.read_text()
    pattern = r"violation type: ([^\n]+)\n\s*srcs: ([^\n]*)\n\s*bbox = .* on Layer (\S+)"
    markers = re.findall(pattern, text)
    if (text.strip() and not markers) or len(markers) != text.count("violation type:"):
        raise ValueError(f"unrecognized detailed-router DRC report {report}")
    return dict(Counter(f"{name} {layer}" for name, _, layer in markers))


def report_slack(path):
    text = required_file(path).read_text()
    matches = re.findall(r"(?m)^\s*(-?\d+\.\d+)\s+slack \((MET|VIOLATED)\)", text)
    if not matches:
        raise ValueError(f"missing constrained timing paths in {path}")
    return min(float(number) for number, _ in matches)



def classify_constraints(report, audit):
    checked = {
        group: set(re.findall(rf"(?m)^STATIC_ALLOW {group} (\S+)$", audit))
        for group in ("endpoints", "unclocked")
    }
    if len(checked["endpoints"]) != 12 or len(checked["unclocked"]) != 1:
        raise ValueError("expected twelve proven constant endpoints and one disabled macro clock")
    checked["inputs"] = {"rst_n", "uart_rst_n", "uart_rx"}
    categories = {
        "inputs": r"input ports? missing set_input_delay",
        "unclocked": r"unclocked register/latch pin[s]?",
        "endpoints": r"unconstrained endpoints?",
    }
    matched = set()
    observed = {}
    for group, pattern in categories.items():
        hits = re.findall(rf"(?m)^Warning: There (?:are|is) (\d+) {pattern}\.\n((?:  \S+\n)+)", report)
        names = set()
        for number, listing in hits:
            items = set(listing.split())
            if len(items) != int(number):
                raise ValueError(f"missing named endpoints for {group}")
            names |= items
        if names - checked[group]:
            raise ValueError(f"unexplained {group}: {sorted(names - checked[group])}")
        observed[group] = sorted(names)
        matched.update(re.findall(rf"(?m)^Warning: There (?:are|is) \d+ {pattern}\.$", report))
    warnings = set(re.findall(r"(?m)^Warning: .+$", report))
    if warnings - matched:
        raise ValueError(f"unexplained timing diagnostics: {sorted(warnings - matched)}")
    return {"unexplained": 0, "explained": observed, "static_driver_check": "static-timing.log"}

def environment(directory, config, macro, views):
    sky = sky130_root()
    kl = sky / "libs.tech/klayout"
    env = timing_environment({"CLOCK_PERIOD": config["system_period_ns"]}, directory, views)
    env.update(
        QT_QPA_PLATFORM="offscreen", SIGNOFF_BUILD=str(directory),
        UART_CLOCK_PERIOD=str(config["uart_period_ns"]), SRAM_CELL=macro,
        SKY130_LYT=str(required_file(kl / "tech/sky130A.lyt")),
        SKY130_LYP=str(required_file(kl / "tech/sky130A.lyp")),
        SKY130_MAP=str(required_file(kl / "tech/sky130A.map")),
        SKY130_SC_GDS=str(sc_view("gds", f"{SC}.gds")),
        SKY130_SC_CDL=str(sc_view("cdl", f"{SC}.cdl")),
        SKY130_SC_SPICE=str(sc_view("spice", f"{SC}.spice")),
        SRAM_GDS=str(views["gds"]), SRAM_SPICE=str(views["spice"]),
    )
    return env, kl


def inspect(directory):
    macro, views = macro_views()
    config = json.loads(required_file(directory / "configuration.json").read_text())
    env, kl = environment(directory, config, macro, views)
    gds = directory / "routed.gds"
    results = {}

    def check(name, work):
        try:
            confirmed = work()
            results[name] = dict(status="pass", evidence=confirmed)
        except (OSError, ValueError, subprocess.CalledProcessError, ElementTree.ParseError) as exc:
            results[name] = dict(status="fail", failure=str(exc))
        print(name, results[name], flush=True)

    def run(tag, command, local_env=env):
        run_logged(command, directory / f"{tag}.log", local_env)

    def routing():
        counts = drc_markers(required_file(directory / "drc.rpt"))
        if sum(counts.values()):
            raise ValueError(f"{sum(counts.values())} DRT markers: {counts}")
        return counts

    def timing():
        slack = {mode: report_slack(directory / f"{mode}.rpt") for mode in ("setup", "hold")}
        log = required_file(directory / "openroad.log").read_text()
        tns = list(map(float, re.findall(r"(?m)^tns\s+(?:max\s+|min\s+)?(-?\d+\.\d+)", log)))
        if len(tns) != 2:
            raise ValueError(f"expected setup and hold TNS, got {tns}, WNS {slack}")
        if min(slack.values()) < 0 or any(tns):
            raise ValueError(f"TT/nom violations, WNS {slack}, TNS {tns}")
        return {"wns_by_sense_ns": slack, "tns_setup_hold_ns": tns}

    def constraint_coverage():
        report = required_file(directory / "constraint-coverage.rpt").read_text()
        run("static-timing", [tool("openroad"), "-no_init", "-exit", "scripts/check_static_timing.tcl"])
        audit = required_file(directory / "static-timing.log").read_text()
        return classify_constraints(report, audit)

    def cdc():
        log = directory / "cdc-sta.log"
        run("cdc-sta", [tool("openroad"), "-no_init", "-exit", "scripts/audit_cdc_sta.tcl"],
            {**env, "CDC_READ_DB": str(required_file(directory / "routed.odb"))})
        validate_reports(log, directory / "active.sdc", routed=True)
        return "cdc-summary.json"

    def antenna():
        report = required_file(directory / "openroad.log").read_text()
        final = report.split("FINAL_ANTENNA_CHECK", 1)
        values = re.findall(r"Found (\d+) (?:net|pin) violations", final[-1]) if len(final) == 2 else []
        if not values or any(int(value) for value in values):
            raise ValueError(f"OpenROAD antenna results (net/pin): {values}")
        return values

    def stream():
        run("streamout", [tool("klayout"), "-b", "-r", "scripts/streamout_phase6.py"])
        return sha256(required_file(gds))

    def layout():
        required_file(gds)
        run("layout", [tool("klayout"), "-b", "-r", "scripts/render_klayout.py"])
        return sha256(required_file(directory / "routed-layout.svg"))

    def supply_isolation():
        required_file(gds)
        run("gds-supply-isolation", [tool("klayout"), "-b", "-r",
                                     "scripts/check_gds_supply_isolation.py"])
        return "Distinct VDD and VSS networks on streamed li1 through met5"

    def geometry():
        required_file(gds)
        deck = required_file(kl / "drc/sky130A.lydrc")
        report = directory / "deck-drc.lyrdb"
        run("deck-drc", [tool("klayout"), "-b", "-r", deck, "-rd", f"input={gds}",
                         "-rd", f"report={report}"])
        count = len(ElementTree.parse(report).findall("./items/item"))
        if count:
            macro_report = directory / "macro-only-drc.lyrdb"
            run("macro-only-drc", [tool("klayout"), "-b", "-r", deck,
                                   "-rd", f"input={views['gds']}", "-rd", f"report={macro_report}"])
            distribution = compare(report, required_file(macro_report))
            (directory / "drc-origin.json").write_text(json.dumps(distribution, indent=2) + "\n")
            raise ValueError(f"{count} geometry markers, including "
                             f"{distribution['identical_hierarchical_markers']} reproduced in the locked SRAM GDS "
                             f"and {distribution['assembled_only_markers']} unique to the assembly")
        return {"markers": count, "deck_sha256": sha256(deck), "scope": "BEOL and off-grid, includes SRAM GDS"}

    def lvs_reference():
        required_file(gds)
        run("export", [tool("openroad"), "-no_init", "-exit", "scripts/export_phase6.tcl"])
        return sha256(required_file(directory / "schematic-top.cdl"))

    def lvs():
        required_file(gds)
        reference = directory / "schematic-netgen.spice"
        assemble_reference(required_file(directory / "schematic-top.spice"),
                           Path(env["SKY130_SC_SPICE"]), views["spice"], reference)
        sky = sky130_root()
        rcfile = required_file(sky / "libs.tech/magic/sky130A.magicrc")
        setup = required_file(sky / "libs.tech/netgen/sky130A_setup.tcl")
        work = directory / "magic-lvs"
        work.mkdir(exist_ok=True)
        extracted = work / "extracted.spice"
        extracted.unlink(missing_ok=True)
        run_logged([tool("magic"), "-dnull", "-noconsole", "-rcfile", rcfile,
                    ROOT / "scripts/extract_phase6_lvs.tcl"],
                   directory / "magic-extraction.log", {**env, "PHASE6_GDS": str(gds)}, cwd=work)
        required_file(extracted)
        report = directory / "netgen-lvs.rpt"
        report.unlink(missing_ok=True)
        run("netgen", [tool("netgen"), "-batch", "lvs", f"{extracted} soc_top",
                       f"{reference} soc_top", setup, report])
        text = required_file(report).read_text()
        final = re.findall(r"(?m)^Final result:\s*(.*)$", text)
        top = re.search(r"(?im)^Circuit 1: soc_top\s*\|Circuit 2: soc_top\s*$", text)
        if not top or len(final) != 1 or not re.fullmatch(
                r"(?:Circuits|Netlists) match (?:uniquely|with \d+ symmetries)\.", final[0].strip()):
            raise ValueError(f"Netgen exit 0, soc_top signoff result {final}. See netgen-lvs.rpt")
        return {"scope": "Magic full GDS extraction against transistor-level HD and SRAM SPICE",
                "reference_sha256": sha256(reference), "setup_sha256": sha256(setup),
                "tool_exit_codes": {"magic": 0, "netgen": 0}}

    def klayout_lvs():
        required_file(gds)
        deck = required_file(kl / "lvs/sky130.lvs")
        reference = directory / "schematic.cdl"
        assemble_reference(required_file(directory / "schematic-top.cdl"),
                           Path(env["SKY130_SC_CDL"]), views["spice"], reference)
        run("lvs", [tool("klayout"), "-b", "-r", deck, "-rd", f"input={gds}",
                    "-rd", f"schematic={reference}", "-rd", "schematic_simplify=true",
                    "-rd", "top_lvl_pins=true", "-rd", "lvs_sub=VSS",
                    "-rd", f"report={directory / 'lvs.lvsdb'}",
                    "-rd", f"target_netlist={directory / 'klayout-extracted.cir'}",
                    "-rd", "thr=4"])
        if "Congratulations! Netlists match." not in required_file(directory / "lvs.log").read_text():
            raise ValueError("Sky130 LVS deck did not report a match. See lvs.log")
        run("lvs-top", [tool("klayout"), "-b", "-r", "scripts/check_lvs_top.py"])
        return {"scope": "hierarchical GDS versus CDL with Sky130 HD devices and locked SRAM SPICE",
                "reference_sha256": sha256(reference), "deck_sha256": sha256(deck)}

    def gls(zero):
        netlist = required_file(directory / "routed.v")
        output = directory / ("gls-zero-delay" if zero else "gls-1ps")
        simulate("route", views, zero_delay=zero, routed_netlist=netlist, output=output,
                 periods_ns=(config["system_period_ns"], config["uart_period_ns"]))
        return f"{output.name}/soc-smoke.vcd"

    for name, work in (("router_drc", routing), ("timing_tt_nominal", timing),
                       ("constraint_coverage", constraint_coverage), ("cdc", cdc), ("antenna", antenna),
                       ("streamout", stream), ("layout_image", layout),
                       ("gds_supply_isolation", supply_isolation), ("deck_drc", geometry),
                       ("lvs_reference", lvs_reference), ("lvs", lvs),
                       ("postroute_gls_1ps", lambda: gls(False)), ("postroute_gls_zero_delay", lambda: gls(True))):
        check(name, work)
    report = {
        "git_commit": subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
        "github_run_id": os.environ.get("GITHUB_RUN_ID"),
        "implementation": config,
        "macro_corner": "TT 1.8 V 25 C / nominal RC only",
        "checks": results,
        "qualified": all(r["status"] == "pass" for r in results.values()),
    }
    check("klayout_lvs", klayout_lvs)
    report["checks"] = {name: result for name, result in results.items() if name != "klayout_lvs"}
    report["diagnostics"] = {"klayout_lvs": results["klayout_lvs"]}
    (directory / "signoff.json").write_text(json.dumps(report, indent=2) + "\n")
    return 0 if report["qualified"] else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", type=Path, default=BUILD)
    args = parser.parse_args()
    try:
        linux_preflight()
        return inspect(args.build.resolve())
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"FAIL physical checks: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
