#!/usr/bin/env python3
"""Run Phase 0 synthesis and the SRAM physical smoke test."""

import argparse
import json
import os
import re
import subprocess
import sys

from preflight import ROOT, linux_preflight, macro_preflight, required_file, sha256, sky130_root, tool

RTL = [
    "rtl/picorv32.v", "rtl/sync_fifo.v", "rtl/uart_tx.v", "rtl/uart_rx.v",
    "rtl/uart_top.v", "rtl/soc_sram.v", "rtl/soc_bus.v", "rtl/soc_top.v",
    "build/firmware/boot_rom.v",
]
SC = "sky130_fd_sc_hd"


def sc_view(kind, name):
    return required_file(sky130_root() / "libs.ref" / SC / kind / name)


def run_logged(command, path, env=None, *, cwd=ROOT):
    with path.open("w") as log:
        process = subprocess.Popen(command, cwd=cwd, env=env, text=True,
                                   stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        assert process.stdout is not None
        with process.stdout:
            for line in process.stdout:
                log.write(line)
                print(line, end="")
        exit_code = process.wait()
    if exit_code != 0:
        raise subprocess.CalledProcessError(exit_code, command)


def synth():
    yosys = tool("yosys")
    liberty = sc_view("lib", f"{SC}__tt_025C_1v80.lib")
    build = ROOT / "build/legacy-ff"
    build.mkdir(parents=True, exist_ok=True)
    manifest = build / "run.json"
    manifest.unlink(missing_ok=True)
    (build / 'run-summary.json').unlink(missing_ok=True)
    script = build / "mapped.ys"
    script.write_text("\n".join([
        f'read_liberty -lib "{liberty}"',
        "read_verilog " + " ".join(RTL),
        "synth -top soc_top -flatten -noabc",
        f'dfflibmap -liberty "{liberty}"',
        f'abc -liberty "{liberty}"',
        "delete t:$scopeinfo",
        "clean -purge",
        "hierarchy -check -top soc_top",
        "check -assert",
        "stat -top soc_top",
        'write_verilog -noattr "build/legacy-ff/soc_top_synth.v"',
        'write_json "build/legacy-ff/mapped.json"',
    ]) + "\n")
    run_logged([yosys, "-Q", "-T", "-q", "-l", build / "synth.log", "-s", script],
               build / "synth-console.log")
    inputs = [ROOT / name for name in RTL]
    inputs += [ROOT / "scripts/run_openlane.py", ROOT / "scripts/audit_ff_baseline.ys", liberty]
    outputs = [build / name for name in ("mapped.json", "soc_top_synth.v", "memory.json", "synth.log")]
    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    version = subprocess.check_output([yosys, "-V"], text=True).strip()
    manifest.write_text(json.dumps({
        "run_id": f"legacy-ff-{sha256(build / 'mapped.json')[:16]}",
        "commit": commit,
        "variant": "legacy-ff",
        "stage": "synth",
        "yosys": version,
        "inputs": {str(path.relative_to(ROOT) if path.is_relative_to(ROOT) else path): sha256(path)
                   for path in inputs},
        "outputs": {path.name: sha256(path) for path in outputs},
    }, indent=2) + "\n")
    print("PASS: Yosys mapped and linked soc_top against Sky130 HD TT Liberty")


def macro_floorplan():
    openroad = tool("openroad")
    views = macro_preflight()
    build = ROOT / "build/macro"
    for name in ("floorplan.odb", "floorplan.def"):
        (build / name).unlink(missing_ok=True)
    env = {
        **os.environ,
        "SKY130_TECH_LEF": str(sc_view("techlef", f"{SC}__nom.tlef")),
        "SKY130_SC_LEF": str(sc_view("lef", f"{SC}.lef")),
        "SKY130_SC_LIB": str(sc_view("lib", f"{SC}__tt_025C_1v80.lib")),
        "SRAM_LEF": str(views["lef"]),
        "SRAM_LIB": str(views["liberty_tt"]),
    }
    run_logged([openroad, "-no_init", "-exit", "scripts/macro_floorplan.tcl"],
               build / "floorplan.log", env)
    required_file(build / "floorplan.odb")
    required_file(build / "floorplan.def")
    log = required_file(build / "floorplan.log").read_text()
    if not re.search(r"(?m)^#macroNoAp\s*=\s*0\s*$", log):
        raise ValueError("OpenROAD did not confirm zero macro pins without access points")


def linux_synth():
    linux_preflight()
    run_logged([tool("openlane"), "--pdk-root", sky130_root().parent, "--pdk", "sky130A",
                "--manual-pdk", "--run-tag", "phase0-linux-synth", "--to", "Yosys.Synthesis",
                "openlane/soc/config.json"], ROOT / "build/legacy-ff/linux-synth.log")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("synth", "macro-floorplan", "linux-synth"))
    parser.add_argument("variant", choices=("legacy-ff",))
    args = parser.parse_args()
    try:
        if args.action == "synth":
            synth()
        elif args.action == "macro-floorplan":
            macro_floorplan()
        else:
            (ROOT / "build/legacy-ff").mkdir(parents=True, exist_ok=True)
            linux_synth()
    except (KeyError, OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"FAIL [{args.action}]: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
