from __future__ import annotations

import csv
import tempfile
import unittest
from pathlib import Path

from recovery_validation.baselines import daily_features_from_windows, run_baseline_experiment
from recovery_validation.density import run_density_audit
from recovery_validation.features import build_feature_windows, write_feature_windows
from recovery_validation.health_export import load_health_samples


FIXTURE = Path(__file__).parent / "fixtures" / "apple_health_export.xml"
LABELS = Path(__file__).parent / "fixtures" / "readiness_labels.csv"


class ValidationCliTests(unittest.TestCase):
    def test_load_health_samples_parses_supported_records(self) -> None:
        samples = load_health_samples(FIXTURE)
        sample_types = {sample.sample_type for sample in samples}
        self.assertIn("heart_rate", sample_types)
        self.assertIn("hrv_sdnn", sample_types)
        self.assertIn("sleep", sample_types)
        self.assertIn("workout", sample_types)
        self.assertEqual(len(samples), 10)

    def test_density_audit_has_hr_and_sdnn_gaps(self) -> None:
        result = run_density_audit(load_health_samples(FIXTURE))
        gap_types = {row["sample_type"] for row in result.gap_summary}
        self.assertEqual(gap_types, {"heart_rate", "hrv_sdnn"})
        self.assertEqual(result.summary["sample_count"], 10)

    def test_feature_windows_and_baselines_write_reports(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            samples = load_health_samples(FIXTURE)
            windows = build_feature_windows(samples, window_minutes=60)
            features_csv = tmp_path / "features.csv"
            write_feature_windows(windows, features_csv)
            out_dir = tmp_path / "baselines"
            run_baseline_experiment(features_csv, out_dir, labels_csv=LABELS)
            self.assertTrue((out_dir / "daily_features.csv").exists())
            report = (out_dir / "baseline_report.md").read_text(encoding="utf-8")
            self.assertTrue(report.startswith("# Baseline Report"))

    def test_daily_features_prefer_exported_local_date(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            features_csv = Path(tmp) / "features.csv"
            _write_feature_rows(
                features_csv,
                [
                    {
                        "window_start": "2026-05-29T23:30:00+00:00",
                        "local_date": "2026-05-30",
                        "hr_last": "61",
                        "data_quality": "good",
                    }
                ],
            )

            daily = daily_features_from_windows(features_csv)

            self.assertEqual([row["date"] for row in daily], ["2026-05-30"])
            self.assertEqual(daily[0]["median_hr"], 61.0)

    def test_daily_features_filter_rows_after_label_timestamp(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            features_csv = Path(tmp) / "features.csv"
            _write_feature_rows(
                features_csv,
                [
                    {
                        "window_start": "2026-05-29T07:45:00+00:00",
                        "local_date": "2026-05-29",
                        "features_as_of": "2026-05-29T08:00:00+00:00",
                        "label_timestamp": "2026-05-29T08:30:00+00:00",
                        "hr_last": "60",
                        "data_quality": "good",
                    },
                    {
                        "window_start": "2026-05-29T08:30:00+00:00",
                        "local_date": "2026-05-29",
                        "features_as_of": "2026-05-29T08:45:00+00:00",
                        "label_timestamp": "2026-05-29T08:30:00+00:00",
                        "hr_last": "90",
                        "data_quality": "good",
                    },
                ],
            )

            daily = daily_features_from_windows(features_csv)

            self.assertEqual(len(daily), 1)
            self.assertEqual(daily[0]["median_hr"], 60.0)


def _write_feature_rows(path: Path, rows: list[dict[str, str]]) -> None:
    fieldnames = [
        "window_start",
        "local_date",
        "features_as_of",
        "label_timestamp",
        "hr_last",
        "sdnn_last",
        "sleep_minutes_24h",
        "active_energy_sum",
        "steps_sum",
        "hr_density_24h",
        "sdnn_density_24h",
        "data_quality",
    ]
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        for row in rows:
            writer.writerow(row)


if __name__ == "__main__":
    unittest.main()
