"""Run seeded directed tests and validate the required functional bins."""

import argparse
from collections import defaultdict
import itertools
import json
import os
from pathlib import Path
import subprocess
import sys
from xml.etree.ElementTree import Element, SubElement, ElementTree

from preflight import ROOT, tool


OUT = ROOT / "build/phase5/coverage"
REQUIREMENTS = {
    "dma": set(itertools.product(range(3), range(2), range(2), range(2))),
    "memory": {(mode, size, 1 if mode == 0 else 2, write)
               for mode, size, write in itertools.product(range(3), range(3), range(2))},
    "uart": {(mode, queue, error) for mode, queue, error in
             itertools.product(range(3), range(3), range(4)) if mode or not error & 1},
    "reset": set(itertools.product(range(2), range(3))),
}


def command(argv, cwd):
    return subprocess.run(argv, cwd=cwd, text=True, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT)


def collect(seeds, local):
    OUT.mkdir(parents=True, exist_ok=True)
    hits = defaultdict(set)
    suite = Element("testsuite", name="phase5-directed-coverage")
    errors = 0
    run_count = 0

    def run(name, argv, cwd=ROOT, seed=None):
        nonlocal errors, run_count
        argv = list(map(str, argv))
        result = command(argv, cwd)
        (OUT / f"{name}.log").write_text(result.stdout)
        test = SubElement(suite, "testcase", name=name)
        properties = SubElement(test, "properties")
        SubElement(properties, "property", name="command", value=subprocess.list2cmdline(argv))
        SubElement(properties, "property", name="directory", value=str(cwd))
        if seed is not None:
            SubElement(properties, "property", name="seed", value=str(seed))
        run_count += 1
        if result.returncode:
            errors += 1
            SubElement(test, "failure", message=f"exit {result.returncode}").text = result.stdout[-2500:]
        else:
            for line in result.stdout.splitlines():
                if line.startswith("COV "):
                    _, group, *values = line.split()
                    hits[group].add(tuple(map(int, values)))
        print(f"{name} exit={result.returncode}", flush=True)
        return result.returncode

    simulator = command([tool("iverilog"), "-V"], ROOT)
    (OUT / "simulator.log").write_text(simulator.stdout)
    executable = OUT / "dma-matrix"
    if not run("compile-dma", [tool("iverilog"), "-g2012", "-s", "dma_matrix_tb", "-o", executable,
                               "tb/coverage/dma_matrix_tb.v", "rtl/dma/dma_engine.v"]):
        for seed in range(1, seeds + 1):
            run(f"dma-seed-{seed}", [tool("vvp"), executable, f"+seed={seed}"], seed=seed)
    if not run("compile-uart", ["make", "-C", "tb", "../build/tb/uart_cdc_tb"]):
        run("uart", [tool("vvp"), "./uart_cdc_tb", "+coverage"], ROOT / "build/tb")
    memories = ("ff-comb", "ff-reg") if local else ("ff-comb", "ff-reg", "macro-reg")
    for memory in memories:
        run(f"scoreboard-{memory}", ["make", "unit", "SUITE=sram", f"MEM={memory}"])
    run("reset-ownership", ["make", "e2e", "TEST=cdc-reset-dma",
                            f"MEM={'ff-reg' if local else 'macro-reg'}"])
    suite.set("tests", str(run_count))
    suite.set("failures", str(errors))
    ElementTree(suite).write(OUT / "junit.xml", encoding="utf-8", xml_declaration=True)
    results = {}
    for name, expected in REQUIREMENTS.items():
        observed = hits[name]
        results[name] = dict(hit=len(observed & expected), required=len(expected),
                             missing=sorted(expected - observed), unexpected=sorted(observed - expected))
        print(name, results[name])
    report = dict(git_commit=command(["git", "rev-parse", "HEAD"], ROOT).stdout.strip(),
                  github_run_id=os.environ.get("GITHUB_RUN_ID"), seeds=list(range(1, seeds+1)),
                  simulator=simulator.stdout.splitlines()[0], coverage=results,
                  exclusions={
                      "uart": "8N1 has no S_PARITY transition and cannot set a parity error",
                      "memory": "RTL completion latency is fixed at 1 for ff-comb or 2 for registered variants",
                  })
    (OUT / "coverage.json").write_text(json.dumps(report, indent=2) + "\n")
    return int(errors != 0 or any(r["missing"] or r["unexpected"] for r in results.values()))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seeds", type=int, default=8)
    parser.add_argument("--local", action="store_true", help="omit the macro, leaving its bins open")
    args = parser.parse_args()
    if not 1 <= args.seeds <= 64:
        parser.error("seed count must be 1–64")
    return collect(args.seeds, args.local)


if __name__ == "__main__":
    sys.exit(main())
