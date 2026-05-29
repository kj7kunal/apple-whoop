from __future__ import annotations

import argparse
import csv
from pathlib import Path

from .baselines import run_baseline_experiment
from .density import run_density_audit, write_audit
from .features import build_feature_windows, write_feature_windows
from .health_export import iter_health_samples, load_health_samples, sample_to_row


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(prog="recovery-validation")
    subparsers = parser.add_subparsers(dest="command", required=True)

    export_parser = subparsers.add_parser("export-samples", help="Normalize supported Apple Health samples to CSV.")
    export_parser.add_argument("export_xml")
    export_parser.add_argument("--out", required=True)

    audit_parser = subparsers.add_parser("audit", help="Audit HR/SDNN/sleep/workout sample density.")
    audit_parser.add_argument("export_xml")
    audit_parser.add_argument("--out", required=True)

    features_parser = subparsers.add_parser("features", help="Build fixed-window features from Apple Health export.")
    features_parser.add_argument("export_xml")
    features_parser.add_argument("--out", required=True)
    features_parser.add_argument("--window-minutes", type=int, default=15)

    baseline_parser = subparsers.add_parser("baselines", help="Run readiness baselines from feature windows.")
    baseline_parser.add_argument("features_csv")
    baseline_parser.add_argument("--labels")
    baseline_parser.add_argument("--out", required=True)

    args = parser.parse_args(argv)

    if args.command == "export-samples":
        _export_samples(args.export_xml, args.out)
    elif args.command == "audit":
        samples = load_health_samples(args.export_xml)
        write_audit(run_density_audit(samples), args.out)
    elif args.command == "features":
        samples = load_health_samples(args.export_xml)
        windows = build_feature_windows(samples, window_minutes=args.window_minutes)
        write_feature_windows(windows, args.out)
    elif args.command == "baselines":
        run_baseline_experiment(args.features_csv, args.out, labels_csv=args.labels)


def _export_samples(export_xml: str, out_csv: str) -> None:
    path = Path(out_csv)
    path.parent.mkdir(parents=True, exist_ok=True)
    fieldnames = [
        "sample_type",
        "value",
        "unit",
        "start",
        "end",
        "source",
        "device",
        "metadata",
        "ingested_at",
    ]
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        for sample in iter_health_samples(export_xml):
            writer.writerow(sample_to_row(sample))
