"""Reproduce a figure from the corresponding GitHub Actions artifact."""

from pathlib import Path
from zipfile import ZipFile
import argparse
import re

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
plt.rcParams.update({"figure.facecolor": "#FCFBF9", "axes.facecolor": "#FAF8F5",
                     "text.color": "#27272a", "axes.labelcolor": "#27272a",
                     "axes.titleweight": "semibold"})
from matplotlib.patches import Patch, Rectangle

parser = argparse.ArgumentParser()
parser.add_argument("--bundle", type=Path, required=True)
parser.add_argument("--app", default="gls_smoke")
parser.add_argument("--output", type=Path, required=True)
args=parser.parse_args()
number=r"-?\d+(?:\.\d+)?"
marker=rf"capacity:(\d+) usage:(\d+) overflow:(\d+)\s+bbox\s*=\s*\(\s*({number}),\s*({number})\s*\)\s*-\s*\(\s*({number}),\s*({number})\s*\)"
macro=rf"Macro .*? placed\. Bounding box \(({number})um, ({number})um\), \(({number})um, ({number})um\)"
floorplan=rf'DIEAREA \( ({number}) ({number}) \) \( ({number}) ({number}) \)'
with ZipFile(args.bundle) as z:
    stem=f"phase5/macro-reg/{args.app}"
    stages=[s for s in ("baseline","route") if f"{stem}/{s}/openroad.log" in z.namelist()]
    fig,axes=plt.subplots(1,len(stages),figsize=(6.8*len(stages),6.3),squeeze=False)
    for ax,s in zip(axes[0],stages):
        loc=f"{stem}/{s}"
        log=z.read(f"{loc}/openroad.log").decode()
        x0,y0,x1,y1=map(float,re.search(macro,log).groups())
        die=z.read(f"{loc}/floorplan.def").decode()
        dbu=int(re.search(r"UNITS DISTANCE MICRONS (\d+)",die)[1])
        xmin,ymin,xmax,ymax=(float(i)/dbu for i in re.search(floorplan,die).groups())
        ax.add_patch(Rectangle((x0,y0),x1-x0,y1-y0,facecolor="#e9e8ef",edgecolor="#636476"))
        ax.text((x1+x0)/2,(y1+y0)/2,"SRAM macro",ha="center",va="center",color="#39384b")
        report=z.read(f"{loc}/congestion.rpt").decode() if f"{loc}/congestion.rpt" in z.namelist() else ""
        rows=[tuple(map(float,r)) for r in re.findall(marker,report)]
        for cap,use,ex,x,y,xx,yy in rows:
            ax.add_patch(Rectangle((x,y),xx-x,yy-y,facecolor="#ca592f" if cap==0 else "#5557a1",alpha=0.85))
        result=re.findall(r"(?m)^Total\s+\d+\s+\d+\s+[0-9.]+%\s+\d+\s*/\s*\d+\s*/\s*(\d+)\s*$",log)
        label=f"{result[-1]} overflow" if result else "Global route stopped with overflow"
        ax.set_title(("Original placement" if s=="baseline" else "Updated placement")+f" | {label}",loc="left",fontweight="semibold")
        ax.set(xlim=(xmin,xmax),ylim=(ymin,ymax),xlabel="Die X (µm)",ylabel="Die Y (µm)",aspect="equal")
        ax.grid(alpha=.15)
    fig.subplots_adjust(left=.058,right=.985,bottom=.14,top=.91,wspace=.13)
    fig.legend(handles=[Patch(color="#ca592f",label="Demand on zero-capacity edge"),Patch(color="#5557a1",label="Demand exceeds available capacity")],loc="lower center",bbox_to_anchor=(.5,.02),ncol=2,frameon=False)
    fig.savefig(args.output,dpi=160,facecolor="white")
