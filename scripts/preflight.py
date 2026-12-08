#!/usr/bin/env python3
"""Verify the tools and inputs for a Phase 0 profile."""

import argparse
import hashlib
import json
import os
import platform
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
PIN_WIDTHS = {
    "clk0": 1, "csb0": 1, "web0": 1, "wmask0": 4, "addr0": 8,
    "din0": 32, "dout0": 32, "clk1": 1, "csb1": 1, "addr1": 8,
    "dout1": 32, "vccd1": 1, "vssd1": 1,
}
EXPECTED_PINS = {
    pin if width == 1 else f"{pin}[{bit}]"
    for pin, width in PIN_WIDTHS.items()
    for bit in range(width)
}


def tool(name):
    override = os.environ.get(name.upper().replace("-", "_"), name)
    path = shutil.which(override)
    if not path:
        raise ValueError(f"required executable missing: {override}")
    return path


def sky130_root():
    return Path(os.environ.get("PDK_ROOT", Path.home() / ".ciel")).resolve() / "sky130A"


def required_file(path):
    if not path.is_file():
        raise ValueError(f"required file missing: {path}")
    return path


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def macro_views():
    lock = json.loads((ROOT / "toolchain/sram.lock.json").read_text())
    views = {}
    for view, spec in lock["views"].items():
        path = required_file(sky130_root() / spec["path"])
        if sha256(path) != spec["sha256"]:
            raise ValueError(f"{view} SHA-256 mismatch: {path}")
        views[view] = path
    return lock["macro"], views


def macro_preflight():
    name, views = macro_views()
    lef = views["lef"].read_text()
    if not re.search(rf"(?m)^MACRO\s+{name}\s*$", lef):
        raise ValueError("expected SRAM cell missing from LEF")
    footprint = re.search(r"(?m)^\s+SIZE\s+(\S+)\s+BY\s+(\S+)\s*;", lef)
    if footprint is None or any(float(value) <= 0 for value in footprint.groups()):
        raise ValueError("invalid SRAM LEF footprint")
    subprocess.run(
        [tool("klayout"), "-b", "-r", ROOT / "scripts/check_macro_gds.rb",
         "-rd", f"gds={views['gds']}", "-rd", f"macro={name}",
         "-rd", f"lef_width={footprint[1]}", "-rd", f"lef_height={footprint[2]}"],
        check=True,
    )
    lef_pins = dict(re.findall(r"(?m)^\s*PIN\s+(\S+)\s*\n\s*DIRECTION\s+(\w+)", lef))
    model_directions = {
        pin: "INOUT" if pin in {"vccd1", "vssd1"} else "OUTPUT" if pin.startswith("dout") else "INPUT"
        for pin in EXPECTED_PINS
    }
    if lef_pins != model_directions:
        raise ValueError("LEF signal/power pin names or directions differ from the expected interface")
    for pin, use in (("vccd1", "POWER"), ("vssd1", "GROUND")):
        if not re.search(rf"PIN\s+{pin}\s+DIRECTION\s+INOUT\s*;\s*USE\s+{use}\b", lef):
            raise ValueError(f"incorrect LEF USE for {pin}")

    lib = views["liberty_tt"].read_text()
    if not re.search(rf"\bcell\s*\(\s*{name}\s*\)", lib):
        raise ValueError("macro cell missing from Liberty")
    for pattern in (r"nom_voltage\s*:\s*1\.8\s*;", r"nom_temperature\s*:\s*25\s*;",
                    r"pg_pin\s*\(\s*vccd1\s*\)", r"pg_pin\s*\(\s*vssd1\s*\)"):
        if not re.search(pattern, lib):
            raise ValueError(f"Liberty is missing required TT/supply metadata: {pattern}")
    lib_types = {
        kind: int(bits) for kind, bits in re.findall(
            r"\btype\s*\(\s*(\w+)\s*\)\s*\{[^{}]*?bit_width\s*:\s*(\d+)", lib
        )
    }
    lib_buses = {
        pin: (lib_types[kind], direction.upper())
        for pin, kind, direction in re.findall(
            r"\bbus\s*\(\s*(\w+)\s*\)\s*\{\s*bus_type\s*:\s*(\w+)\s*;\s*direction\s*:\s*(\w+)", lib
        )
    }
    lib_scalars = {
        pin: (1, direction.upper())
        for pin, direction in re.findall(
            r"\bpin\s*\(\s*(\w+)\s*\)\s*\{[^{}]*?direction\s*:\s*(\w+)", lib
        )
    }
    lib_ports = {**lib_buses, **lib_scalars, "vccd1": (1, "INOUT"), "vssd1": (1, "INOUT")}
    if lib_ports != {
        pin: (width, lef_pins[pin if width == 1 else f"{pin}[0]"])
        for pin, width in PIN_WIDTHS.items()
    }:
        raise ValueError("Liberty pin directions or widths differ from LEF")
    if not re.search(r"\btiming\s*\(", lib):
        raise ValueError("Liberty contains no timing groups")

    spice = re.sub(r"\n\+", " ", views["spice"].read_text())
    subckt = re.search(rf"(?im)^\.subckt[ \t]+{name}[ \t]+([^\n]+)", spice)
    if subckt is None or set(subckt[1].split()) != EXPECTED_PINS:
        raise ValueError("SPICE subcircuit pins differ from LEF")

    verilator = tool("verilator")
    build = ROOT / "build/macro"
    build.mkdir(parents=True, exist_ok=True)
    stub = build / "sram_blackbox.v"
    yosys = tool("yosys")
    stub_json = build / "sram_blackbox.json"
    subprocess.run(
        [yosys, "-Q", "-T", "-q", "-p",
         f'read_verilog -lib -D USE_POWER_PINS "{views["model"]}"; '
         f'write_json "{stub_json}"; write_verilog -blackboxes -noattr "{stub}"'],
        check=True,
    )
    mod = json.loads(stub_json.read_text())["modules"][name]
    if int(mod["attributes"]["blackbox"], 2) != 1 or mod.get("cells"):
        raise ValueError("the derived synthesis stub is not a black box")
    if {pin: len(data["bits"]) for pin, data in mod["ports"].items()} != PIN_WIDTHS:
        raise ValueError("the derived synthesis stub has incorrect port widths")
    for pin, data in mod["ports"].items():
        representative = pin if PIN_WIDTHS[pin] == 1 else f"{pin}[0]"
        if data["direction"].upper() != lef_pins[representative]:
            raise ValueError(f"model direction differs from LEF for {pin}")

    model_build = build / "verilator"
    subprocess.run(
        [verilator, "--binary", "--timing", "-DUSE_POWER_PINS",
         "--top-module", "sram_model_tb", "--Mdir", model_build,
         ROOT / "tb/macro/sram_model_tb.v", views["model"]],
        check=True,
    )
    subprocess.run([model_build / "Vsram_model_tb"], check=True)
    print(f"PASS: exact SRAM views, {len(lef_pins)} LEF pins, TT Liberty, SPICE pin set, and derived black box")
    return views


def linux_preflight():
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        raise ValueError("required Linux x86-64 OpenLane 2 environment unavailable on this host")
    for name in ("openlane", "yosys", "openroad", "magic", "netgen", "klayout", "iverilog", "vvp"):
        tool(name)
    lock = json.loads((ROOT / "toolchain/sram.lock.json").read_text())
    sources = required_file(sky130_root() / "SOURCES").read_text().splitlines()
    if f"open_pdks {lock['open_pdks_revision']}" not in sources:
        raise ValueError(f"wrong open_pdks revision in {sky130_root() / 'SOURCES'}")
    version = subprocess.check_output([tool("openlane"), "--version"], text=True)
    if not re.search(r"\b2\.3\.10\b", version):
        raise ValueError("the OpenLane executable must be version 2.3.10 from the locked Linux environment")
    print("PASS: Linux x86-64 OpenLane 2 tool preflight")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("profile", choices=("rtl", "sky130-macro", "physical-linux"))
    args = parser.parse_args()
    try:
        if args.profile == "rtl":
            for name in ("iverilog", "vvp", "yosys"):
                print(f"{name}: {tool(name)}")
            required_file(ROOT / "firmware/firmware.hex")
            print("PASS: RTL preflight")
        elif args.profile == "sky130-macro":
            macro_preflight()
        else:
            linux_preflight()
    except (KeyError, OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"FAIL [{args.profile}]: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
