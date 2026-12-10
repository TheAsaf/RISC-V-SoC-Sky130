"""Render focused portfolio figures from DEF/LEF, VCD, netlist and STA reports."""

import argparse
from pathlib import Path
import re

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle

INK = "#263039"
TEAL = "#267665"
BLUE = "#335e8f"
RED = "#a84142"
GOLD = "#a37439"
plt.rcParams.update({
    "figure.facecolor": "#fcfbf9", "axes.facecolor": "#fcfbf9",
    "text.color": INK, "axes.labelcolor": INK, "axes.edgecolor": "#a6adb0",
    "font.size": 11, "axes.titleweight": "bold", "savefig.facecolor": "#fcfbf9",
})
NUMBER = r"-?\d+(?:\.\d+)?"
SRAM = "sky130_sram_1kbyte_1rw1r_32x256_8"


def sram_closeup(definition, lef):
    placement = re.search(rf"- \S+ {SRAM} \+ FIXED \( (\d+) (\d+) \) N", definition)
    units = int(re.search(r"UNITS DISTANCE MICRONS (\d+)", definition)[1])
    origin_x, origin_y = (int(value) / units for value in placement.groups())
    macro_width, macro_height = map(
        float, re.search(rf"\bSIZE\s+({NUMBER})\s+BY\s+({NUMBER})\s*;", lef).groups())
    select = {"clk0", "addr0[0]", "wmask0[0]", "dout0[0]", "csb0", "web0", "vccd1", "vssd1"}
    observed = {}
    for name, body in re.findall(r"(?ms)^\s*PIN (\S+)\s*\n(.*?)^\s*END \1\s*$", lef):
        if name in select:
            observed[name] = [
                (layer, *map(float, (x, y, right, top)))
                for layer, x, y, right, top in re.findall(
                    rf"LAYER (met[34])\s*;\s*RECT\s+({NUMBER})\s+({NUMBER})\s+({NUMBER})\s+({NUMBER})", body)
            ]
    if set(observed) != select or not all(observed.values()):
        raise ValueError("missing LEF geometry for selected SRAM pins")

    fig, axes = plt.subplots(1, 2, figsize=(12, 5.2), layout="constrained",
                             gridspec_kw={"width_ratios": [1.06, 1]})
    fig.suptitle("SRAM access and supply connections", weight="bold", fontsize=17)
    for ax, bounds in zip(axes, ((-3, 146, -3, 44), (-3, 12, 65, 166))):
        left, right, bottom, top = bounds
        ax.add_patch(Rectangle((origin_x, origin_y), macro_width, macro_height, facecolor="#f0f3f2",
                               edgecolor="#666b6d", linewidth=1.15))
        for net, body in re.findall(r"(?ms)^    - (VDD|VSS) \( PIN \1 \)(.*?)(?=^    - |^END SPECIALNETS)", definition):
            color = GOLD if net == "VDD" else "#766392"
            for layer, width, xa, ya, xb, yb in re.findall(
                r"(?:ROUTED|NEW) (met[45]) (\d+) \+ SHAPE STRIPE \( (\d+) (\d+) \) \( (\d+) (\d+) \)", body):
                x1, y1, x2, y2 = (int(v) / units for v in (xa, ya, xb, yb))
                if layer == "met5":
                    ax.fill_between((x1, x2), y1-int(width)/units/2, y1+int(width)/units/2,
                                    color=color, linewidth=0, alpha=.33)
            for x, y in re.findall(r"(?:ROUTED|NEW) met4 0 \+ SHAPE STRIPE \( (\d+) (\d+) \) via5_6", body):
                ax.plot(int(x)/units, int(y)/units, "s", color=color, markersize=5, clip_on=True)
        for pin, rects in observed.items():
            color = {"vccd1": GOLD, "vssd1": "#766392"}.get(pin, BLUE)
            for _, x, y, r, t in rects:
                ax.add_patch(Rectangle((x+origin_x, y+origin_y), r-x, t-y,
                                       facecolor=color, edgecolor=color, alpha=.8,
                                       linewidth=1.1))
        ax.set(xlim=(left+origin_x, right+origin_x), ylim=(bottom+origin_y, top+origin_y),
               xlabel="Die X (µm)", ylabel="Die Y (µm)")
        ax.grid(alpha=.15)

    axes[0].set_title("Selected signal pin shapes at the southwest corner", loc="left", fontsize=11)
    for name, offset in {"clk0": (0, 13), "addr0[0]": (-13, 13), "wmask0[0]": (11, 22),
                         "dout0[0]": (-12, 13), "csb0": (21, 0), "web0": (21, 0)}.items():
        _, x, y, right, top = observed[name][0]
        center = ((x+right)/2+origin_x, (y+top)/2+origin_y)
        axes[0].annotate(name, center, (center[0]+offset[0], center[1]+offset[1]), fontsize=9,
                         ha="center", arrowprops={"arrowstyle": "-", "color": BLUE})
    axes[1].set_title("West-side met4 supply pins and met5 straps", loc="left", fontsize=11)
    for label, x, y, label_y, color in (("VSS → vssd1", 2.23, 109.25, 113, "#766392"),
                                       ("VDD → vccd1", 5.63, 76.25, 83, GOLD)):
        axes[1].annotate(label, (origin_x+x, origin_y+y), (origin_x+6.8, origin_y+label_y),
                         fontsize=9, color=color, arrowprops={"arrowstyle": "-", "color": color})
    return fig


def counterexample(vcd):
    signal_names = ("addr", "wen", "wdata", "frame_err_w", "frame_err_sticky", "rdata")
    names, values, samples = {}, {}, {}
    scope = []
    for line in vcd.splitlines():
        if line.startswith("$scope"):
            scope.append(line.split()[2])
        elif line.startswith("$upscope"):
            scope.pop()
        elif line.startswith("$var") and (scope == ["uart_top"] or not scope):
            _, _, _, ident, name, *_ = line.split()
            if name in (*signal_names, "smt_step"):
                names[ident] = name
        elif line.startswith(("b", "0", "1")):
            bits, ident = line[1:].split() if line.startswith("b") else (line[0], line[1:])
            if ident in names:
                values[names[ident]] = int(bits, 2)
        if (line.startswith("#") and values.keys() >= set((*signal_names, "smt_step"))):
            samples[values["smt_step"]] = values.copy()
    if values.keys() >= set((*signal_names, "smt_step")):
        samples[values["smt_step"]] = values.copy()
    collision = next(step for step, v in sorted(samples.items())
                     if v["addr"] == 2 and v["wen"] and v["wdata"] & 16 and v["frame_err_w"])
    assert samples[collision+1]["addr"] == 2 and not samples[collision+1]["rdata"] & 16
    start, stop = collision-3, collision+1
    fig, ax = plt.subplots(figsize=(10, 4.6), layout="constrained")
    fig.suptitle("Original UART loses a simultaneous framing error", weight="bold", fontsize=17)
    lanes = [
        ("STATUS W1C bit 4", lambda v: v["addr"] == 2 and v["wen"] and bool(v["wdata"] & 16)),
        ("New framing error", lambda v: v["frame_err_w"]),
        ("Sticky error in original RTL", lambda v: v["frame_err_sticky"]),
        ("STATUS bit 4 readback", lambda v: bool(v["rdata"] & 16)),
    ]
    ax.axvspan(collision, collision+1, color="#e7f0ef")
    ax.axvspan(collision+1, collision+2, color="#fae5e4")
    for row, (_, read) in enumerate(reversed(lanes)):
        states = [row + .12 + .52*read(samples[step]) for step in range(start, stop+1)]
        ax.step(range(start, stop+2), [*states, states[-1]], where="post",
                color=RED if row < 2 else TEAL, linewidth=2.4)
    ax.text(collision+.09, 4.0, "Event and clear", color=TEAL, fontsize=10)
    ax.text(collision+1.08, 4.0, "Assertion fails", color=RED, fontsize=10)
    ax.set(xlim=(start, stop+2), ylim=(0, 4.45), xticks=list(range(start, stop+1)),
           xlabel="SMTBMC step", yticks=[.33, 1.33, 2.33, 3.33],
           yticklabels=[label for label, _ in reversed(lanes)])
    ax.grid(axis="x", alpha=.2)
    ax.spines[["top", "right", "left"]].set_visible(False)
    return fig


def synchronizer(netlist):
    base = r"\u_apb.u_uart.u_tx_fifo."
    nets = (base+"wr_gray [0]", base+"u_wr_seen.sync_meta [0]", base+"u_wr_seen.sync_local [0]")
    registers = {}
    for cell, instance, body in re.findall(r"(?ms)^  (sky130_fd_sc_hd__\w+) (\w+) \(\n(.*?)^  \);", netlist):
        fields = dict(re.findall(r"\.(\w+)\(([^\n]*?)\)", body))
        if fields.get("Q") in nets:
            registers[fields["Q"]] = (cell.removeprefix("sky130_fd_sc_hd__"), instance, fields)
    if len(registers) != 3:
        raise ValueError("mapped TX FIFO pointer synchronizer not found")
    assert registers[nets[1]][2]["D"] == nets[0] and registers[nets[2]][2]["D"] == nets[1]
    fig, ax = plt.subplots(figsize=(11, 3.5), layout="constrained")
    fig.suptitle("TX FIFO Gray pointer mapped to Sky130 flip-flops", fontsize=17, weight="bold")
    ax.set(xlim=(0, 11), ylim=(0, 3.1))
    ax.axis("off")
    ax.add_patch(Rectangle((.1, .34), 3.5, 2.53, color="#eef3f7", linewidth=0))
    ax.add_patch(Rectangle((3.65, .34), 7.25, 2.53, color="#e9f2ee", linewidth=0))
    clock_titles = ("System clock · "+registers[nets[0]][2]["CLK"],
                    "UART clock · "+registers[nets[1]][2]["CLK"])
    for x, clock in zip((.38, 4.0), clock_titles):
        ax.text(x, 2.58, clock, weight="bold")
    for x, net, label in zip((.51, 4.04, 7.58), nets, ("Write pointer bit 0", "First synchronizer stage", "Second synchronizer stage")):
        cell, instance, _ = registers[net]
        ax.add_patch(Rectangle((x, 1.0), 2.78, 1.22, facecolor="#fcfbf9", edgecolor=TEAL, lw=1.4))
        ax.text(x+1.39, 1.87, label, ha="center", fontsize=10, weight="bold")
        ax.text(x+1.39, 1.39, f"{instance}  {cell}", ha="center", fontsize=10, fontfamily="monospace")
        if x < 7:
            ax.annotate("", (x+3.49, 1.57), (x+2.82, 1.57),
                        arrowprops={"arrowstyle": "->", "linewidth": 1.6, "color": BLUE})
    ax.text(5.5, .01, "Gate connections read from mapped soc_top.v", ha="center", color=BLUE, fontsize=10)
    return fig


def path_fix(before, after):
    fig, ax = plt.subplots(figsize=(11, 4.3), layout="constrained")
    fig.suptitle("Repairing the reset fanout on the same setup path", fontsize=17, weight="bold")
    for y, text, title in ((1, before, "Original route"), (0, after, "Repaired route")):
        start = re.search(r"(?m)^\s*(\d+)\s+.* _27893_/Q \(sky130_fd_sc_hd__(\w+)\)", text)
        arrival = float(re.search(rf"(?m)^\s*({NUMBER})\s+data arrival time\s*$", text)[1])
        required = float(re.search(rf"(?m)^\s*({NUMBER})\s+data required time\s*$", text)[1])
        slack = float(re.search(rf"(?m)^\s*({NUMBER})\s+slack \(", text)[1])
        color = TEAL if slack >= 0 else RED
        ax.barh(y, arrival, height=.29, color=color, alpha=.73)
        ax.vlines(required, y-.25, y+.25, color=INK, linestyle="dashed", linewidth=1.6)
        ax.text(arrival+.6, y, f"{arrival:.2f} ns", va="center", fontsize=10, color=color)
        ax.text(required+.6, y-.26, f"required {required:.2f}", va="top", fontsize=9)
        ax.text(0, y+.26, f"{start[1]} loads · {start[2]} · slack {slack:+.4f} ns",
                va="bottom", fontsize=10, weight="bold")
    ax.set(xlim=(0, 67), ylim=(-.55, 1.5), yticks=[0, 1], yticklabels=["Repaired route", "Original route"],
           xlabel="Time after system clock edge (ns)")
    ax.grid(axis="x", alpha=.13)
    ax.spines[["top", "right", "left"]].set_visible(False)
    return fig


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("figure", choices=("sram", "counterexample", "synchronizer", "timing"))
    parser.add_argument("inputs", type=Path, nargs="+")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    render = {"sram": sram_closeup, "counterexample": counterexample,
              "synchronizer": synchronizer, "timing": path_fix}[args.figure]
    figure = render(*(path.read_text() for path in args.inputs))
    figure.savefig(args.output, dpi=150)


if __name__ == "__main__":
    main()
