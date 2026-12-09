"""Read a streamed GDS in KLayout and draw its top-level upper metal geometry."""

from pathlib import Path
import os
import pya

out = Path(os.environ["SIGNOFF_BUILD"])
layout = pya.Layout()
layout.read(str(out / "routed.gds"))
top = layout.cell("soc_top")
macro_name = os.environ["SRAM_CELL"]
macros = [inst.bbox() for inst in top.each_inst() if inst.cell.name == macro_name]
if len(macros) != 1:
    raise RuntimeError("expected one SRAM instance in the streamed top cell")

boundary = layout.find_layer(235, 4)
boxes = [shape.bbox() for shape in top.shapes(boundary).each()] if boundary is not None else []
die = max(boxes, key=lambda box: box.area()) if boxes else top.bbox()
margin, width, height = 30, 1060, 1010
scale = min((width - margin * 2) / die.width(), (height - margin * 3) / die.height())


def point(x, y):
    return (margin + (x - die.left) * scale, 70 + (die.top - y) * scale)


def rect(box, **style):
    x, y = point(box.left, box.top)
    attrs = " ".join(f'{name.replace("_", "-")}="{value}"' for name, value in style.items())
    return (f'<rect x="{x:.2f}" y="{y:.2f}" width="{box.width()*scale:.2f}" '
            f'height="{box.height()*scale:.2f}" {attrs}/>')


svg = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}">',
       '<rect width="100%" height="100%" fill="#FCFBF9"/>',
       '<text x="30" y="34" font-size="24" font-family="Georgia,serif" fill="#27272a">Routed Sky130 SoC</text>',
       '<text x="30" y="53" font-size="12" fill="#3f3f46">Top-level GDS upper metal geometry · met3 blue · met4 green · met5 gold</text>',
       rect(die, fill="#FAF8F5", stroke="#27272a")]
for layer, color in ((70, "#365d8d"), (71, "#35846d"), (72, "#a3763c")):
    index = layout.find_layer(layer, 20)
    if index is None:
        raise RuntimeError(f"missing GDS drawing layer {layer}/20")
    paths = []
    for shape in top.shapes(index).each():
        if shape.is_text():
            continue
        polygon = shape.polygon
        if polygon is None:
            polygon = pya.Polygon(shape.bbox())
        vertices = [point(p.x, p.y) for p in polygon.each_point_hull()]
        paths.append("M" + "L".join(f"{x:.2f} {y:.2f}" for x, y in vertices) + "Z")
    svg.append(f'<path fill="{color}" fill-opacity="0.66" d="{"".join(paths)}"/>')
svg.append(rect(macros[0], fill="none", stroke="#27272a", stroke_width="1.7", stroke_dasharray="6 3"))
x, y = point(macros[0].center().x, macros[0].center().y)
svg.append(f'<text x="{x:.2f}" y="{y:.2f}" text-anchor="middle" font-family="monospace" fill="#27272a">SRAM macro</text>')
x, y = point(die.left, die.bottom)
svg.append(f'<text x="{x:.2f}" y="{y+23:.2f}" font-size="13" fill="#27272a">{die.width()*layout.dbu:g} × {die.height()*layout.dbu:g} µm drawn extent</text>')
svg.append("</svg>")
(out / "routed-layout.svg").write_text("\n".join(svg))
print("PASS rendered real met3–met5 shapes from the streamed layout")
