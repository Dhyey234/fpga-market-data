#!/usr/bin/env python3
"""Summarize one verified run and regenerate local portfolio assets."""
import csv
import hashlib
import json
import math
import platform
import shutil
import statistics
from collections import defaultdict
from pathlib import Path

import visuals

BUILD = Path("build")
EVIDENCE = Path("results")
SYNTH = BUILD / "synthesis"
PROFILES = ("dense", "burst", "stalled")
BASELINE_COMMIT = "0cc8a41344795aa18a617f1eee5aebb076fc3ab4"
STAGES = {
    "parse_after_last_byte": ("last", "parse"),
    "book_path_from_decode": ("parse", "apply"),
    "signal_after_apply": ("apply", "signal"),
    "risk_after_signal": ("signal", "risk"),
    "output_after_risk": ("risk", "transmit"),
    "tick_to_order": ("last", "transmit"),
    "framed_input_to_order": ("first", "transmit"),
}


def rows(path, identifier):
    with path.open(newline="") as stream:
        for row in csv.DictReader(stream):
            if None in row or any(value is None for value in row.values()):
                raise ValueError(f"wrong column count in {path}")
            yield {key: value if key == identifier else int(value) for key, value in row.items()}


def distribution(samples):
    data = sorted(samples)
    rank = lambda p: data[math.ceil(len(data)*p) - 1]
    return {"min": data[0], "p50": rank(.5), "p95": rank(.95), "p99": rank(.99),
            "max": data[-1], "mean": statistics.fmean(data), "samples": len(data)}


def digest(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def machine(key, fallback):
    for line in Path("/proc/cpuinfo").read_text().splitlines():
        name, _, value = line.partition(":")
        if name.strip() == key:
            return value.strip()
    return fallback


def optional_json(path):
    return json.loads(path.read_text()) if path.exists() else None


def write_json(path, contents):
    path.write_text(json.dumps(contents, indent=2, sort_keys=True) + "\n")


def summarize():
    regression = BUILD / "verification/scenarios.csv"
    latency_csv = BUILD / "verification/latency.csv"
    cpu_csv = BUILD / "cpu.csv"
    wave_path = BUILD / "verification/pipeline.vcd"
    scenarios = {row.pop("scenario"): row for row in rows(regression, "scenario")}
    for row in scenarios.values():
        row["frames"] = sum(row[field] for field in ("parsed", "malformed", "unsupported", "filtered"))
        row["frames_per_cycle"] = row["frames"] / row["cycles"]
        row["input_bytes_per_cycle"] = row["bytes"] / row["cycles"]
        row["book_events_per_cycle"] = row["parsed"] / row["cycles"]
        row["risk_decisions_per_cycle"] = sum(n for key, n in row.items()
                                              if key.startswith("risk_") and key != "risk_peak") / row["cycles"]

    latency = defaultdict(list)
    for row in rows(latency_csv, "scenario"):
        latency[row.pop("scenario")].append(row)
    stats = {name: {metric: distribution(o[end] - o[start] for o in latency[name])
                    for metric, (start, end) in STAGES.items()} for name in PROFILES}
    baseline = {row.pop("scenario"): row for row in rows(EVIDENCE / "parser-baseline.csv", "scenario")}
    speedup = {}
    for name in PROFILES:
        if all(baseline[name][key] == scenarios[name][key] for key in ("bytes", "parsed", "orders")):
            old_cycles, new_cycles = baseline[name]["cycles"], scenarios[name]["cycles"]
            speedup[name] = {"baseline_cycles": old_cycles, "optimized_cycles": new_cycles,
                             "throughput_improvement_pct": (old_cycles / new_cycles - 1) * 100}

    cpu = list(rows(cpu_csv, None))
    cpu_stage = {
        "cpu": machine("model name", platform.processor()),
        "kernel": platform.release(),
        "compiler": (BUILD / "cpu-compiler.txt").read_text().splitlines()[0],
        "trials": len(cpu),
        "replays_per_trial": cpu[0]["replays"],
        "frames_per_replay": cpu[0]["frames_per_replay"],
        "orders_per_replay": cpu[0]["orders_per_replay"],
        "checksum": f"{cpu[0]['checksum']:016x}",
        "ns_per_frame": distribution(r["elapsed_ns"] / (r["replays"] * r["frames_per_replay"])
                                     for r in cpu),
    }
    result = {
        "schema_version": 1,
        "clock_units": "simulated rising edges",
        "configuration": {"stock_locate": 42, "order_slots": 8, "price_levels_per_side": 16,
                          "event_fifo_depth": 4, "risk_slots": 4, "input_width_bits": 8,
                          "base_price_wire_units": 1000000,
                          "book_slot_payload_bits": 816, "level_aggregate_payload_bits": 1120,
                          "event_fifo_payload_bits": 1380, "risk_ledger_payload_bits": 260},
        "verification": {
            "differential_scenarios": len(scenarios),
            "random_seeds": [101, 202, 303],
            "random_frames": sum(scenarios[f"random_{seed}"]["frames"] for seed in (101, 202, 303)),
            "standalone_rtl": ["parser", "book", "risk", "fifo"],
            "directed_reset": "partial frame and stalled outbound record",
        },
        "rtl_scenarios": scenarios, "latency": stats, "parser_decode_overlap": speedup,
        "cpu": cpu_stage,
        "artifacts": {
            key: digest(path) for key, path in (
                ("dense_input_sha256", BUILD / "vectors/dense.itch"),
                ("latency_csv_sha256", latency_csv), ("pipeline_vcd_sha256", wave_path),
                ("reset_vcd_sha256", BUILD / "verification/reset.vcd"),
            )
        },
    }
    sources = {path.as_posix(): digest(path) for path in sorted(Path("rtl").glob("*.sv"))}
    source_stamp = "".join(f"{hash_value}  {path}\n" for path, hash_value in sources.items())
    result["artifacts"]["rtl_source_sha256"] = sources
    mapped_stamp = SYNTH / "mapped-sources.sha256"
    mapped_current = mapped_stamp.exists() and mapped_stamp.read_text() == source_stamp
    sweep_stamp = SYNTH / "sweep-sources.sha256"
    sweep_current = sweep_stamp.exists() and sweep_stamp.read_text() == source_stamp

    if mapped_current and (mapped := optional_json(SYNTH / "stat.json")):
        result["synthesis"] = {
            "tool": (SYNTH / "yosys.version").read_text().strip(),
            "family": "ECP5",
            "mapped_cells": mapped["design"]["num_cells_by_type"],
            "netlist_sha256": digest(SYNTH / "nanotrade.json"),
        }
    sweep = {}
    for name, slots, levels, fifo in [("small", 4, 8, 2), ("medium", 16, 32, 4)]:
        if sweep_current and (point := optional_json(SYNTH / f"{name}.json")):
            sweep[name] = {
                "order_slots": slots, "levels_per_side": levels, "event_fifo_depth": fifo,
                "mapped_cells": point["design"]["num_cells_by_type"],
            }
    if sweep:
        result["capacity_sweep"] = sweep
    if mapped_current and (routed := optional_json(SYNTH / "pnr.json")):
        clock = routed["fmax"]["clk"]
        path = next(entry["path"] for entry in routed["critical_paths"]
                    if entry["from"] == entry["to"] == "posedge clk")
        result["place_and_route"] = {
            "tool": (SYNTH / "nextpnr.version").read_text().strip(),
            "device": "LFE5U-25F CABGA256 speed grade 6",
            "out_of_context": True,
            "seed": 1,
            "clock": "clk",
            "report_sha256": digest(SYNTH / "pnr.json"),
            "target_mhz": clock["constraint"], "estimated_fmax_mhz": clock["achieved"],
            "timing_target_met": clock["achieved"] >= clock["constraint"],
            "utilization": routed["utilization"],
            "critical_path": {
                "start": path[0]["from"]["cell"], "end": path[-1]["to"]["cell"],
                "delay_ns": sum(item["delay"] for item in path),
                "routing_ns": sum(item["delay"] for item in path if item["type"] == "routing"),
            },
        }
    write_json(EVIDENCE / "metrics.json", result)
    shutil.copyfile(regression, EVIDENCE / "regression.csv")
    shutil.copyfile(cpu_csv, EVIDENCE / "cpu-trials.csv")
    with (EVIDENCE / "pipeline-sample.csv").open("w", newline="") as output:
        writer = csv.DictWriter(output, fieldnames=list(latency["wave"][0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(latency["wave"])

    portfolio = {
        "schema_version": result["schema_version"],
        "scope": {
            "traffic": "synthetic length-framed ITCH replay",
            "output": "local simulated order records",
            "live_exchange_connectivity": False,
            "physical_fpga_testing": False,
        },
        "measurement_boundaries": {
            "simulated_rtl": {
                "tick_to_order": "final payload byte acceptance to simulated sink acceptance",
                "framed_input_to_order": "first length byte acceptance to simulated sink acceptance",
                "latency_unit": "simulated rising-edge intervals",
                "throughput_unit": "complete frames per simulated cycle including drain",
            },
            "cpu_measured": {
                "latency_unit": "host wall-clock ns per frame averaged within each replay trial",
                "timed_work": "in-memory decode, book, strategy, risk, encoding, checksum and cancel",
            },
            "fpga": {
                "synthesis": "Yosys ECP5 mapped primitive counts",
                "place_and_route": "nextpnr out-of-context core estimate without board I/O constraints",
            },
        },
        "configuration": result["configuration"],
        "verification": result["verification"],
        "simulated_rtl": {name: {**scenarios[name], "latencies_cycles": stats[name]}
                          for name in PROFILES},
        "cpu_measured": cpu_stage,
        "parser_decode_overlap": speedup,
        "parser_baseline": {
            "commit": BASELINE_COMMIT,
            "counters": "../results/parser-baseline.csv",
            "comparison_keys": ["bytes", "parsed", "orders"],
        },
        "artifact_sha256": result["artifacts"],
        "evidence": "../results/metrics.json",
    }
    for key in ("synthesis", "capacity_sweep", "place_and_route"):
        if key in result:
            portfolio[key] = result[key]
    write_json(Path("portfolio/benchmarks.json"), portfolio)
    visuals.architecture()
    visuals.internals()
    visuals.timing(latency["wave"][0])
    visuals.waveform(wave_path, latency["wave"][0])
    visuals.metrics(result, latency)
    selected = Path("portfolio/visuals")
    selected.mkdir(exist_ok=True)
    for name in ("timing", "waveform", "latency", "throughput", "resources", "cpu-rtl"):
        image = Path("assets") / f"{name}.svg"
        if name == "resources" and "place_and_route" not in result:
            continue
        shutil.copyfile(image, selected / image.name)
    print("Wrote results/metrics.json and portfolio/benchmarks.json with SVG figures")


if __name__ == "__main__":
    summarize()
