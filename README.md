# Apple Watch Recovery Validation

This repository implements the validation-first plan for an Apple Watch recovery/readiness product. It intentionally does **not** build the consumer app yet. The first goal is to prove or falsify the thesis:

> Sparse Apple Watch heart rate, SDNN, sleep, activity, and baseline signals can infer a useful personal recovery state better than simple baselines.

## What Is Implemented

- Product requirement document: `docs/prd.md`
- Validation protocol and schedule: `docs/validation_protocol.md`
- Data contracts for analysis and future app work: `docs/data_dictionary.md`
- Claim boundaries for App Store, users, and research: `docs/do_not_claim.md`
- Apple Health export parser and analysis CLI: `recovery_validation/`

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

## Go/No-Go Gate

Do not build the app PoC until the validation reports show:

- HR and SDNN sample density are usable for the target segment.
- A personalized model beats carry-forward, circadian, and sleep/activity baselines by 20-30% on next-morning readiness.
- Confidence/abstention identifies low-quality days.
- Performance survives production-like sparse inputs.

## Product Direction

If validation passes, the app should start as daily recovery/readiness plus daytime strain/load guidance for Apple Watch owners. It should not claim continuous HRV, raw PPG access, AFib analysis, medical diagnosis, or WHOOP-equivalent accuracy.
