#!/usr/bin/env python3
"""Generate a diagram of the legacy eight-entry TX FIFO."""

import os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.patches as mpatches
import matplotlib.patheffects as pe
from matplotlib.patches import FancyBboxPatch

REPO  = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IMGS  = os.path.join(REPO, "docs", "images")
os.makedirs(IMGS, exist_ok=True)

# ─── shared style ────────────────────────────────────────────────────────────
BG      = "#0F172A"
PANEL   = "#1E293B"
BORDER  = "#334155"
TEXT    = "#E2E8F0"
MUTED   = "#94A3B8"

COL = {
    "uart":  "#F59E0B",   # amber
    "fifo":  "#14B8A6",   # teal
    "tx":    "#FB923C",   # orange
    "rx":    "#A78BFA",   # purple
}

def _rgba(hex_color, alpha=0.25):
    h = hex_color.lstrip("#")
    r, g, b = (int(h[i:i+2], 16) / 255 for i in (0, 2, 4))
    return (r, g, b, alpha)

def _text(ax, x, y, s, **kw):
    defaults = dict(color=TEXT, fontsize=9, ha="center", va="center",
                    path_effects=[pe.withStroke(linewidth=1.5, foreground=BG)])
    defaults.update(kw)
    return ax.text(x, y, s, **defaults)

def _box(ax, x, y, w, h, color, label, sublabel="", zorder=3):
    r, g, b, _ = _rgba(color, 0.3)
    rect = FancyBboxPatch((x - w/2, y - h/2), w, h,
                           boxstyle="round,pad=0.015",
                           linewidth=1.5, edgecolor=color,
                           facecolor=(r, g, b, 0.35), zorder=zorder)
    ax.add_patch(rect)
    _text(ax, x, y + (h * 0.12 if sublabel else 0), label,
          fontsize=9, fontweight="bold", color="white", zorder=zorder+1)
    if sublabel:
        _text(ax, x, y - h*0.22, sublabel, fontsize=7.5, color=MUTED,
              zorder=zorder+1)


FIFO_DEPTH = 8

def gen_fifo_internal():
    fig, ax = plt.subplots(figsize=(13, 7), facecolor=BG)
    ax.set_facecolor(BG)
    ax.set_xlim(0, 13); ax.set_ylim(0, 7)
    ax.axis("off")

    # ── Title ─────────────────────────────────────────────────────────────────
    ax.set_title(
        "sync_fifo internals  ·  DATA_WIDTH=8  DEPTH=8  ADDR_WIDTH=3\n"
        "Fall-through read  ·  Extra pointer-bit full/empty disambiguation",
        color=TEXT, fontsize=10, pad=8)

    # ── Memory array (8 slots × 8 bits) ───────────────────────────────────────
    mem_x0, mem_y0 = 4.5, 1.0
    slot_h, slot_w = 0.52, 2.4
    for i in range(FIFO_DEPTH):
        slot_y = mem_y0 + i * slot_h
        c = PANEL if i % 2 == 0 else "#1A2740"
        rect = mpatches.Rectangle((mem_x0, slot_y), slot_w, slot_h,
                                    linewidth=0.8, edgecolor=BORDER,
                                    facecolor=c, zorder=3)
        ax.add_patch(rect)
        _text(ax, mem_x0 + slot_w/2, slot_y + slot_h/2,
              f"mem[{i}]  [7:0]", fontsize=8, color=MUTED, zorder=4)

    # Array label
    _text(ax, mem_x0 + slot_w/2, mem_y0 + FIFO_DEPTH * slot_h + 0.3,
          "memory array\nreg [7:0] mem [0:7]",
          fontsize=8.5, fontweight="bold", color=COL["fifo"])

    # ── Write pointer (wr_ptr [3:0]) ──────────────────────────────────────────
    wr_cx = 2.0
    _box(ax, wr_cx, 4.5, 2.0, 0.65, COL["tx"], "wr_ptr [3:0]",
         "MSB=wrap bit  LSB[2:0]=addr")
    _text(ax, wr_cx, 3.9, "reg  +  +1 on wr_en & !full",
          fontsize=7.5, color=MUTED)

    # ── Read pointer (rd_ptr [3:0]) ───────────────────────────────────────────
    rd_cx = 2.0
    _box(ax, rd_cx, 2.8, 2.0, 0.65, COL["rx"], "rd_ptr [3:0]",
         "MSB=wrap bit  LSB[2:0]=addr")
    _text(ax, rd_cx, 2.2, "reg  +  +1 on rd_en & !empty",
          fontsize=7.5, color=MUTED)

    # ── Status logic ──────────────────────────────────────────────────────────
    stat_cx = 9.5
    _box(ax, stat_cx, 5.2, 2.8, 0.55, COL["fifo"], "empty logic",
         "empty = (wr_ptr == rd_ptr)")
    _box(ax, stat_cx, 4.3, 2.8, 0.55, COL["tx"], "full logic",
         "full = (wr_ptr[3]≠rd_ptr[3]) & (wr_ptr[2:0]==rd_ptr[2:0])")
    _box(ax, stat_cx, 3.4, 2.8, 0.55, COL["uart"], "count",
         "count = wr_ptr − rd_ptr  [3:0]")

    # ── Combinational read ─────────────────────────────────────────────────────
    _box(ax, stat_cx, 2.2, 2.8, 0.55, COL["rx"], "rd_data (combinational)",
         "assign rd_data = mem[rd_ptr[2:0]]")

    # ── Connections ───────────────────────────────────────────────────────────
    # wr_ptr → mem write addr
    ax.annotate("", xy=(mem_x0, mem_y0 + FIFO_DEPTH * slot_h * 0.78),
                xytext=(wr_cx + 1.0, 4.2),
                arrowprops=dict(arrowstyle="-|>", color=COL["tx"],
                                lw=1.4, mutation_scale=10,
                                connectionstyle="arc3,rad=-0.2"), zorder=5)
    _text(ax, 3.6, 4.0, "wr_ptr[2:0]\n→ write addr", fontsize=7, color=COL["tx"])

    # rd_ptr → mem read addr
    ax.annotate("", xy=(mem_x0, mem_y0 + FIFO_DEPTH * slot_h * 0.22),
                xytext=(rd_cx + 1.0, 2.8),
                arrowprops=dict(arrowstyle="-|>", color=COL["rx"],
                                lw=1.4, mutation_scale=10,
                                connectionstyle="arc3,rad=0.2"), zorder=5)
    _text(ax, 3.6, 2.6, "rd_ptr[2:0]\n→ read addr", fontsize=7, color=COL["rx"])

    # mem → rd_data (combinational)
    ax.annotate("", xy=(stat_cx - 1.4, 2.2),
                xytext=(mem_x0 + slot_w, mem_y0 + FIFO_DEPTH * slot_h * 0.22),
                arrowprops=dict(arrowstyle="-|>", color=COL["rx"],
                                lw=1.4, mutation_scale=10,
                                connectionstyle="arc3,rad=-0.15"), zorder=5)
    _text(ax, 7.8, 1.5, "mem[rd_ptr[2:0]]\n(zero-latency)", fontsize=7,
          color=COL["rx"])

    # pointers → full/empty comparators
    ax.plot([wr_cx + 1.0, stat_cx - 1.4], [4.5, 5.2], color=COL["fifo"],
            lw=1.0, ls="--", zorder=4)
    ax.plot([rd_cx + 1.0, stat_cx - 1.4], [2.8, 5.2], color=COL["fifo"],
            lw=1.0, ls="--", zorder=4)
    ax.plot([wr_cx + 1.0, stat_cx - 1.4], [4.5, 4.3], color=COL["tx"],
            lw=1.0, ls="--", zorder=4)
    ax.plot([rd_cx + 1.0, stat_cx - 1.4], [2.8, 4.3], color=COL["tx"],
            lw=1.0, ls="--", zorder=4)
    ax.plot([wr_cx + 1.0, stat_cx - 1.4], [4.5, 3.4], color=COL["uart"],
            lw=1.0, ls="--", zorder=4)
    ax.plot([rd_cx + 1.0, stat_cx - 1.4], [2.8, 3.4], color=COL["uart"],
            lw=1.0, ls="--", zorder=4)

    # Inputs on left edge
    io_ports = [
        (0.1, 5.5, "wr_en →", COL["tx"]),
        (0.1, 5.0, "wr_data[7:0] →", COL["tx"]),
        (0.1, 3.6, "rd_en →", COL["rx"]),
        (0.1, 1.0, "clk / rst_n →", MUTED),
    ]
    for px, py, label, c in io_ports:
        ax.plot([px, px + 0.5], [py, py], color=c, lw=1.0)
        _text(ax, px + 0.25, py + 0.2, label, fontsize=7.5, color=c, ha="left")

    # Outputs on right edge
    out_ports = [
        (12.9, 5.2, "← empty", COL["fifo"]),
        (12.9, 4.3, "← full", COL["tx"]),
        (12.9, 3.4, "← count[3:0]", COL["uart"]),
        (12.9, 2.2, "← rd_data[7:0]", COL["rx"]),
    ]
    for px, py, label, c in out_ports:
        ax.plot([px - 0.5, px], [py, py], color=c, lw=1.0)
        _text(ax, px - 0.25, py + 0.2, label, fontsize=7.5, color=c, ha="right")

    # Timing note
    _text(ax, 6.5, 0.4,
          "Note: read is combinational (fall-through) — rd_data valid same cycle as rd_en.  "
          "Write is registered — data appears in mem on next posedge clk.",
          fontsize=8, color=MUTED)

    out = os.path.join(IMGS, "fifo_internal.png")
    fig.savefig(out, dpi=180, bbox_inches="tight", facecolor=BG)
    plt.close(fig)
    print(f"[OK] {out}")


# ═══════════════════════════════════════════════════════════════════════════════


if __name__ == "__main__":
    gen_fifo_internal()
