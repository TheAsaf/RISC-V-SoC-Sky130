"""Reroute a pinned Phase 6 checkpoint using actual antenna violations."""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess

from check_cdc_constraints import route_environment, timing_environment
from preflight import linux_preflight, macro_views, required_file, sha256, tool
from run_openlane import run_logged


def violating_pins(directory):
    grouped = required_file(directory / "openroad.log").read_text().split("FINAL_ANTENNA_CHECK")
    if len(grouped) != 2:
        raise ValueError(f"missing final routed antenna check in {directory}")
    counts = tuple(int(value) for value in re.findall(r"Found (\d+) (?:net|pin) violations", grouped[1]))
    targets = set()
    net, pin = None, None
    for line in required_file(directory / "antenna.rpt").read_text().splitlines():
        if line.startswith("Net: "):
            net, pin = line.split()[1], None
        elif line.startswith("  Pin: "):
            pin = line.split()[1]
        elif "(VIOLATED)" in line:
            if net is None or pin is None or "/" not in pin:
                raise ValueError(f"antenna marker without an instance pin in {directory}")
            targets.add((net, pin))
    if counts != (len({name for name, _ in targets}), len(targets)):
        raise ValueError(f"routed antenna counts disagree with pin evidence in {directory}")
    return sorted(targets)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", type=Path, required=True)
    parser.add_argument("--passes", type=int, default=3)
    parser.add_argument("--post-detailed", action="store_true",
                        help="repair directly from the detailed routes")
    args = parser.parse_args()
    linux_preflight()
    directory = args.build.resolve()
    previous = directory
    accepted = directory
    macro, views = macro_views()
    history = []
    for index in range(args.passes + 1):
        targets = violating_pins(previous)
        history.append({
            "checkpoint": previous.name, "nets": len({net for net, _ in targets}),
            "pins": len(targets), "targets": targets,
            "router_drc_bytes": required_file(previous / "drc.rpt").stat().st_size,
        })
        if not history[-1]["router_drc_bytes"] and (
                history[-1]["pins"] < min((r["pins"] for r in history[:-1] if not r["router_drc_bytes"]),
                                           default=float("inf"))):
            accepted = previous
        (directory / "antenna-repair.json").write_text(json.dumps(history, indent=2) + "\n")
        (directory / "implementation-directory.txt").write_text(str(accepted) + "\n")
        if index == args.passes or not targets:
            break
        prefix = "antenna-post-pass" if args.post_detailed else "antenna-pass"
        output = directory.parent / f"{prefix}-{index + 1}"
        output.mkdir()
        config = json.loads(required_file(previous / "configuration.json").read_text())
        target_file = output / "targets.tsv"
        target_file.write_text("".join(f"{net} {pin}\n" for net, pin in targets))
        prior_db = required_file(previous / ("routed.odb" if args.post_detailed else "global.odb"))
        env = route_environment(timing_environment({"CLOCK_PERIOD": config["system_period_ns"]},
                                                   output, views), config, macro, output)
        env.update(
            UART_CLOCK_PERIOD=str(config["uart_period_ns"]),
            DETAIL_ROUTE_END_ITER=str(config["detail_route_end_iter"]),
            ANTENNA_INPUT_DB=str(prior_db), ANTENNA_TARGETS=str(target_file),
            ANTENNA_PREFIX=f"ROUTE_REPAIR_{index + 1}_",
            ANTENNA_MARGIN_PERCENT=str(config["antenna_margin_percent"]),
        )
        (output / "configuration.json").write_text(json.dumps({
            **config, "antenna_checkpoint_pass": index + 1,
            "antenna_post_detailed": args.post_detailed, "source_odb_sha256": sha256(prior_db),
            "antenna_targets_sha256": sha256(target_file),
            "git_commit": subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
            "github_run_id": os.environ.get("GITHUB_RUN_ID"),
        }, indent=2) + "\n")
        route = "scripts/route_postdetailed_antenna.tcl" if args.post_detailed else "scripts/route_antenna_checkpoint.tcl"
        run_logged([tool("openroad"), "-no_init", "-exit", route],
                   output / "openroad.log", env)
        previous = output
    clear = not violating_pins(accepted) and (accepted / "drc.rpt").stat().st_size == 0
    print(f"{'PASS' if clear else 'FAIL'} routed antenna and router DRC at {accepted}", flush=True)
    return 0 if clear else 1


if __name__ == "__main__":
    raise SystemExit(main())
