"""Plot locked before/after floorplans using the router's DEF and macro geometry."""

import argparse
import re
from zipfile import ZipFile

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("bundle")
parser.add_argument("output")
args = parser.parse_args()

number = r"-?\d+(?:\.\d+)?"
macro = (rf"Macro .*? placed\. Bounding box \(({number})um, ({number})um\), "
         rf"\(({number})um, ({number})um\)")
stripe = r"(?:ROUTED|NEW) (met[45]) (\d+) \+ SHAPE STRIPE \( (\d+) (\d+) \) \( (\d+) (\d+) \)"
fig, axs = plt.subplots(1, 2, figsize=(12, 5.8))
fig.patch.set_facecolor("#FCFBF9")
fig.subplots_adjust(left=.09, right=.97, bottom=.13, top=.9, wspace=.24)
with ZipFile(args.bundle) as archive:
    for ax, part, name in zip(axs, ("baseline", "route"), ("Original placement", "SRAM moved north")):
        prefix = f"phase5/macro-reg/uart_smoke/{part}/"
        definition = archive.read(prefix + "floorplan.def").decode()
        report = archive.read(prefix + "openroad.log").decode()
        units = int(re.search(r"UNITS DISTANCE MICRONS (\d+)", definition)[1])
        x, y, x1, y1 = map(float, re.search(macro, report).groups())
        die = re.search(r"DIEAREA \( (\d+) (\d+) \) \( (\d+) (\d+) \)", definition)
        left, bottom, right, top = (int(value) / units for value in die.groups())
        ax.set_facecolor("#FAF8F5")
        ax.add_patch(Rectangle((x, y), x1-x, y1-y, facecolor="#dcf1e9", edgecolor="#256d5b", lw=1.4))
        for layer, _, xa, ya, xb, yb in re.findall(stripe, definition):
            ax.plot((int(xa)/units, int(xb)/units), (int(ya)/units, int(yb)/units),
                    color={"met4": "#767ea4", "met5": "#a97734"}[layer], alpha=.65, lw=.65)
        ax.text((x+x1)/2, (y+y1)/2, f"SRAM\n({x:.3f}, {y:.3f}) µm",
                ha="center", va="center", fontfamily="monospace",
                bbox={"facecolor": "#dcf1e9", "edgecolor": "none", "pad": 5})
        ax.set(title=name, xlim=(left,right), ylim=(bottom,top), aspect="equal",
               xlabel="Die X (µm)", ylabel="Die Y (µm)")
fig.savefig(args.output, dpi=140)
