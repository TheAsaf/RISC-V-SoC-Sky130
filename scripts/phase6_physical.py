"""Run the first macro-reg implementation at the release operating point."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys

from check_cdc_constraints import route_environment, timing_environment
from phase5_route import map_soc
from preflight import ROOT, linux_preflight, macro_views, required_file, sha256, tool
from run_openlane import run_logged

BUILD = ROOT / "build/phase6/macro-reg"



def replay(directory):
    config = json.loads(required_file(directory / "configuration.json").read_text())
    macro, views = macro_views()
    env = timing_environment({"CLOCK_PERIOD": config["system_period_ns"]}, directory, views)
    env = route_environment(env, config, macro, directory)
    env["UART_CLOCK_PERIOD"] = str(config["uart_period_ns"])
    required_file(directory / "routed.odb")
    run_logged([tool("openroad"), "-no_init", "-exit", "scripts/replay_phase6.tcl"],
               directory / "openroad.log", env)
    return 0

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--reuse-map", action="store_true")
    parser.add_argument("--checkpoint", type=Path,
                        help="replay timing and antenna reports on an existing routed checkpoint")
    args = parser.parse_args()
    try:
        linux_preflight()
        if args.checkpoint is not None:
            return replay(args.checkpoint.resolve())
        config = json.loads((ROOT / "openlane/soc/config.json").read_text())
        settings = ROOT / "openlane/soc/variants"
        variant = json.loads((settings / "macro-reg.json").read_text())
        variant.update(json.loads((settings / "macro-reg-phase5.json").read_text()))
        release = json.loads((settings / "macro-reg-phase6.json").read_text())
        config["CLOCK_PERIOD"] = release["system_period_ns"]
        macro, views = macro_views()
        if args.reuse_map:
            netlist = required_file(ROOT / "build/phase5/macro-reg/gls_smoke/mapped/soc_top.v")
        else:
            netlist = map_soc(config, variant, macro, views, "gls_smoke")
        BUILD.mkdir(parents=True, exist_ok=True)
        env = route_environment(timing_environment(config, BUILD, views), variant, macro, BUILD)
        env.update(
            PHASE6="1", ROUTE_STAGE="route", MAPPED_VERILOG=str(netlist),
            UART_CLOCK_PERIOD=str(release["uart_period_ns"]),
            PLACEMENT_DENSITY=str(release["placement_density"]),
            PLACEMENT_PADDING=str(release["cell_padding_sites"]),
            DETAIL_ROUTE_END_ITER=str(release["detail_route_end_iter"]),
            HOLD_MARGIN_NS=str(release["hold_margin_ns"]),
            ANTENNA_MARGIN_PERCENT=str(release["antenna_margin_percent"]),
        )
        antenna_targets = required_file(ROOT / release["antenna_targets"])
        env["ANTENNA_TARGETS"] = str(antenna_targets)
        (BUILD / "configuration.json").write_text(json.dumps({
            **variant, **release, "mapped_netlist_sha256": sha256(netlist),
            "antenna_targets_sha256": sha256(antenna_targets),
            "macro_views_sha256": {name: sha256(path) for name, path in views.items()},
            "git_commit": subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
            "github_run_id": os.environ.get("GITHUB_RUN_ID"),
        }, indent=2) + "\n")
        run_logged([tool("openroad"), "-no_init", "-exit", "scripts/route_macro_soc.tcl"],
                   BUILD / "openroad.log", env)
        if required_file(BUILD / "drc.rpt").stat().st_size:
            raise ValueError(f"detailed router reported violations in {BUILD / 'drc.rpt'}")
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"FAIL macro-reg release implementation: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
