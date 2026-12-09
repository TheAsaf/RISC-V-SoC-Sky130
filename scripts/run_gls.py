"""Run the same external UART test on RTL and technology-mapped netlists."""

import argparse
import json
import re
import subprocess
import sys

from phase5_route import BUILD, ROOT
from preflight import linux_preflight, macro_views, required_file, tool
from run_openlane import SC, run_logged, sc_view


def icarus_macro_model(locked_model, directory):
    # Icarus needs the memory declared before its indexed use in $display.
    # Retain the locked OpenRAM behavior, including the delay parameters.
    source = locked_model.read_text()
    declaration = "reg [DATA_WIDTH-1:0]    mem [0:RAM_DEPTH-1];"
    anchor = "  reg [DATA_WIDTH-1:0]  dout0;"
    if source.count(declaration) != 1 or source.count(anchor) != 1:
        raise ValueError("unexpected layout in locked OpenRAM model")
    model = directory / locked_model.name
    model.write_text(source.replace(declaration + "\n", "").replace(
        anchor, declaration + "\n\n" + anchor))
    return model


def simulate(stage, views):
    output = BUILD / "gls_smoke" / f"gls-{stage}"
    output.mkdir(parents=True, exist_ok=True)
    sources = [ROOT / "tb/gls/soc_smoke_tb.v", icarus_macro_model(views["model"], output)]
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
        defines += ["-DFUNCTIONAL", "-DUNIT_DELAY=#0"]
        sources += [sc_view("verilog", "primitives.v"), sc_view("verilog", f"{SC}.v")]
        sources.append(BUILD / "gls_smoke" /
                       ("mapped/soc_top.v" if stage == "synth" else "route/routed.v"))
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
                print(line, end="")
        if process.wait() != 0:
            raise subprocess.CalledProcessError(process.returncode, process.args)
    if not re.search(r"(?m)^PASS signature UVPCR,", log_path.read_text()):
        raise ValueError(f"missing terminal firmware signature for stage {stage}")
    if stage != "rtl":
        print(f"PASS {stage}: zero-delay standard-cell GLS with functional OpenRAM model")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=("rtl", "synth", "route"))
    args = parser.parse_args()
    try:
        linux_preflight()
        _, views = macro_views()
        simulate(args.stage, views)
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"FAIL GLS {args.stage}: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
