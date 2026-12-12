#!/usr/bin/env python3
"""Merge arm A/B/C result JSON files and write docs/logging-eval-results.md."""

import argparse
import json
import statistics
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_FIXTURES = ROOT / "FunFitnessTrainer/FunFitnessTrainerTests/Fixtures/logging-eval.json"
DEFAULT_OUT = ROOT / "docs/logging-eval-results.md"


def load_results(path):
    if path is None or not Path(path).is_file():
        return None
    payload = json.loads(Path(path).read_text())
    rows = payload.get("results") or payload.get("fixtures") or []
    return {row["id"]: row for row in rows}


def saved_kcal(row):
    if not row:
        return None
    return float(row.get("kcal") or 0)


def item_count(row):
    if not row:
        return 0
    return len(row.get("items") or [])


def is_none(fixture):
    return fixture.get("expected_items") == "none"


def within(kcal, fixture):
    if kcal is None:
        return False
    ref = float(fixture["reference_kcal"])
    tol = float(fixture["tolerance"])
    if ref == 0:
        return kcal == 0
    return abs(kcal - ref) <= abs(ref) * tol + 1e-6


def stated_exact(row, fixture):
    if not fixture.get("stated_calories"):
        return None
    if row is None:
        return False
    kcal_ok = abs(saved_kcal(row) - float(fixture["reference_kcal"])) <= 0.5
    protein = fixture.get("expected_protein_g")
    if protein is None:
        return kcal_ok
    return kcal_ok and abs(float(row.get("protein_g") or 0) - float(protein)) <= 0.5


def summarize(name, rows, fixtures):
    food = [f for f in fixtures if not is_none(f)]
    errors = []
    hits = 0
    stated = []
    false_logs = 0
    for fixture in food:
        row = rows.get(fixture["id"]) if rows else None
        kcal = saved_kcal(row) if row else None
        if kcal is None:
            continue
        errors.append(abs(kcal - float(fixture["reference_kcal"])))
        if within(kcal, fixture):
            hits += 1
    for fixture in fixtures:
        if not fixture.get("stated_calories"):
            continue
        exact = stated_exact(rows.get(fixture["id"]) if rows else None, fixture)
        if exact is not None:
            stated.append(exact)
    for fixture in fixtures:
        if not is_none(fixture):
            continue
        row = rows.get(fixture["id"]) if rows else None
        if row and (item_count(row) > 0 or saved_kcal(row) > 0):
            false_logs += 1
    scored = len(errors)
    return {
        "name": name,
        "scored": scored,
        "mae": statistics.fmean(errors) if errors else None,
        "within": (hits / scored) if scored else None,
        "stated_exact": (sum(1 for hit in stated if hit) / len(stated)) if stated else None,
        "false_logs": false_logs,
        "none_count": sum(1 for f in fixtures if is_none(f)),
    }


def fmt_pct(value):
    if value is None:
        return "n/a"
    return f"{value * 100:.0f}%"


def fmt_num(value):
    if value is None:
        return "n/a"
    return f"{value:.0f}"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--fixtures", default=str(DEFAULT_FIXTURES))
    parser.add_argument("--arm-a")
    parser.add_argument("--arm-b")
    parser.add_argument("--arm-c")
    parser.add_argument("--out", default=str(DEFAULT_OUT))
    args = parser.parse_args()
    fixtures = json.loads(Path(args.fixtures).read_text())["fixtures"]
    arms = [
        ("A current pipeline", load_results(args.arm_a)),
        ("B plain gpt-4o", load_results(args.arm_b)),
        ("C gpt-4o plus staple hints", load_results(args.arm_c)),
    ]
    summaries = []
    lines = ["# Logging eval results", ""]
    lines.append("| Arm | MAE kcal | Within tolerance | Stated calories exact | Non-food false logs |")
    lines.append("|---|---:|---:|---:|---:|")
    for name, rows in arms:
        if rows is None:
            lines.append(f"| {name} | missing result file | | | |")
            continue
        summary = summarize(name, rows, fixtures)
        summaries.append(summary)
        lines.append(
            f"| {name} | {fmt_num(summary['mae'])} | {fmt_pct(summary['within'])} | "
            f"{fmt_pct(summary['stated_exact'])} | {summary['false_logs']} |"
        )
    lines.append("")
    lines.append("MAE ignores the non-food fixture. A false log is any saved calorie or item on a fixture whose expected_items is none.")
    lines.append("Stated-calorie rows must match the reference kcal within 0.5, and protein within 0.5 g when expected_protein_g is set.")
    lines.append("")
    for name, rows in arms:
        lines.append(f"## {name}")
        lines.append("")
        if rows is None:
            lines.append("Result file was not provided.")
            lines.append("")
            continue
        lines.append("| # | Reference | Saved kcal | Items | In band | Utterance |")
        lines.append("|---:|---:|---:|---:|---|---|")
        for fixture in fixtures:
            row = rows.get(fixture["id"])
            kcal = saved_kcal(row) if row else None
            count = item_count(row) if row else 0
            band = "yes" if within(kcal, fixture) else "no"
            if is_none(fixture):
                band = "false log" if count or (kcal or 0) > 0 else "ok"
            shown = "n/a" if kcal is None else f"{kcal:.0f}"
            utterance = fixture["utterance"].replace("|", "/")
            lines.append(
                f"| {fixture['id']} | {fixture['reference_kcal']:.0f} | {shown} | {count} | {band} | {utterance} |"
            )
        lines.append("")
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(lines) + "\n")
    print(f"Wrote {out}")
    for summary in summaries:
        print(
            f"{summary['name']}: MAE {fmt_num(summary['mae'])} kcal, "
            f"within {fmt_pct(summary['within'])}, stated {fmt_pct(summary['stated_exact'])}, "
            f"false logs {summary['false_logs']}"
        )


if __name__ == "__main__":
    main()
