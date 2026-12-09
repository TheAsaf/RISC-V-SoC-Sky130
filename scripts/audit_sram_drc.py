"""Run the unmodified pinned layout deck on each SRAM shipped with Sky130A."""

import argparse
from collections import Counter
import json
import os
from pathlib import Path
import subprocess
from xml.etree import ElementTree

from preflight import required_file, sha256, sky130_root, tool


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    pdk = sky130_root()
    deck = required_file(pdk / "libs.tech/klayout/drc/sky130A.lydrc")
    mapping = required_file(pdk / "libs.tech/klayout/tech/sky130A.map")
    klayout = tool("klayout")
    env = {**os.environ, "QT_QPA_PLATFORM": "offscreen"}
    macros = {}
    report = {
        "klayout": subprocess.check_output([klayout, "-b", "-v"], text=True, env=env).strip(),
        "deck_sha256": sha256(deck),
        "streamout_map_sha256": sha256(mapping),
        "macros": macros,
    }
    files = sorted((pdk / "libs.ref/sky130_sram_macros/gds").glob("*.gds"))
    if not files:
        raise ValueError("no SRAM GDS files in pinned Sky130A")
    for gds in files:
        markers = output / f"{gds.stem}.lyrdb"
        markers.unlink(missing_ok=True)
        command = [klayout, "-b", "-r", str(deck), "-rd", f"input={gds}", "-rd", f"report={markers}"]
        with (output / f"{gds.stem}.log").open("w") as log:
            code = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, env=env).returncode
        result = {"gds_sha256": sha256(gds), "tool_exit": code, "report_complete": markers.is_file()}
        if markers.is_file():
            items = ElementTree.parse(markers).findall("./items/item")
            result["markers"] = len(items)
            result["by_rule"] = dict(sorted(Counter(i.findtext("category") for i in items).items()))
            result["violating_cells"] = dict(sorted(Counter(i.findtext("cell") for i in items).items()))
        macros[gds.stem] = result
        print(f"{gds.stem} exit={code} markers={result.get('markers', 'missing')}", flush=True)
    (output / "sram-drc.json").write_text(json.dumps(report, indent=2) + "\n")
    return 0 if all(m["tool_exit"] == 0 and m["report_complete"] for m in macros.values()) else 1


if __name__ == "__main__":
    raise SystemExit(main())
