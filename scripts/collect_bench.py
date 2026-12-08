#!/usr/bin/env python3
"""Validate a Phase 3 measurement set and compare each matched workload."""
import argparse
from collections import defaultdict
import csv
import itertools
import math
from pathlib import Path
from statistics import median

MODES = ("SRAM copy", "UART RX", "UART TX")
PORTS = ("cpu", "dma")
TARGETS = ("rom", "sram", "apb", "default")


def read_int_csv(path):
    with path.open(newline="") as stream:
        return [{key: int(value) for key, value in row.items()}
                for row in csv.DictReader(stream)]


def latency(samples):
    if not samples:
        return ("", "", "")
    ordered = sorted(samples)
    return median(ordered), ordered[math.ceil(len(ordered) * .95) - 1], ordered[-1]


def collect(directory):
    samples = read_int_csv(directory / "dma-samples.csv")
    arb = defaultdict(list)
    for item in read_int_csv(directory / "dma-arbitration.csv"):
        arb[item["case"], item["port"], item["target"]].append(item["cycles"])
    workloads = {(row["mode"], row["bytes"], row["contended"], row["dma"]): row for row in samples}
    expected = set(itertools.product(range(3), (16, 64, 256), range(2), range(2)))
    if set(workloads) != expected or len(samples) != len(expected):
        raise ValueError("expected exactly one sample of each of the 36 workloads")

    comparisons, fabric = [], []
    for mode, length, load in itertools.product(range(3), (16, 64, 256), range(2)):
        cpu, dma = (workloads[mode, length, load, driver] for driver in range(2))
        if (cpu["clock_hz"], cpu["clks_per_bit"]) != (dma["clock_hz"], dma["clks_per_bit"]):
            raise ValueError("unmatched clock or UART divisor")
        record = {
            "mode": MODES[mode], "bytes": length, "contended": load,
            "cpu_cycles_saved": cpu["cpu_cycles"] - dma["cpu_cycles"],
        }
        for prefix, row in zip(PORTS, (cpu, dma)):
            if not (0 < row["commit_cycles"] <= row["elapsed_cycles"]) or not row["observation_cycles"]:
                raise ValueError(f"inconsistent transfer end for case {row['case']}")
            if row["max_round_robin_losses"] > 1:
                raise ValueError(f"round-robin bound exceeded for case {row['case']}")
            if (mode == 2 and row["wire_cycles"] <= row["commit_cycles"]) or (mode != 2 and row["wire_cycles"]):
                raise ValueError(f"inconsistent UART wire end for case {row['case']}")
            for metric in ("cpu_cycles", "elapsed_cycles", "background_work", "commit_cycles", "wire_cycles"):
                record[f"{prefix}_{metric}"] = row[metric] if metric != "wire_cycles" or mode == 2 else ""
            record[f"{prefix}_bytes_per_cycle"] = round(length / row["commit_cycles"], 8)
            record[f"{prefix}_bytes_per_s"] = round(length * row["clock_hz"] / row["commit_cycles"], 2)
            record[f"{prefix}_wire_bytes_per_cycle"] = (
                round(length / row["wire_cycles"], 8) if mode == 2 else "")
            record[f"{prefix}_wire_bytes_per_s"] = (
                round(length * row["clock_hz"] / row["wire_cycles"], 2) if mode == 2 else "")
            case_fabric = {
                "case": row["case"], "mode": MODES[mode], "bytes": length, "contended": load, "driver": prefix,
                "observation_cycles": row["observation_cycles"],
                "contended_requests": row["contended_requests"],
                "max_round_robin_losses": row["max_round_robin_losses"],
            }
            for target in TARGETS:
                case_fabric[f"{target}_utilization_pct"] = round(
                    100 * row[f"{target}_busy"] / row["observation_cycles"], 4)
            for port, port_name in enumerate(PORTS):
                for stat in ("completions", "stalls"):
                    case_fabric[f"{port_name}_{stat}"] = row[f"{port_name}_{stat}"]
                all_latencies = []
                for target, target_name in enumerate(TARGETS):
                    values = arb[row["case"], port, target]
                    all_latencies.extend(values)
                    for stat, value in zip(("median", "p95", "max"), latency(values)):
                        case_fabric[f"{port_name}_{target_name}_{stat}"] = value
                for stat, value in zip(("median", "p95", "max"), latency(all_latencies)):
                    case_fabric[f"{port_name}_all_{stat}"] = value
            fabric.append(case_fabric)
        comparisons.append(record)
    if not any(row["contended_requests"] for row in fabric if row["contended"] and row["driver"] == "dma"):
        raise ValueError("benchmark missed same-target contention")
    return comparisons, fabric


def write_csv(path, rows):
    with path.open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    comparisons, fabric = collect(args.directory)
    write_csv(args.directory / "dma-comparison.csv", comparisons)
    write_csv(args.directory / "dma-fabric.csv", fabric)
    print("PASS: 18 matched CPU/DMA workloads with throughput and per-target arbitration statistics")


if __name__ == "__main__":
    main()
