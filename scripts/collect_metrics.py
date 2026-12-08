#!/usr/bin/env python3
"""Validate Phase 0 source artifacts and extract mapped synthesis metrics."""

import argparse
from collections import Counter
import json
import subprocess
import sys

from preflight import ROOT, required_file, sha256


def read_json(path):
    return json.loads(required_file(path).read_text())


def collect(variant, stage):
    build = ROOT / "build" / variant
    run = read_json(build / "run.json")
    expected = {"run_id", "commit", "variant", "stage", "yosys", "inputs", "outputs"}
    if run.keys() != expected:
        raise ValueError(f"unexpected run metadata keys: {run.keys() ^ expected}")
    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    if (run["commit"], run["variant"], run["stage"]) != (commit, variant, stage):
        raise ValueError("run commit, variant or stage differs from the requested checkout")
    outputs = {"mapped.json", "soc_top_synth.v", "memory.json", "synth.log"}
    if not run["inputs"] or run["outputs"].keys() != outputs:
        raise ValueError("recorded inputs or output manifest is incomplete")
    for base, files in ((ROOT, run["inputs"]), (build, run["outputs"])):
        for path, digest in files.items():
            source = required_file(base / path)
            if sha256(source) != digest:
                raise ValueError(f"source SHA-256 mismatch: {source}")
    if run["run_id"] != f"{variant}-{run['outputs']['mapped.json'][:16]}":
        raise ValueError("run ID does not match its mapped netlist")

    modules = read_json(build / "mapped.json")["modules"]
    mapped = Counter(cell["type"] for cell in modules["soc_top"]["cells"].values())
    unmapped = {
        name for name in mapped
        if not name.startswith("sky130_fd_sc_hd__")
        or not int(modules.get(name, {}).get("attributes", {}).get("blackbox", "0"), 2)
    }
    if not mapped or unmapped:
        raise ValueError(f"netlist is empty or has unlinked or unmapped cells: {sorted(unmapped)}")

    mem_modules = read_json(build / "memory.json")["modules"]
    memories = [
        cell["parameters"] for cell in mem_modules["soc_sram"]["cells"].values()
        if cell["type"] == "$mem_v2"
    ]
    if len(memories) != 1:
        raise ValueError("expected exactly one legacy SRAM storage array")
    width, depth = (int(memories[0][key], 2) for key in ("WIDTH", "SIZE"))
    if (width, depth) != (32, 256):
        raise ValueError(f"legacy SRAM geometry is {depth}×{width}, expected 256×32")
    return {
        **{key: run[key] for key in ("run_id", "commit", "variant", "stage", "yosys")},
        "storage_bits": width * depth,
        "mapped_cells": sum(mapped.values()),
        "mapped_cell_types": dict(sorted(mapped.items())),
        "unmapped_functional_cells": 0,
    }


def validate_summary(path, summary):
    supplied = read_json(path)
    if supplied.keys() != summary.keys():
        raise ValueError(f"unexpected metric keys: {supplied.keys() ^ summary.keys()}")
    if supplied != summary:
        raise ValueError("summary metrics or run identity differ from validated source artifacts")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("variant", choices=("legacy-ff",))
    parser.add_argument("stage", choices=("synth",))
    args = parser.parse_args()
    try:
        summary = collect(args.variant, args.stage)
        path = ROOT / "build" / args.variant / "run-summary.json"
        if path.exists():
            validate_summary(path, summary)
        path.write_text(json.dumps(summary, indent=2) + "\n")
        print(f"PASS: {summary['storage_bits']:,} storage bits; "
              f"{summary['mapped_cells']:,} Sky130 HD cells; 0 unmapped functional cells")
    except (KeyError, OSError, TypeError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"FAIL [check-reports]: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
