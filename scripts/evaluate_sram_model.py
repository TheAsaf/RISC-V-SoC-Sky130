"""Run the SoC scoreboard and cold boot with a replacement 256×32 model."""

import argparse
import os
from pathlib import Path
import subprocess

from preflight import ROOT, required_file, sha256, sky130_root, tool

SRAM22_REVISION = "de0a9a7cdabf941c807a5ab35864f80d97fccfea"


def with_sram22(checkout, rtl, output):
    revision = subprocess.check_output(["git", "-C", checkout, "rev-parse", "HEAD"], text=True).strip()
    if revision != SRAM22_REVISION:
        raise ValueError(f"expected SRAM22 revision {SRAM22_REVISION}, got {revision}")
    model = required_file(checkout / "sram22_256x32m4w8/sram22_256x32m4w8.v")
    wrapper = output / "sram_sky130.v"
    wrapper.write_text("""module sram_sky130 (
    input wire clk, rst_n, select_access, write_access,
    input wire [7:0] addr,
    input wire [3:0] wmask,
    input wire [31:0] wdata,
    output wire [31:0] rdata
);
    sram22_256x32m4w8 u_macro (
        .clk(clk), .rstb(rst_n), .ce(select_access), .we(write_access),
        .wmask(wmask), .addr(addr), .din(wdata), .dout(rdata)
    );
endmodule
""")
    adapter = output / "sram_ahbl.v"
    source = (rtl / "sram_ahbl.v").read_text()
    start = "sram_sky130 u_mem (\n            .clk(clk),"
    if source.count(start) != 1:
        raise ValueError("cannot locate the SRAM macro instance in the AHB adapter")
    adapter.write_text(source.replace(start, start + " .rst_n(rst_n),"))
    return model, [str(adapter), str(rtl / "sram_ff.v"), str(wrapper)]


def with_legacy_openram(rtl, output):
    model = required_file(sky130_root() / "libs.ref/sky130_sram_macros/verilog/sram_1rw1r_32_256_8_sky130.v")
    wrapper = output / "sram_sky130.v"
    text = (rtl / wrapper.name).read_text()
    original = "sky130_sram_1kbyte_1rw1r_32x256_8\n`ifdef SRAM_MACRO_SIM\n        #(.VERBOSE(0))\n`endif"
    if text.count(original) != 1:
        raise ValueError("expected the locked SRAM instance and simulation-only parameter in the wrapper")
    wrapper.write_text(text.replace(original, model.stem))
    return model, [str(rtl / "sram_ahbl.v"), str(rtl / "sram_ff.v"), str(wrapper)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--boot-rom", type=Path,
                        help="reuse an existing uart_smoke ROM and record its SHA-256")
    parser.add_argument("--dma-rom", type=Path, help="also run all DMA modes with a dma_smoke ROM")
    parser.add_argument("--sram22-checkout", type=Path,
                        help="use sram22_256x32m4w8 from the pinned upstream checkout")
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    if args.boot_rom is None:
        subprocess.run(["make", "firmware", "APP=uart_smoke"], cwd=ROOT, check=True)
    rom = required_file((args.boot_rom or ROOT / "build/firmware/boot_rom.v").resolve())
    rtl = ROOT / "rtl/mem"
    if args.sram22_checkout is None:
        model, rtl_sources = with_legacy_openram(rtl, output)
    else:
        model, rtl_sources = with_sram22(args.sram22_checkout.resolve(), rtl, output)
    env = {**os.environ, "VERILATOR": tool("verilator")}
    command = ["make", "-C", "tb", "-j", "2", "MEM=macro-reg", f"BUILD_DIR={output / 'tb'}",
               f"MODEL={model}", f"MEM_RTL={' '.join(rtl_sources)}"]
    with (output / "integration.log").open("w") as log:
        for filepath in (model, rom):
            print(f"{sha256(filepath)}  {filepath}", file=log, flush=True)
        code = subprocess.run([*command, "unit-sram", "cold-boot-uart", f"ROM={rom}"],
                              cwd=ROOT, env=env, stdout=log,
                              stderr=subprocess.STDOUT).returncode
        if code == 0 and args.dma_rom is not None:
            dma_rom = required_file(args.dma_rom.resolve())
            print(f"{sha256(dma_rom)}  {dma_rom}", file=log, flush=True)
            code = subprocess.run([*command, "dma-all-modes", f"ROM={dma_rom}"],
                                  cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT).returncode
    print(f"alternate SRAM integration exit={code}; see {output / 'integration.log'}")
    return code


if __name__ == "__main__":
    raise SystemExit(main())
