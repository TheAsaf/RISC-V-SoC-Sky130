#!/usr/bin/env python3
"""Technology-map two matched SoCs using the same benchmark boot image."""
import argparse
from hashlib import sha256
import json
import subprocess
import sys

from phase2_physical import synthesize
from preflight import ROOT, linux_preflight, macro_views


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("memory", choices=("ff-reg", "macro-reg"))
    args = parser.parse_args()
    try:
        linux_preflight()
        config = json.loads((ROOT / "openlane/soc/config.json").read_text())
        variant = json.loads((ROOT / f"openlane/soc/variants/{args.memory}.json").read_text())
        name, views = macro_views() if args.memory == "macro-reg" else ("", {})
        rom = ROOT / "build/firmware/dma_bench/boot_rom.v"
        build = ROOT / "build/phase3/area" / args.memory
        stats = {}
        for label, enabled in (("no-dma", 0), ("dma", 1)):
            directory = build / label
            directory.mkdir(parents=True, exist_ok=True)
            synthesize(config, variant, directory, name, views, dma=enabled, rom=rom)
            stats[label] = json.loads((directory / "metrics.json").read_text())
        baseline, dma = stats["no-dma"], stats["dma"]
        for key in ("mapped_storage_ffs", "mapped_sram_macros"):
            if baseline[key] != dma[key]:
                raise ValueError(f"memory implementation changed between matched builds: {key}")
        key = "mapped_standard_cell_area_um2"
        delta = dma[key] - baseline[key]
        stats.update(rom_sha256=sha256(rom.read_bytes()).hexdigest(),
                     clock_period_ns=config["CLOCK_PERIOD"],
                     mapped_logic_delta_um2=round(delta, 4),
                     mapped_logic_delta_pct=round(100 * delta / baseline[key], 4))
        (build / "comparison.json").write_text(json.dumps(stats, indent=2) + "\n")
        print("PASS: matched Phase 3 area mapping")
        print(json.dumps(stats, indent=2))
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as exc:
        print(f"FAIL matched area mapping: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
