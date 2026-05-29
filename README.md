# Apple Watch Recovery Validation

This repository implements the validation-first plan for an Apple Watch recovery/readiness product. It intentionally does **not** build the consumer app yet. The first goal is to prove or falsify the thesis:

> Sparse Apple Watch heart rate, SDNN, sleep, activity, and baseline signals can infer a useful personal recovery state better than simple baselines.

## What Is Implemented

- Product requirement document: `docs/prd.md`
- Validation protocol and schedule: `docs/validation_protocol.md`
- Data contracts for analysis and future app work: `docs/data_dictionary.md`
- Claim boundaries for App Store, users, and research: `docs/do_not_claim.md`
- Apple Health export parser and analysis CLI: `recovery_validation/`
- Minimal iPhone/watchOS validation companion scaffold: `App/`

## Quick Start

Export your Apple Health data from the Health app, unzip it, then run:

```bash
python -m recovery_validation audit path/to/apple_health_export/export.xml --out artifacts/density
python -m recovery_validation features path/to/apple_health_export/export.xml --out artifacts/features.csv
python -m recovery_validation baselines artifacts/features.csv --out artifacts/baselines
```

Or run the whole validation pass:

```bash
bash scripts/run_validation.sh path/to/apple_health_export/export.xml artifacts/run-001 scripts/readiness_labels_template.csv
```

The tooling uses the Python standard library so the data-density audit can run before adding heavier modeling dependencies. The baseline experiment is deliberately simple; it is there to prevent a fancy model from hiding a weak signal.

## Companion App Scaffold

The `feature-main` branch contains a minimal XcodeGen-backed app scaffold for the 14-day collection study:

```bash
xcodegen generate
xcodebuild -project AppleWhoop.xcodeproj -scheme ValidationCompanion -destination 'generic/platform=iOS' -derivedDataPath /private/tmp/apple-whoop-derived CODE_SIGNING_ALLOWED=NO build
```

The watch app uses user-started calibration workouts only. It does not silently start workouts.

## Go/No-Go Gate

Do not build the app PoC until the validation reports show:

- HR and SDNN sample density are usable for the target segment.
- A personalized model beats carry-forward, circadian, and sleep/activity baselines by 20-30% on next-morning readiness.
- Confidence/abstention identifies low-quality days.
- Performance survives production-like sparse inputs.

## Competitor Kill Switch

Bevel, Athlytic, Gentler Streak, Training Today, WHOOP, and Apple already cover large parts of the obvious recovery/readiness surface. This project should stop or pivot if it becomes another Apple Watch readiness score with HRV/RHR/sleep drivers.

Kill or narrow the project if any of these are true:

- The personalized model fails to beat the best simple baseline by 20-30% on chronological splits.
- Low-recovery recall is poor, especially false `Push` recommendations on bad days.
- Confidence does not correlate with error, or abstention does not improve reliability.
- Performance collapses under production-like sparse Apple Watch inputs.
- SDNN is too sparse/noisy and adds little beyond sleep, RHR, activity, and subjective labels.
- Users say the app mostly tells them what sleep duration already told them.
- Bevel, Athlytic, or Apple ship credible confidence-aware abstention before this project has accuracy proof.

The only defensible wedge is validated, confidence-aware readiness: a system that proves it beats simple baselines and knows when not to answer.

## Product Direction

If validation passes, the app should start as daily recovery/readiness plus daytime strain/load guidance for Apple Watch owners. It should not claim continuous HRV, raw PPG access, AFib analysis, medical diagnosis, or WHOOP-equivalent accuracy.
