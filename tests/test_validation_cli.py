from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from recovery_validation.baselines import run_baseline_experiment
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


if __name__ == "__main__":
    unittest.main()
