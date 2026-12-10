"""Draw the single horizontal li.3 edge pair on the pinned failing SoC layout."""

import os
from pathlib import Path
import re
from xml.etree import ElementTree

import pya

build = Path(os.environ["SIGNOFF_BUILD"])
layout = pya.Layout()
layout.read(str(build / "routed.gds"))
top = layout.cell("soc_top")
report = ElementTree.parse(build / "deck-drc.lyrdb")
markers = [v.text for item in report.findall("items/item")
           if item.findtext("cell") == "soc_top" and item.findtext("category").strip("'") == "li.3"
           for v in item.findall("values/value")]
if len(markers) != 1:
    raise ValueError("expected one soc_top li.3 marker in this candidate")
xy = [(float(x), float(y)) for x, y in
      re.findall(r"(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)", markers[0])]
if len(xy) != 4 or xy[0][1] != xy[1][1] or xy[2][1] != xy[3][1]:
    raise ValueError("expected two horizontal DRC edges")
xs, ys = zip(*xy)
center_x = (min(xs) + max(xs)) / 2
center_y = (min(ys) + max(ys)) / 2
gap = max(ys) - min(ys)
x0, x1 = min(xs) - 0.70, max(xs) + 0.70
y0, y1 = min(ys) - 0.38, max(ys) + 0.38
scale = min(562 / (x1 - x0), 324 / (y1 - y0))
clip = pya.Box(*(round(value / layout.dbu) for value in (x0, y0, x1, y1)))
mask = pya.Region(clip)


def point(x, y):
    return 36 + (x - x0) * scale, 94 + (y1 - y) * scale


def polygons(region, color, lines):
    for polygon in (region & mask).each():
        points = " ".join(f"{x:.2f},{y:.2f}" for x, y in
                          (point(pt.x * layout.dbu, pt.y * layout.dbu)
                           for pt in polygon.each_point_hull()))
        lines.append(f'<polygon points="{points}" fill="{color}" fill-opacity=".85"/>')


lines = [
    '<svg xmlns="http://www.w3.org/2000/svg" width="650" height="484" viewBox="0 0 650 484">',
    '<rect width="650" height="484" fill="#fbfaf7"/>',
    '<text x="36" y="41" font-size="25" font-family="Georgia">Local-interconnect spacing marker</text>',
    '<text x="36" y="68" fill="#47515c" font-size="13" font-family="monospace">'
    f'soc_top · li.3 · near ({center_x:.2f}, {center_y:.2f}) µm</text>',
    f'<rect x="36" y="94" width="{(x1 - x0) * scale:.2f}" '
    f'height="{(y1 - y0) * scale:.2f}" fill="#f1f0ec"/>',
]
li = layout.layer(67, 20)
polygons(pya.Region(top.begin_shapes_rec_overlapping(li, clip)), "#a5abae", lines)
polygons(pya.Region(top.shapes(li)), "#29766a", lines)
mcon = layout.layer(67, 44)
polygons(pya.Region(top.begin_shapes_rec_overlapping(mcon, clip)), "#625187", lines)
for a, b in zip(xy[::2], xy[1::2]):
    x, y = point(*a)
    xx, yy = point(*b)
    lines.append(f'<line x1="{x:.2f}" x2="{xx:.2f}" y1="{y:.2f}" y2="{yy:.2f}" '
                 'stroke="#b53838" stroke-width="3"/>')
x, y = point(max(xs), center_y)
lines.append(f'<text x="{x + 10:.2f}" y="{y + 5:.2f}" fill="#9b3030" font-size="14" '
             f'font-family="monospace">{gap:.3f} µm</text>')
for x, label, color in ((36, "cell li1", "#a5abae"), (160, "routed li1", "#29766a"),
                         (309, "mcon", "#625187"), (417, "DRC edge pair", "#b53838")):
    lines.append(f'<rect x="{x}" y="446" width="13" height="13" fill="{color}"/>')
    lines.append(f'<text x="{x+20}" y="457" font-size="13" font-family="monospace">{label}</text>')
lines.append("</svg>")
(build / "li3-detail.svg").write_text("\n".join(lines) + "\n")
