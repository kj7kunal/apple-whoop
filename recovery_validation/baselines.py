from __future__ import annotations

import csv
import math
from collections import Counter, defaultdict
from datetime import date, datetime
from pathlib import Path
from statistics import median


FEATURE_COLUMNS = [
    "median_hr",
    "median_sdnn",
    "sleep_minutes_24h",
    "active_energy_sum",
    "steps_sum",
    "hr_density_24h",
    "sdnn_density_24h",
    "good_quality_ratio",
]


def run_baseline_experiment(features_csv: str | Path, out_dir: str | Path, labels_csv: str | Path | None = None) -> None:
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)

    daily = daily_features_from_windows(features_csv)
    _write_csv(out / "daily_features.csv", daily)

    if labels_csv is None:
        _write_unlabeled_report(out / "baseline_report.md", daily)
        return

    labels = load_readiness_labels(labels_csv)
    labeled = [row | labels[row["date"]] for row in daily if row["date"] in labels]
    _write_csv(out / "labeled_daily_features.csv", labeled)
    report = evaluate_labeled_baselines(labeled)
    (out / "baseline_report.md").write_text(report, encoding="utf-8")


def daily_features_from_windows(features_csv: str | Path) -> list[dict[str, object]]:
    buckets: dict[str, dict[str, list[float] | int]] = defaultdict(
        lambda: {
            "hr": [],
            "sdnn": [],
            "sleep": [],
            "active": [],
            "steps": [],
            "hr_density": [],
            "sdnn_density": [],
            "good": 0,
            "total": 0,
        }
    )

    with Path(features_csv).open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        for row in reader:
            if _is_after_label_timestamp(row):
                continue
            day = _window_local_date(row)
            bucket = buckets[day]
            _append_float(bucket["hr"], row.get("hr_last"))
            _append_float(bucket["sdnn"], row.get("sdnn_last"))
            _append_float(bucket["sleep"], row.get("sleep_minutes_24h"))
            _append_float(bucket["active"], row.get("active_energy_sum"))
            _append_float(bucket["steps"], row.get("steps_sum"))
            _append_float(bucket["hr_density"], row.get("hr_density_24h"))
            _append_float(bucket["sdnn_density"], row.get("sdnn_density_24h"))
            bucket["total"] = int(bucket["total"]) + 1
            if row.get("data_quality") == "good":
                bucket["good"] = int(bucket["good"]) + 1

    rows: list[dict[str, object]] = []
    for day in sorted(buckets):
        bucket = buckets[day]
        total = int(bucket["total"]) or 1
        rows.append(
            {
                "date": day,
                "median_hr": _median_or_empty(bucket["hr"]),
                "median_sdnn": _median_or_empty(bucket["sdnn"]),
                "sleep_minutes_24h": _max_or_empty(bucket["sleep"]),
                "active_energy_sum": round(sum(bucket["active"]), 4),
                "steps_sum": round(sum(bucket["steps"]), 4),
                "hr_density_24h": _max_or_empty(bucket["hr_density"]),
                "sdnn_density_24h": _max_or_empty(bucket["sdnn_density"]),
                "good_quality_ratio": round(int(bucket["good"]) / total, 4),
            }
        )
    return rows


def load_readiness_labels(labels_csv: str | Path) -> dict[str, dict[str, object]]:
    labels: dict[str, dict[str, object]] = {}
    with Path(labels_csv).open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        for row in reader:
            if not row.get("date"):
                continue
            raw = row.get("readiness_1_5") or row.get("readiness")
            if raw in (None, ""):
                continue
            readiness = float(raw)
            labels[row["date"]] = {
                "readiness_1_5": readiness,
                "readiness_class": readiness_class(readiness),
            }
    return labels


def readiness_class(readiness: float) -> str:
    if readiness <= 2:
        return "low"
    if readiness >= 4:
        return "high"
    return "normal"


def evaluate_labeled_baselines(rows: list[dict[str, object]]) -> str:
    if len(rows) < 4:
        return "\n".join(
            [
                "# Baseline Report",
                "",
                "Not enough labeled days for chronological holdout.",
                "",
                f"Labeled days: {len(rows)}",
                "Minimum recommended before interpreting metrics: 14.",
            ]
        )

    ordered = sorted(rows, key=lambda row: row["date"])
    split = max(1, int(len(ordered) * 0.7))
    if split >= len(ordered):
        split = len(ordered) - 1
    train = ordered[:split]
    test = ordered[split:]

    truth = [str(row["readiness_class"]) for row in test]
    model_predictions = {
        "majority_class": _majority_predictions(train, test),
        "carry_forward": _carry_forward_predictions(ordered, split),
        "sleep_hr_sdnn_rule": _rule_predictions(train, test),
        "nearest_centroid": _centroid_predictions(train, test),
    }

    lines = [
        "# Baseline Report",
        "",
        f"Labeled days: {len(ordered)}",
        f"Train days: {len(train)}",
        f"Holdout days: {len(test)}",
        "",
        "| Baseline | Accuracy | Macro F1 |",
        "| --- | ---: | ---: |",
    ]
    best_name = ""
    best_acc = -1.0
    for name, preds in model_predictions.items():
        metrics = classification_metrics(truth, preds)
        if metrics["accuracy"] > best_acc:
            best_acc = metrics["accuracy"]
            best_name = name
        lines.append(f"| {name} | {metrics['accuracy']:.3f} | {metrics['macro_f1']:.3f} |")

    lines.extend(
        [
            "",
            "## Gate Interpretation",
            "",
            f"- Best baseline: `{best_name}` at {best_acc:.3f} accuracy.",
            "- A future personalized model must improve the best baseline by 20-30% before app PoC work.",
            "- If confidence is added later, evaluate calibration error and abstention quality on the same chronological split.",
        ]
    )
    return "\n".join(lines)


def classification_metrics(truth: list[str], preds: list[str]) -> dict[str, float]:
    labels = sorted(set(truth) | set(preds))
    accuracy = sum(1 for y, pred in zip(truth, preds) if y == pred) / max(len(truth), 1)
    f1s = []
    for label in labels:
        tp = sum(1 for y, pred in zip(truth, preds) if y == label and pred == label)
        fp = sum(1 for y, pred in zip(truth, preds) if y != label and pred == label)
        fn = sum(1 for y, pred in zip(truth, preds) if y == label and pred != label)
        precision = tp / (tp + fp) if tp + fp else 0.0
        recall = tp / (tp + fn) if tp + fn else 0.0
        f1 = 2 * precision * recall / (precision + recall) if precision + recall else 0.0
        f1s.append(f1)
    return {"accuracy": accuracy, "macro_f1": sum(f1s) / max(len(f1s), 1)}


def _majority_predictions(train: list[dict[str, object]], test: list[dict[str, object]]) -> list[str]:
    majority = Counter(str(row["readiness_class"]) for row in train).most_common(1)[0][0]
    return [majority for _ in test]


def _carry_forward_predictions(ordered: list[dict[str, object]], split: int) -> list[str]:
    preds = []
    for idx in range(split, len(ordered)):
        preds.append(str(ordered[idx - 1]["readiness_class"]))
    return preds


def _rule_predictions(train: list[dict[str, object]], test: list[dict[str, object]]) -> list[str]:
    low_sleep = _quantile([_float(row["sleep_minutes_24h"]) for row in train], 0.33)
    high_sleep = _quantile([_float(row["sleep_minutes_24h"]) for row in train], 0.67)
    high_hr = _quantile([_float(row["median_hr"]) for row in train], 0.67)
    low_hr = _quantile([_float(row["median_hr"]) for row in train], 0.33)
    high_sdnn = _quantile([_float(row["median_sdnn"]) for row in train], 0.67)

    preds = []
    for row in test:
        sleep = _float(row["sleep_minutes_24h"])
        hr = _float(row["median_hr"])
        sdnn = _float(row["median_sdnn"])
        if sleep < low_sleep or hr > high_hr:
            preds.append("low")
        elif sleep >= high_sleep and hr <= low_hr and sdnn >= high_sdnn:
            preds.append("high")
        else:
            preds.append("normal")
    return preds


def _centroid_predictions(train: list[dict[str, object]], test: list[dict[str, object]]) -> list[str]:
    centroids: dict[str, list[float]] = {}
    by_class: dict[str, list[list[float]]] = defaultdict(list)
    for row in train:
        by_class[str(row["readiness_class"])].append(_feature_vector(row))
    for label, vectors in by_class.items():
        centroids[label] = [
            sum(vector[idx] for vector in vectors) / len(vectors)
            for idx in range(len(FEATURE_COLUMNS))
        ]

    preds = []
    for row in test:
        vector = _feature_vector(row)
        label, _distance = min(
            ((label, _euclidean(vector, centroid)) for label, centroid in centroids.items()),
            key=lambda item: item[1],
        )
        preds.append(label)
    return preds


def _feature_vector(row: dict[str, object]) -> list[float]:
    return [_float(row[column]) for column in FEATURE_COLUMNS]


def _euclidean(a: list[float], b: list[float]) -> float:
    return math.sqrt(sum((x - y) ** 2 for x, y in zip(a, b)))


def _write_unlabeled_report(path: Path, daily: list[dict[str, object]]) -> None:
    lines = [
        "# Baseline Report",
        "",
        "No readiness labels were provided, so only daily features were generated.",
        "",
        f"Daily rows: {len(daily)}",
        "",
        "Add a CSV with `date,readiness_1_5` and rerun the command to evaluate readiness baselines.",
    ]
    path.write_text("\n".join(lines), encoding="utf-8")


def _write_csv(path: Path, rows: list[dict[str, object]]) -> None:
    if not rows:
        path.write_text("", encoding="utf-8")
        return
    fieldnames = list(rows[0].keys())
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def _append_float(values: list[float], raw: str | object | None) -> None:
    if raw in (None, ""):
        return
    try:
        values.append(float(raw))
    except (TypeError, ValueError):
        return


def _median_or_empty(values: object) -> float | str:
    if not values:
        return ""
    return round(float(median(values)), 4)


def _max_or_empty(values: object) -> float | str:
    if not values:
        return ""
    return round(float(max(values)), 4)


def _float(value: object) -> float:
    if value in (None, ""):
        return 0.0
    return float(value)


def _quantile(values: list[float], q: float) -> float:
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


def _is_after_label_timestamp(row: dict[str, str]) -> bool:
    features_as_of = row.get("features_as_of")
    label_timestamp = row.get("label_timestamp")
    if not features_as_of or not label_timestamp:
        return False
    try:
        return _parse_iso_datetime(features_as_of) > _parse_iso_datetime(label_timestamp)
    except (TypeError, ValueError):
        return False


def _window_local_date(row: dict[str, str]) -> str:
    local_date = (row.get("local_date") or "").strip()
    if local_date:
        return local_date
    return _parse_iso_datetime(row["window_start"]).date().isoformat()


def _parse_iso_datetime(value: str) -> datetime:
    return datetime.fromisoformat(value.replace("Z", "+00:00"))
