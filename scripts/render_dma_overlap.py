"""Reproduce a figure from the corresponding GitHub Actions artifact."""

from bisect import bisect_right
from pathlib import Path
import argparse
from zipfile import ZipFile

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
plt.rcParams.update({"figure.facecolor": "#FCFBF9", "axes.facecolor": "#FAF8F5",
                     "text.color": "#27272a", "axes.labelcolor": "#27272a",
                     "axes.titleweight": "semibold"})

parser = argparse.ArgumentParser()
parser.add_argument("artifact", type=Path)
parser.add_argument("output", type=Path)
args = parser.parse_args()
names = {}
edges = {}
time = 0
with ZipFile(args.artifact) as archive:
    commit = archive.read("ci/commit.txt").decode().strip()[:12]
    with archive.open("tb/ff-reg/dma-smoke/dma-overlap.vcd") as stream:
        for raw in stream:
            line = raw.decode().strip()
            if line.startswith("$var"):
                _, _, _, ident, signal, *_ = line.split()
                names[ident] = signal
                edges[signal] = []
            elif line.startswith("#"):
                time = int(line[1:])
            elif line and line[0] in "01bxz":
                if line[0] == "b":
                    value, ident = line[1:].split()
                    value = int(value, 2) if set(value) <= {"0", "1"} else None
                else:
                    value, ident = line[0], line[1:]
                    value = int(value) if value in ("0", "1") else None
                if ident in names and value is not None:
                    edges[names[ident]].append((time, value))
period = next(t for t,v in edges["clk"] if t > 0 and v == 0)

fig, axes = plt.subplots(2, 1, figsize=(12, 6.9), constrained_layout=True)
fig.suptitle(f"CPU progress during DMA UART waits  ·  ff-reg  ·  {commit}", weight="bold", fontsize=15)
for ax, wait, endpoint in zip(axes, ("uart_rx_wait", "uart_tx_wait"), ("RX byte arrives", "TX FIFO space opens")):
    # Pick a ready transition preceded by a long wait and real CPU fetches.
    raised = 0
    end = None
    for t, val in edges[wait]:
        if val:
            raised = t
        elif raised and t - raised >= 60 * period and any(
            v and t - 34 * period < c < t for c, v in edges["cpu_fetch"]
        ):
            end = t
            break
    if end is None:
        raise ValueError(f"no {wait} witness found")
    start, stop = end - 34*period, end + 26*period
    lanes = [
        ("dma_busy", "DMA busy", "#293a64"),
        (wait, "Waiting on UART", "#8439a0"),
        ("cpu_fetch", "CPU instruction fetch", "#007956"),
        ("dma_request", "DMA AHB request", "#245bbb"),
        ("dma_owns_bus", "DMA AHB ownership", "#245bbb"),
        ("bytes_committed", "Bytes committed", "#161e2d"),
    ]
    ax.axvspan(-34, 0, color="#f5ebfb", zorder=0)
    ax.axvline(0, color="#a18aac", linewidth=1, linestyle=":")
    for i, (signal, label, color) in enumerate(lanes[::-1]):
        samples = edges[signal]
        lo = bisect_right(samples, (start, float("inf")))
        hi = bisect_right(samples, (stop, float("inf")))
        span = [(start, samples[lo - 1][1]), *samples[lo:hi]]
        span += [(stop, span[-1][1])]
        times = [(x-end)/period for x,_ in span]
        if signal == "bytes_committed":
            ax.hlines(i+.25, -34, 26, color=color, linewidth=1)
            ax.text(-33, i+.38, str(span[0][1]), fontsize=9, color=color)
            for (t,v),(prev_t,prev_v) in zip(span[1:],span):
                if v != prev_v:
                    x = (t-end)/period
                    ax.plot(x, i+.25, marker="o", color=color, markersize=4)
                    ax.text(x+.4, i+.38, str(v), fontsize=9, color=color)
        else:
            ax.step(times, [i+.08+.53*y for _,y in span], where="post", color=color, linewidth=1.5)
    ax.set_title(endpoint, loc="left", weight="bold", fontsize=11)
    ax.set_xlim(-34, 26)
    ax.set_ylim(-.12, 5.82)
    ax.set_yticks([i+.3 for i in range(len(lanes))], [label for _,label,_ in lanes[::-1]], fontsize=9)
    ax.set_xticks([-30,-20,-10,0,10,20])
    ax.set_xlabel("Clock cycles relative to UART ready", fontsize=9)
    ax.grid(axis="x", color="#e2e6ec", linewidth=.65)
    ax.spines[["left","right","top"]].set_visible(False)
    ax.tick_params(axis="y", length=0, pad=6)
fig.savefig(args.output, dpi=160, facecolor="white")
