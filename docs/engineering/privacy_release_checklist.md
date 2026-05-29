# Privacy And Release Checklist

## Local Study Build

- HealthKit purpose strings are wellness/research-collection only.
- Permission inventory is current: HealthKit read/write types in code match purpose strings, onboarding copy, and export schema.
- Notification reminders are opt-in and revocable.
- The app still works for labels if HealthKit or notification permission is denied.
- No health samples, labels, or notes leave device except through explicit export.
- Local study files are excluded from device backups unless the pilot consent text explicitly allows backup.
- Local study files use explicit iOS data protection suitable for health-adjacent research data.
- The app has an erase-local-study-data control that deletes labels, calibration blocks, events, cached exports, and any temporary bundles.
- Export flow shows a final confirmation that the bundle can contain raw health samples, notes, device/source metadata, timestamps, and timezone data.
- Export flow gives the participant a cleanup path after sharing or canceling the share sheet.
- Logs do not print health values.
- No analytics SDKs or ad SDKs are included.

## Claims

Every app screen, notification, README, TestFlight note, and App Store field must avoid:

- Medical diagnosis.
- AFib analysis.
- Blood pressure, ECG, or SpO2 unless directly supported and validated.
- Raw PPG, raw RR intervals, or continuous tachograms.
- Continuous HRV.
- Continuous RMSSD from Apple Watch HealthKit.
- WHOOP-equivalent accuracy.
- Illness detection.
- Physician, coach, or clinical-device replacement.
- All-day fake workouts as a normal consumer workflow.
- Safety-critical monitoring.

## TestFlight Readiness

- Physical paired iPhone and Apple Watch smoke test passes.
- HealthKit entitlements and provisioning are verified.
- Beta notes disclose HealthKit and notification use.
- Feedback email/support path exists.
- Pilot consent text covers purpose, handled data, retention, withdrawal, and contact.

## App Store Readiness

This project is not App Store-ready until validation passes the repo kill-switch gates and a 5-10 person pilot shows useful, reliable, confidence-aware readiness behavior.
