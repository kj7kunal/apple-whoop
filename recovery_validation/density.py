from __future__ import annotations

import csv
from collections import Counter, defaultdict
from dataclasses import dataclass
from datetime import date, datetime
from pathlib import Path
from statistics import median

from .contracts import RawHealthSample


@dataclass(frozen=True)
class AuditResult:
    daily_counts: list[dict[str, str | int]]
    gap_summary: list[dict[str, str | float | int]]
    context_counts: list[dict[str, str | int]]
    summary: dict[str, str | int | float]


def run_density_audit(samples: list[RawHealthSample]) -> AuditResult:
    daily_counts = _daily_counts(samples)
    gap_summary = _gap_summary(samples, ["heart_rate", "hrv_sdnn"])
    context_counts = _context_counts(samples)
    summary = _summary(samples)
    return AuditResult(daily_counts, gap_summary, context_counts, summary)


def write_audit(result: AuditResult, out_dir: str | Path) -> None:
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    _write_csv(out / "density_summary.csv", result.daily_counts)
    _write_csv(out / "gap_summary.csv", result.gap_summary)
    _write_csv(out / "daily_context_counts.csv", result.context_counts)
    _write_markdown(out / "audit_report.md", result)


def _daily_counts(samples: list[RawHealthSample]) -> list[dict[str, str | int]]:
    counts: dict[date, Counter[str]] = defaultdict(Counter)
    for sample in samples:
        counts[sample.start.date()][sample.sample_type] += 1

    rows = []
    all_types = sorted({sample.sample_type for sample in samples})
    for day in sorted(counts):
        row: dict[str, str | int] = {"date": day.isoformat()}
        for sample_type in all_types:
            row[sample_type] = counts[day][sample_type]
        rows.append(row)
    return rows


def _gap_summary(samples: list[RawHealthSample], sample_types: list[str]) -> list[dict[str, str | float | int]]:
    rows = []
    for sample_type in sample_types:
        times = sorted(sample.start for sample in samples if sample.sample_type == sample_type)
        gaps = [
            (b - a).total_seconds() / 60.0
            for a, b in zip(times, times[1:])
        ]
        if not gaps:
            rows.append(
                {
                    "sample_type": sample_type,
                    "samples": len(times),
                    "gap_count": 0,
                    "p50_gap_minutes": "",
                    "p95_gap_minutes": "",
                    "max_gap_minutes": "",
                }
            )
            continue
        rows.append(
            {
                "sample_type": sample_type,
                "samples": len(times),
                "gap_count": len(gaps),
                "p50_gap_minutes": round(_percentile(gaps, 0.50), 2),
                "p95_gap_minutes": round(_percentile(gaps, 0.95), 2),
                "max_gap_minutes": round(max(gaps), 2),
            }
        )
    return rows


def _context_counts(samples: list[RawHealthSample]) -> list[dict[str, str | int]]:
    sleep_intervals = [(s.start, s.end) for s in samples if s.sample_type == "sleep" and str(s.value).startswith("asleep")]
    workout_intervals = [(s.start, s.end) for s in samples if s.sample_type == "workout"]
    counts: dict[tuple[date, str, str], int] = defaultdict(int)

    for sample in samples:
        if sample.sample_type in {"sleep", "workout"}:
            continue
        context = "normal"
        if _overlaps_any(sample.start, sample.end, workout_intervals):
            context = "workout"
        elif _overlaps_any(sample.start, sample.end, sleep_intervals):
            context = "sleep"
        counts[(sample.start.date(), sample.sample_type, context)] += 1

    return [
        {
            "date": day.isoformat(),
            "sample_type": sample_type,
            "context": context,
            "count": count,
        }
        for (day, sample_type, context), count in sorted(counts.items())
    ]


def _summary(samples: list[RawHealthSample]) -> dict[str, str | int | float]:
    if not samples:
        return {"sample_count": 0}
    start = min(sample.start for sample in samples)
    end = max(sample.end for sample in samples)
    days = max((end - start).total_seconds() / 86400.0, 1 / 1440)
    counts = Counter(sample.sample_type for sample in samples)
    return {
        "sample_count": len(samples),
        "start": start.isoformat(),
        "end": end.isoformat(),
        "days": round(days, 2),
        "heart_rate_per_day": round(counts["heart_rate"] / days, 2),
        "hrv_sdnn_per_day": round(counts["hrv_sdnn"] / days, 2),
        "sleep_records": counts["sleep"],
        "workouts": counts["workout"],
    }


def _write_csv(path: Path, rows: list[dict[str, object]]) -> None:
    if not rows:
        path.write_text("", encoding="utf-8")
        return
    fieldnames = list(rows[0].keys())
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def _write_markdown(path: Path, result: AuditResult) -> None:
    lines = [
        "# Apple Health Density Audit",
        "",
        "## Summary",
        "",
    ]
    for key, value in result.summary.items():
        lines.append(f"- `{key}`: {value}")
    lines.extend(
        [
            "",
            "## Decision Notes",
            "",
            "- HR and SDNN density must be inspected before any app PoC.",
            "- Sparse SDNN should be treated as a noisy recovery feature unless density is unexpectedly strong.",
            "- Large p95 gaps should feed confidence and abstention logic.",
            "",
        ]
    )
    path.write_text("\n".join(lines), encoding="utf-8")


def _percentile(values: list[float], q: float) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    idx = (len(ordered) - 1) * q
    lower = int(idx)
    upper = min(lower + 1, len(ordered) - 1)
    if lower == upper:
        return ordered[lower]
    weight = idx - lower
    return ordered[lower] * (1 - weight) + ordered[upper] * weight


def _overlaps_any(start: datetime, end: datetime, intervals: list[tuple[datetime, datetime]]) -> bool:
    return any(start < interval_end and end > interval_start for interval_start, interval_end in intervals)
