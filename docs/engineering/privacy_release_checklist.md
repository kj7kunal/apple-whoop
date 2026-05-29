# Privacy And Release Checklist

## Local Study Build

- HealthKit purpose strings are wellness/research-collection only.
- Permission inventory is current: HealthKit read/write types in code match purpose strings, onboarding copy, and export schema.
- Notification reminders are opt-in and revocable.
- The app still works for labels if HealthKit or notification permission is denied.
- No health samples, labels, or notes leave device except through explicit export.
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
