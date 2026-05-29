# Product Requirement Document: Apple Watch Recovery Validation

## Summary

Build a confidence-aware Apple Watch recovery app only if validation proves the core thesis: sparse Apple Watch HR, SDNN, sleep, activity, and baseline data can infer useful readiness better than simple baselines. The product is not a WHOOP clone, medical monitor, or continuous-HRV reconstruction tool.

The immediate deliverable is a validation system:

- Parse Apple Health exports.
- Audit HR, SDNN, sleep, activity, and workout data density.
- Build production-like sparse feature windows.
- Run baseline readiness experiments.
- Produce go/no-go reports before any app PoC.

## Target User

Apple Watch owners who want a simple answer to:

- Should I train today?
- Am I recovered enough to push?
- Am I accumulating too much load?

They do not want to wear another device, and they value Apple-native privacy and low friction.

## Core Product Outputs

The eventual MVP should expose:

- Morning readiness score.
- `Push`, `Maintain`, or `Recover` recommendation.
- Confidence band and data sufficiency state.
- Top three driver explanations.
- Daytime strain/load estimate.
- Optional subjective readiness and journal tags for validation and personalization.

## Inputs

Required first-pass inputs:

- Heart rate.
- HRV SDNN.
- Sleep stages.
- Active energy.
- Workouts.
- Resting and walking heart rate, when present.
- Steps, when present.

Optional inputs:

- Respiratory rate.
- Wrist temperature.
- VO2 max/cardio fitness.
- User readiness labels.
- User journal tags such as illness, alcohol, caffeine, travel, soreness, and stress.
- WHOOP/Oura/Polar H10 comparison data if available.

## Non-Goals

The product must not claim:

- Medical diagnosis.
- AFib detection or analysis.
- Raw PPG/RR/tachogram access.
- Continuous HRV.
- WHOOP-equivalent accuracy.
- That all-day fake workouts are required or recommended for consumer use.

## Validation Success Criteria

Proceed to app PoC only if:

- HR and SDNN data density is sufficient for a meaningful recovery product.
- Recovery prediction beats carry-forward, circadian, sleep/RHR/activity-only, and population baselines.
- The 14-day personalized model improves recovery classification or rank correlation by at least 20-30% over the best baseline.
- Confidence/abstention reliably identifies poor-quality days.
- The model survives production-like sparse inputs after removing calibration-only motion features.

## Future App Scope After Validation

If the gates pass, build a thin watch/iPhone PoC:

- Watch: honest workout-based calibration capture.
- iPhone: HealthKit ingestion, feature store, local scoring, validation logging.
- UI: morning recommendation, confidence, drivers, strain/load, and history.
- Privacy: local-first by default with explicit export consent.
