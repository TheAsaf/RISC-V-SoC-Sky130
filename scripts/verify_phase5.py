"""Run verification properties or reproduce the UART register counterexample."""

import argparse
import json
import os
import subprocess
import sys

from preflight import ROOT, tool

OUT = ROOT / "build/phase5/verification"
BASELINE = "7de97c73699fdbdb86e2729457f9f2758f9071a9"
CASES = {
    "uart_regs": ("rtl/uart_top.v", "uart_top", " -chparam CLKS_PER_BIT 4",
                  ("rtl/uart_tx.v", "rtl/uart_rx.v", "rtl/sync_fifo.v"), 58),
    "sync_fifo": ("rtl/sync_fifo.v", "sync_fifo", " -chparam DATA_WIDTH 2",
                  (), 24),
    "async_fifo": ("rtl/cdc/async_fifo_gray.v", "async_clocks", "",
                   ("rtl/cdc/cdc_sync.v", "formal/harness/async_clocks.v"), 68),
    "ahbl_arbiter": ("rtl/bus/ahbl_fabric.v", "ahbl_fabric", " -chparam ENABLE_DMA 1",
                     ("rtl/bus/ahbl_lanes.v",), 18),
    "apb": ("rtl/bus/ahbl_to_apb.v", "ahbl_to_apb", "", ("rtl/bus/ahbl_lanes.v",), 12),
    "dma": ("rtl/dma/dma_engine.v", "dma_engine", "", (), 24),
    "dma_progress": ("rtl/dma/dma_engine.v", "dma_engine", "", (), 16),
}


def logged(argv, directory, log):
    with (directory / log).open("w") as transcript:
        return subprocess.run(argv, cwd=directory, stdout=transcript,
                              stderr=subprocess.STDOUT, text=True).returncode


def replay():
    root = OUT / "replay"
    rtl = ("uart_top.v", "uart_tx.v", "uart_rx.v", "sync_fifo.v")
    bench = ROOT / "tb/unit/uart_collision_tb.v"
    failures = (
        "FAIL RX collision: simultaneous read lost the arriving byte",
        "FAIL W1C collision: clearing STATUS lost the new framing error",
    )
    passes = (
        "PASS RX collision: read old head and retained arrival",
        "PASS W1C collision: new framing error survives clear",
    )
    for kind in ("original", "current"):
        stage = root / kind
        stage.mkdir(parents=True, exist_ok=True)
        paths = [ROOT / "rtl" / p for p in rtl]
        if kind == "original":
            for p in rtl:
                (stage / p).write_bytes(subprocess.check_output(
                    ["git", "show", f"{BASELINE}:rtl/{p}"], cwd=ROOT))
            paths = [stage / p for p in rtl]
        compiled = logged([tool("iverilog"), "-g2012", "-s", "uart_collision_tb",
                           "-o", "replay", bench, *paths], stage, "compile.log")
        if compiled:
            raise ValueError(f"{kind} compile exit={compiled}. See {stage / 'compile.log'}")
        result = logged([tool("vvp"), "./replay", "+collision-vcd"], stage, "simulate.log")
        lines = (stage / "simulate.log").read_text().splitlines()
        expected = failures if kind == "original" else passes
        if result != (1 if kind == "original" else 0) or any(s not in lines for s in expected):
            raise ValueError(f"{kind} unexpected simulation exit={result}: {lines}")
        if not (stage / "uart-collisions.vcd").stat().st_size:
            raise ValueError("missing collision waveform")
        print(f"{kind} compile={compiled} simulation={result}")
        print(*expected, sep="\n")
    return 0


def configure(case, mode, original=False):
    source, top, params, deps, depth = CASES[case]
    directory = OUT / (case + ("-original" if original else ""))
    directory.mkdir(parents=True, exist_ok=True)
    checker = "dma" if case == "dma_progress" else case
    rtl = (ROOT / source).read_text()
    if original:
        rtl = subprocess.check_output(["git", "show", f"{BASELINE}:{source}"],
                                      cwd=ROOT, text=True)
    check = (ROOT / f"formal/harness/{checker}.vh").read_text()
    end = rtl.rindex("endmodule")
    (directory / "design.v").write_text(rtl[:end] + "\n" + check + "\n" + rtl[end:])
    paths = [str(ROOT / dep) for dep in deps]
    if original:
        for dep in deps:
            name = directory / dep.split("/")[-1]
            name.write_bytes(subprocess.check_output(["git", "show", f"{BASELINE}:{dep}"], cwd=ROOT))
        paths = [str(directory / dep.split("/")[-1]) for dep in deps]

    define = " -DPROGRESS" if case == "dma_progress" else ""
    names = " ".join(p.split("/")[-1] for p in paths)
    setup = (f"read_verilog -formal -sv{define} design.v {names}\n"
             f"hierarchy -check -top {top}{params}\nprep -top {top} -flatten\n")
    files = "\n".join(["design.v", *paths])
    engine = "abc pdr" if mode == "prove" else "smtbmc z3"
    config = (f"[options]\nmode {mode}\ndepth {depth}\ntimeout 180\n"
              f"multiclock {'on' if case == 'async_fifo' else 'off'}\n"
              f"[engines]\n{engine}\n[script]\n{setup}[files]\n{files}\n")
    recipe = directory / f"{mode}.sby"
    recipe.write_text(config)
    return directory, recipe, depth, setup.replace(names, " ".join(paths)) if names else setup


def formal(selected, syntax):
    results = []
    for case in selected:
        for mode in ("bmc", "cover") if case == "dma_progress" else ("prove", "cover"):
            directory, cfg, depth, setup = configure(case, mode)
            if syntax:
                result = logged([tool("yosys"), "-p", setup], directory, "elaborate.log")
                outcome = "ELABORATED" if result == 0 else "ERROR"
            else:
                result = logged([tool("sby"), "-f", cfg.name], directory, f"{mode}.log")
                status = directory / mode / "status"
                outcome = status.read_text().split()[0] if status.exists() else "ERROR"
            results.append(dict(case=case, mode=mode, depth=depth, result=outcome, exit=result))
            print(case, mode, depth, outcome, f"exit={result}", flush=True)
    (OUT / ("elaboration.json" if syntax else "formal.json")).write_text(
        json.dumps(results, indent=2) + "\n")
    return int(any(r["exit"] for r in results))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=("replay", "formal", "syntax", "formal-counterexample"))
    parser.add_argument("--case", choices=CASES, action="append")
    args = parser.parse_args()
    try:
        if args.stage == "replay":
            return replay()
        if args.stage == "formal-counterexample":
            directory, recipe, _, _ = configure("uart_regs", "bmc", original=True)
            result = logged([tool("sby"), "-f", recipe.name], directory, "bmc.log")
            status = directory / "bmc/status"
            trace = directory / "bmc/engine_0/trace.vcd"
            if result != 2 or not status.is_file() or status.read_text().split()[0] != "FAIL" or not trace.is_file():
                raise ValueError(f"expected a W1C assertion counterexample, exit={result}")
            print(f"original W1C assertion failed as expected, exit={result}, trace={trace}")
            return 0
        return formal(args.case or CASES, args.stage == "syntax")
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"FAIL verification: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
