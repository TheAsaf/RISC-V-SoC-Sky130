"""Run the SoC scoreboard and cold boot with the PDK's other 256×32 model."""

import argparse
import os
from pathlib import Path
import subprocess

from preflight import ROOT, required_file, sha256, sky130_root, tool


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--boot-rom", type=Path,
                        help="reuse an existing uart_smoke ROM and record its SHA-256")
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    if args.boot_rom is None:
        subprocess.run(["make", "firmware", "APP=uart_smoke"], cwd=ROOT, check=True)
    rom = required_file((args.boot_rom or ROOT / "build/firmware/boot_rom.v").resolve())
    model = required_file(sky130_root() / "libs.ref/sky130_sram_macros/verilog/sram_1rw1r_32_256_8_sky130.v")
    rtl = ROOT / "rtl/mem"
    wrapper = output / "sram_sky130.v"
    text = (rtl / wrapper.name).read_text()
    original = "sky130_sram_1kbyte_1rw1r_32x256_8\n`ifdef SRAM_MACRO_SIM\n        #(.VERBOSE(0))\n`endif"
    if text.count(original) != 1:
        raise ValueError("expected the locked SRAM instance and simulation-only parameter in the wrapper")
    # The alternative model has the same signal ports but no VERBOSE parameter.
    wrapper.write_text(text.replace(original, model.stem))
    rtl_sources = [str(path) for path in sorted(rtl.glob("*.v")) if path.name != wrapper.name]
    env = {**os.environ, "VERILATOR": tool("verilator")}
    command = ["make", "-C", "tb", "-j", "2", "unit-sram", "cold-boot-uart", "MEM=macro-reg",
               f"BUILD_DIR={output / 'tb'}", f"MODEL={model}", f"ROM={rom}",
               f"MEM_RTL={' '.join([*rtl_sources, str(wrapper)])}"]
    with (output / "integration.log").open("w") as log:
        for filepath in (model, rom):
            print(f"{sha256(filepath)}  {filepath}", file=log, flush=True)
        code = subprocess.run(command, cwd=ROOT, env=env, stdout=log,
                              stderr=subprocess.STDOUT).returncode
    print(f"alternate SRAM integration exit={code}; see {output / 'integration.log'}")
    return code


if __name__ == "__main__":
    raise SystemExit(main())
