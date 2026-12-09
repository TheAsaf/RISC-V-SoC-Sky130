"""KLayout batch entry point for merging a routed DEF with locked GDS views."""

import os
import pya

directory = os.environ["SIGNOFF_BUILD"]
technology = pya.Technology()
technology.load(os.environ["SKY130_LYT"])
options = technology.load_layout_options
options.lefdef_config.read_lef_with_def = False
options.lefdef_config.lef_files = [os.environ[name] for name in
                                    ("SKY130_TECH_LEF", "SKY130_SC_LEF", "SRAM_LEF")]
options.lefdef_config.map_file = os.environ["SKY130_MAP"]
layout = pya.Layout()
layout.read(f"{directory}/routed.def", options)
top = layout.cell("soc_top")
if top is None:
    raise RuntimeError("soc_top is missing from the routed DEF")

# Keep DEF placement and routing, and replace cell abstracts with real GDS.
for cell in layout.each_cell():
    if cell.cell_index() != top.cell_index() and not cell.name.startswith("VIA"):
        cell.clear()
for name in ("SKY130_SC_GDS", "SRAM_GDS"):
    layout.read(os.environ[name])
release = pya.Layout()
release.dbu = layout.dbu
release.create_cell("soc_top").copy_tree(top)
missing = sorted(cell.name for cell in release.each_cell() if cell.is_empty())
if missing:
    raise RuntimeError(f"Routed instances with missing GDS geometry: {missing}")
if release.cell(os.environ["SRAM_CELL"]) is None:
    raise RuntimeError("locked SRAM layout is not instantiated")
release.write(f"{directory}/routed.gds")
print("PASS streamed routed DEF with the actual standard-cell and SRAM GDS masters")
