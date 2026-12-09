"""Reproduce a figure from the corresponding GitHub Actions artifact."""

from bisect import bisect_right
from collections import defaultdict
from pathlib import Path
import argparse
from zipfile import ZipFile
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
plt.rcParams.update({"figure.facecolor": "#FCFBF9", "axes.facecolor": "#FAF8F5",
                     "text.color": "#27272a", "axes.labelcolor": "#27272a",
                     "axes.titleweight": "semibold"})

p = argparse.ArgumentParser()
p.add_argument("archive", type=Path)
p.add_argument("output", type=Path)
args = p.parse_args()
signals = {"uart_rst_n", "link_ready", "rx_armed", "dma_busy", "committed", "dma_irq",
           "pause_uart", "tx_stalled", "rx_stalled", "tx", "rx", "phase", "allow_tx"}
names, changes, scope = defaultdict(list), defaultdict(list), []
time = 0
with ZipFile(args.archive) as bundle:
    commit = bundle.read("ci/commit.txt").decode().strip()[:12]
    trace = bundle.open("tb/macro-reg/cdc-reset/cdc-reset-dma.vcd")
    for raw in trace:
        line = raw.decode().strip()
        if not line:
            continue
        if line.startswith("$scope"):
            scope.append(line.split()[2])
        elif line.startswith("$upscope"):
            scope.pop()
        elif line.startswith("$var") and scope[-1:] == ["cdc_reset_dma_tb"]:
            _, _, _, ident, signal, *_ = line.split()
            if signal in signals:
                names[ident].append(signal)
        elif line.startswith("#"):
            time = int(line[1:])
        elif line[0] in "01b":
            if line[0] == "b":
                word, ident = line[1:].split()
                if ident not in names or set(word) - {"0", "1"}:
                    continue
                value = int(word, 2)
            else:
                value, ident = int(line[0]), line[1:]
            for name in names.get(ident, ()):
                if not changes[name] or changes[name][-1][1] != value:
                    changes[name].append((time, value))

def at(name, tick):
    values = changes[name]
    index = bisect_right(values, (tick, float("inf"))) - 1
    return values[index][1] if index >= 0 else 0

# Plot the CPU-visible readiness bit, qualified by the synchronized link.
armed_times = sorted({t for name in ("rx_armed", "link_ready") for t, _ in changes[name]})
changes["rx_armed"] = [(t, at("rx_armed", t) & at("link_ready", t)) for t in armed_times]

resets = [(t, at("phase", t)) for t, value in changes["uart_rst_n"] if t and value == 0]
assert [i for _, i in resets] == [0, 1, 2]
t0, t1, t2 = (r[0] for r in resets)
restart = next(t for t, v in changes["link_ready"] if t > t2 and v)
armed = next(t for t, v in changes["rx_armed"] if t > restart and v)

colors = dict(uart_rst_n="#8439a0", link_ready="#245bbb", rx_armed="#245bbb", dma_busy="#007956",
              dma_irq="#a83252", pause_uart="#995d1b", tx_stalled="#995d1b", rx_stalled="#995d1b",
              tx="#353647", rx="#353647", committed="#172033")
labels = dict(uart_rst_n="UART reset (active low)", link_ready="System sees UART ready",
              rx_armed="RX armed", dma_busy="DMA busy", dma_irq="DMA IRQ",
              pause_uart="UART clock paused", tx_stalled="Waiting for TX FIFO",
              rx_stalled="Waiting for RX data", tx="Serial TX", rx="Serial RX",
              committed="Committed bytes")
windows = [
    ("SRAM copy continues during UART reset", t0, -65, 435,
     ("uart_rst_n","link_ready","dma_busy","committed")),
    ("RX DMA aborts with a three-byte prefix", t1, -55, 175,
     ("uart_rst_n","link_ready","dma_busy","dma_irq","committed")),
    ("TX DMA aborts while the UART clock is paused", t2, -65, 380,
     ("pause_uart","uart_rst_n","tx","link_ready","dma_irq","committed")),
    ("RX waits for a fresh idle interval after the link recovers", restart, -200,
     (armed-restart)/1000+350, ("uart_rst_n","link_ready","rx_armed","tx")),
]
fig, axes = plt.subplots(4, 1, figsize=(12, 9), constrained_layout=True)
fig.suptitle(f"UART reset and DMA recovery  ·  macro-reg  ·  {commit}", weight="bold", fontsize=16)

for ax, (title, origin, left, right, names_to_draw) in zip(axes, windows):
    start, stop = origin + left*1000, origin + right*1000
    release = next((t for t,v in changes["uart_rst_n"] if v and t>origin), None)
    if origin in (t0,t1,t2) and release is not None:
        ax.axvspan(0, (release-origin)/1000, color="#f3e7f8")
    else:
        ax.axvspan(0, (armed-origin)/1000, color="#e9f1fc")
    for lane, name in enumerate(reversed(names_to_draw)):
        samples = [(t,v) for t,v in changes[name] if start<t<stop]
        samples = [(start,at(name,start)), *samples, (stop,at(name,stop))]
        xs = [(t-origin)/1000 for t,_ in samples]
        if name == "committed":
            ax.hlines(lane+.23, left, right, color=colors[name], linewidth=1)
            ax.text(left+(right-left)*.012, lane+.36, samples[0][1], fontsize=9, color=colors[name])
            for (x, (t,v)), (_,old) in zip(zip(xs[1:],samples[1:]),samples):
                if old != v:
                    ax.plot(x,lane+.23,marker="o",markersize=4,color=colors[name])
                    ax.text(x+(right-left)*.01,lane+.36,v,fontsize=9,color=colors[name])
        else:
            ax.step(xs, [lane+.07+.51*v for _,v in samples], where="post",
                    color=colors[name],linewidth=1.45)
    ax.set_title(title, loc="left", fontsize=11, weight="bold")
    ax.set_yticks([i+.29 for i in range(len(names_to_draw))], [labels[x] for x in reversed(names_to_draw)])
    ax.tick_params(axis="y", length=0, labelsize=9)
    ax.tick_params(axis="x", labelsize=9)
    ax.set_xlim(left,right); ax.set_ylim(-.08,len(names_to_draw)-.13)
    ax.set_xlabel("Nanoseconds from reset assertion" if origin != restart else "Nanoseconds from system-visible link recovery", fontsize=9)
    ax.spines[["top","right","left"]].set_visible(False)
    ax.grid(axis="x",color="#e0e5ed",linewidth=.5)
fig.savefig(args.output, dpi=160, facecolor="white")
