from __future__ import annotations

import csv
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

from recovery_validation.features import write_feature_windows


ROOT = Path(__file__).resolve().parents[1]


class CompanionScaffoldTests(unittest.TestCase):
    def test_xcodegen_project_declares_required_targets(self) -> None:
        project = (ROOT / "project.yml").read_text(encoding="utf-8")
        self.assertIn("ValidationCompanion:", project)
        self.assertIn("ValidationCompanionWatch:", project)
        self.assertIn("CODE_SIGN_ENTITLEMENTS", project)

    def test_export_schema_docs_preserve_cli_compatibility_columns(self) -> None:
        schema = (ROOT / "docs" / "engineering" / "export_bundle_schema.md").read_text(encoding="utf-8")
        self.assertIn("feature_windows.csv", schema)
        self.assertIn("readiness_labels.csv", schema)
        self.assertIn("date,readiness_1_5", schema)
        self.assertIn("calibration_block_id", schema)

    def test_app_feature_header_extends_validation_cli_header(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            features_csv = Path(tmp) / "features.csv"
            write_feature_windows([], features_csv)
            with features_csv.open(newline="", encoding="utf-8") as handle:
                cli_header = next(csv.reader(handle))

        source = (ROOT / "App" / "iOS" / "HealthKitStudyExporter.swift").read_text(encoding="utf-8")
        app_header = _swift_string_array(source, "static let featureWindowHeader")
        self.assertEqual(app_header[: len(cli_header)], cli_header)
        self.assertIn("features_as_of", app_header)
        self.assertIn("label_timestamp", app_header)

        schema = (ROOT / "docs" / "engineering" / "export_bundle_schema.md").read_text(encoding="utf-8")
        for column in app_header:
            self.assertIn(column, schema)

    def test_raw_sample_header_matches_schema_doc(self) -> None:
        source = (ROOT / "App" / "iOS" / "HealthKitStudyExporter.swift").read_text(encoding="utf-8")
        app_header = _swift_string_array(source, "private static let rawSampleHeader")
        schema = (ROOT / "docs" / "engineering" / "export_bundle_schema.md").read_text(encoding="utf-8")
        self.assertEqual(app_header[0], "schema_version")
        self.assertIn("workout_id", app_header)
        self.assertIn("calibration_block_id", app_header)
        for column in app_header:
            self.assertIn(column, schema)

    def test_claim_template_covers_forbidden_claims(self) -> None:
        template = (ROOT / ".github" / "PULL_REQUEST_TEMPLATE.md").read_text(encoding="utf-8").lower()
        for term in [
            "diagnosis",
            "afib",
            "blood pressure",
            "ecg",
            "spo2",
            "raw ppg",
            "raw rr",
            "tachogram",
            "continuous-hrv",
            "rmssd",
            "whoop",
            "physician",
            "clinical-device",
            "illness",
            "all-day fake-workout",
        ]:
            self.assertIn(term, template)

    def test_manual_matrix_is_auditable(self) -> None:
        matrix = (ROOT / "docs" / "engineering" / "manual_test_matrix.md").read_text(encoding="utf-8").lower()
        for term in ["device/os", "build", "tester", "date", "pass/fail", "evidence", "blocking notes"]:
            self.assertIn(term, matrix)

    def test_go_no_go_template_has_numeric_gate_thresholds(self) -> None:
        template = (ROOT / "docs" / "go_no_go_template.md").read_text(encoding="utf-8")
        for term in ["48+ samples/day", "2+ samples/day", "R^2 >= 0.6", "R^2 < 0.3", "20%", "0.60", "15%", "0.30"]:
            self.assertIn(term, template)

    def test_healthkit_permission_string_covers_requested_types(self) -> None:
        plist = (ROOT / "App" / "iOS" / "Info.plist").read_text(encoding="utf-8").lower()
        for term in ["heart-rate", "hrv sdnn", "sleep", "activity", "workout", "respiratory-rate", "wrist-temperature"]:
            self.assertIn(term, plist)

    def test_healthkit_entitlements_exist_for_ios_and_watch(self) -> None:
        ios = (ROOT / "App" / "iOS" / "ValidationCompanion.entitlements").read_text(encoding="utf-8")
        watch = (ROOT / "App" / "watchOS" / "ValidationCompanionWatch.entitlements").read_text(encoding="utf-8")
        self.assertIn("com.apple.developer.healthkit", ios)
        self.assertIn("com.apple.developer.healthkit", watch)

    def test_exporter_guards_double_submit_and_uses_unique_directories(self) -> None:
        source = (ROOT / "App" / "iOS" / "HealthKitStudyExporter.swift").read_text(encoding="utf-8")
        self.assertIn("isExporting", source)
        self.assertIn("Export already in progress.", source)
        self.assertIn("nanosecondTimestamp", source)
        self.assertIn("UUID().uuidString.lowercased()", source)

    def test_exporter_uses_stable_local_timestamps_and_latest_labels(self) -> None:
        source = (ROOT / "App" / "iOS" / "HealthKitStudyExporter.swift").read_text(encoding="utf-8")
        self.assertIn("studyLocalISOString", source)
        self.assertNotIn("sample.startDate.description", source)
        self.assertIn("latestLabelByDate", source)
        self.assertIn("labelTimestamp < rhs.labelTimestamp", source)

    def test_permissions_export_contains_audit_fields(self) -> None:
        source = (ROOT / "App" / "iOS" / "HealthKitStudyExporter.swift").read_text(encoding="utf-8")
        for term in [
            "read_type_authorizations",
            "share_type_authorizations",
            "authorization_status",
            "export_scope_start",
            "export_scope_end",
            "notification_authorization_status",
            "authorizationStatus(for:",
        ]:
            self.assertIn(term, source)

    def test_scheduler_uses_supplied_start_date_and_skips_past_prompts(self) -> None:
        source = (ROOT / "App" / "iOS" / "StudyNotificationScheduler.swift").read_text(encoding="utf-8")
        self.assertIn("startOfDay(for: startDate)", source)
        self.assertIn("to: studyStart", source)
        self.assertIn("triggerDate > now", source)

    def test_public_repo_has_no_committed_non_fixture_health_exports(self) -> None:
        tracked = subprocess.run(
            ["git", "ls-files"],
            cwd=ROOT,
            check=True,
            capture_output=True,
            text=True,
        ).stdout.splitlines()

        offenders: list[str] = []
        bundle_tokens = ("apple_health", "health-export", "study-bundle", "study_bundle", "validation-bundle")
        generated_csv_names = {
            "raw_samples.csv",
            "workouts.csv",
            "calibration_blocks.csv",
            "calibration_segments.csv",
            "motion_windows.csv",
            "feature_windows.csv",
            "readiness_labels.csv",
        }

        for rel_path in tracked:
            if rel_path.startswith("tests/fixtures/"):
                continue
            path = Path(rel_path)
            lower = rel_path.lower()
            if path.name == "export.xml":
                offenders.append(rel_path)
            elif any(part == "apple_health_export" for part in path.parts):
                offenders.append(rel_path)
            elif path.name in generated_csv_names:
                offenders.append(rel_path)
            elif lower.endswith(".zip") and any(token in lower for token in bundle_tokens):
                offenders.append(rel_path)
            elif any(token in lower for token in ("study-bundle-", "study_bundle_")):
                offenders.append(rel_path)

        self.assertEqual(offenders, [], "Do not commit raw health exports or study bundles outside tests/fixtures.")


def _swift_string_array(source: str, marker: str) -> list[str]:
    start = source.index(marker)
    bracket = source.index("[", start)
    depth = 0
    for index in range(bracket, len(source)):
        char = source[index]
        if char == "[":
            depth += 1
        elif char == "]":
            depth -= 1
            if depth == 0:
                return re.findall(r'"([^"]*)"', source[bracket : index + 1])
    raise AssertionError(f"Could not parse Swift array for {marker}")


if __name__ == "__main__":
    unittest.main()
