"""Confirm the completed soc_top cross-reference from the actual LVS database."""

from pathlib import Path
import os

import pya

database = pya.LayoutVsSchematic()
database.read(str(Path(os.environ["SIGNOFF_BUILD"]) / "lvs.lvsdb"))
matches = []
for pair in database.xref().each_circuit_pair():
    layout, reference = pair.first(), pair.second()
    if layout and reference and {layout.name.lower(), reference.name.lower()} == {"soc_top"}:
        matches.append(str(pair.status()))
if len(matches) != 1 or matches[0] != "Match":
    raise RuntimeError(f"expected a matching layout and schematic soc_top pair, got {matches}")
print("PASS LVS cross-reference: soc_top matches")
