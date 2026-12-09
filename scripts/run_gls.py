"""Run the same external UART test on RTL and technology-mapped netlists."""

import argparse
import json
import re
import subprocess
import sys

from phase5_route import BUILD, ROOT
from preflight import linux_preflight, macro_views, required_file, tool
from run_openlane import SC, run_logged, sc_view


def simulate(stage, views, *, zero_delay=False, routed_netlist=None, output=None,
             periods_ns=None):
    delay = "#0.001" if stage == "route" and not zero_delay else "#0"
    suffix = "-zero-delay" if stage == "route" and zero_delay else ""
    output = output or BUILD / "gls_smoke" / f"gls-{stage}{suffix}"
    output.mkdir(parents=True, exist_ok=True)
    sources = [ROOT / "tb/gls/soc_smoke_tb.v", views["model"]]
    defines = []
    if stage == "rtl":
        defines.append("-DGLS_RTL")
        config = json.loads((ROOT / "openlane/soc/config.json").read_text())
        for path in config["VERILOG_FILES"]:
            if path.endswith("/boot_rom.v"):
                sources.append(ROOT / "build/firmware/gls_smoke/boot_rom.v")
            else:
                sources.append((ROOT / "openlane/soc" / path.removeprefix("dir::")).resolve())
    else:
        # The PDK sequential UDPs need a nonzero update delay when the
        # inserted clock tree propagates a clock edge over several delta cycles.
        defines += ["-DFUNCTIONAL", f"-DUNIT_DELAY={delay}"]
        sources += [sc_view("verilog", "primitives.v"), sc_view("verilog", f"{SC}.v")]
        netlist = routed_netlist if stage == "route" else None
        sources.append(netlist or BUILD / "gls_smoke" /
                       ("mapped/soc_top.v" if stage == "synth" else "route/routed.v"))
    if periods_ns is not None:
        system_period, uart_period = periods_ns
        defines += [f"-Psoc_smoke_tb.SYSTEM_PERIOD_NS={system_period}",
                    f"-Psoc_smoke_tb.UART_PERIOD_NS={uart_period}"]
        print(f"GLS test clocks: system {system_period} ns, UART {uart_period} ns", flush=True)
    executable = output / "soc-smoke"
    run_logged([tool("iverilog"), "-g2012", "-s", "soc_smoke_tb", "-o", executable,
                *defines, *(required_file(path) for path in sources)], output / "compile.log")
    log_path = output / "simulate.log"
    with log_path.open("w") as log:
        process = subprocess.Popen([tool("vvp"), executable], cwd=output, stdout=subprocess.PIPE,
                                   stderr=subprocess.STDOUT, text=True)
        assert process.stdout is not None
        with process.stdout:
            for line in process.stdout:
                log.write(line)
                if not re.match(r"^\s*\d+ (?:Reading|Writing) ", line):
                    print(line, end="")
        if process.wait() != 0:
            raise subprocess.CalledProcessError(process.returncode, process.args)
    if not re.search(r"(?m)^PASS signature UVPCR,", log_path.read_text()):
        raise ValueError(f"missing terminal firmware signature for stage {stage}")
    if stage != "rtl":
        model = "zero-delay" if delay == "#0" else "1 ps sequential unit delay, no SDF"
        print(f"PASS {stage}: standard-cell GLS ({model}) with functional OpenRAM model")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=("rtl", "synth", "route"))
    parser.add_argument("--zero-delay", action="store_true",
                        help="diagnose delta-cycle behavior of the routed clock tree")
    args = parser.parse_args()
    if args.zero_delay and args.stage != "route":
        parser.error("--zero-delay is only needed for the route stage")
    try:
        linux_preflight()
        _, views = macro_views()
        simulate(args.stage, views, zero_delay=args.zero_delay)
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"FAIL GLS {args.stage}: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
