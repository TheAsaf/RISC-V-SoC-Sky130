#!/usr/bin/env python3
"""Render a Markdown synthesis table from a validated Phase 0 summary."""

import argparse
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))

from collect_metrics import collect, validate_summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("summary", type=Path)
    args = parser.parse_args()
    try:
        summary = collect("legacy-ff", "synth")
        validate_summary(args.summary, summary)
    except (KeyError, OSError, TypeError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"FAIL [render]: {exc}", file=sys.stderr)
        return 1

    print("# Sky130 HD mapped synthesis\n")
    print(f"Run `{summary['run_id']}` at commit `{summary['commit']}`.\n")
    print(f"SRAM storage bits {summary['storage_bits']:,}. "
          f"Unmapped functional cells {summary['unmapped_functional_cells']}.\n")
    print("| Standard cell | Count |")
    print("|---|---:|")
    for name, count in summary["mapped_cell_types"].items():
        print(f"| `{name}` | {count:,} |")
    print(f"| **Total** | **{summary['mapped_cells']:,}** |")
    return 0


if __name__ == "__main__":
    sys.exit(main())
