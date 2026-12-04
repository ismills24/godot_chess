#!/usr/bin/env python3
"""Checks PERF lines (tools/perf/profile_scene.gd) against the budgets in docs/PERFORMANCE.md.

    tools/perf/profile_all.sh | python tools/perf/check_budgets.py            # check
    tools/perf/profile_all.sh | python tools/perf/check_budgets.py --ratchet  # check, then record improvements

Two checks per scene:
- Regression (fails, exit 1): a census count (shaders, materials, lights, instances...) rose at all,
  or a measured figure rose above the scene's baseline in baseline.json by more than the tolerance
  in budgets.json. Nothing may get worse.
- Target (reported, fails only with --strict): a measurement is over the target in budgets.json.
  Every scene is working towards these; a new scene must meet them from the start.

--ratchet lowers each baseline to the new measurement where it improved, and adds scenes with no
baseline yet. Baselines only ever go down. Commit baseline.json with the change that improved it.
Timing and GPU figures are compared only when measured on the reference GPU named in budgets.json.
"""
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
TIMES = {"open_ms", "worst_open_frame_ms", "p99_frame_ms", "gpu_ms"}
## Exact counts of what the scene contains, the same on every run: any rise is a regression.
EXACT = {"viewports_3d", "geometry_instances", "materials", "distinct_shaders", "lights",
    "shadowed_lights", "processing_nodes"}
## A rise smaller than this never counts as a regression, whatever the percentage: frame-to-frame
## and run-to-run noise.
SLACK = {"open_ms": 150, "worst_open_frame_ms": 50, "p99_frame_ms": 4, "gpu_ms": 0.3, "shadow_ratio": 0.1}


def metrics(report):
    """The budgeted figures from one PERF report."""
    frame, census, opened = report["frame"], report["census"], report["open"]
    viewports = {k: v for k, v in frame["viewports"].items() if k != "root"}
    visible = sum(v["primitives"] for v in viewports.values())
    shadow = sum(v["shadow_primitives"] for v in viewports.values())
    lights = census["lights"]
    return {
        "open_ms": opened["total_ms"],
        "worst_open_frame_ms": opened["worst_frame_ms"],
        "p99_frame_ms": frame["p99_ms"],
        "gpu_ms": round(sum(v["gpu_ms"] for v in frame["viewports"].values()), 2),
        "viewports_3d": sum(1 for v in viewports.values() if v["primitives"] > 0) or len(viewports),
        "primitives": frame["primitives"],
        "shadow_ratio": round(shadow / max(visible, 1), 2),
        "draw_calls": frame["draw_calls"],
        "geometry_instances": census["geometry_instances"],
        "materials": census["materials"],
        "distinct_shaders": census["distinct_shaders"],
        "lights": lights["directional"] + lights["omni"] + lights["spot"],
        "shadowed_lights": lights["shadowed"],
        "processing_nodes": sum(census.get("processing_nodes", {}).values()),
        "texture_mb": report["memory_mb"]["textures"],
        "video_mb": report["memory_mb"]["video"],
    }


def main(argv):
    budgets = json.loads((HERE / "budgets.json").read_text())
    baseline_path = HERE / "baseline.json"
    baseline = json.loads(baseline_path.read_text()) if baseline_path.exists() else {}
    targets, tolerance = budgets["targets"], budgets["tolerance"]
    regressions, misses = 0, 0
    for line in sys.stdin:
        if not line.startswith("PERF "):
            continue
        report = json.loads(line[5:])
        scene = report["scene"]
        if "error" in report:
            print(f"{scene}: no measurement ({report['error']})")
            regressions += 1
            continue
        on_reference = report.get("gpu") == budgets["reference_gpu"]
        measured = metrics(report)
        before = baseline.get(scene, {})
        print(f"== {scene}")
        for key, value in measured.items():
            if key in TIMES and not on_reference:
                continue
            notes = []
            if key in before:
                allowed = before[key] * (1 + tolerance["times" if key in TIMES else "counts"])
                if (value > before[key]) if key in EXACT else (value > allowed and value - before[key] > SLACK.get(key, 1)):
                    notes.append(f"REGRESSION over baseline {before[key]}")
                    regressions += 1
            if key in targets and value > targets[key]:
                notes.append(f"over target {targets[key]}")
                misses += 1
            if notes or "-v" in argv:
                print(f"   {key:20} {value:>10}  {'; '.join(notes)}")
        if "--ratchet" in argv:
            kept = baseline.setdefault(scene, {})
            for key, value in measured.items():
                if key in TIMES and not on_reference:
                    continue
                if key not in kept or value < kept[key]:
                    kept[key] = value
    if "--ratchet" in argv:
        baseline_path.write_text(json.dumps(baseline, indent=2, sort_keys=True) + "\n", newline="\n")
        print(f"baseline.json updated")
    print(f"{regressions} regression(s), {misses} target miss(es)")
    return 1 if regressions or ("--strict" in argv and misses) else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
