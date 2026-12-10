"""Assemble the OpenROAD top-level CDL and locked transistor-level masters."""

from pathlib import Path
import re


def assemble_reference(top: Path, standard_cells: Path, sram: Path, output: Path):
    definitions = {}
    parts = []
    for source in (standard_cells, sram, top):
        text = source.read_text()
        for name in re.findall(r"(?mi)^\.subckt\s+(\S+)", text):
            key = name.lower()
            if key in definitions:
                raise ValueError(f"duplicate CDL subcircuit {name} in {source} and {definitions[key]}")
            definitions[key] = source
        # CDL uses a slash separator before the master. KLayout's SPICE
        # reader otherwise counts it as an extra terminal of an X instance.
        parts.append(re.sub(r"(?mi)^(x[^\n]*?[\t ])/[\t ]+(?=\S+)", r"\1", text.rstrip()))
    if definitions.get("soc_top") != top:
        raise ValueError(f"missing soc_top in {top}")
    output.write_text("\n\n".join(parts) + "\n")
