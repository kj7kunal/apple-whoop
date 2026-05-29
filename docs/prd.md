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

## Competitor Kill Switch

Bevel, Athlytic, Gentler Streak, Training Today, WHOOP, and Apple already cover large parts of the obvious Apple Watch recovery/readiness market. Do not build a consumer app if the validated product is merely another 0-100 readiness score with HRV/RHR/sleep explanations.

Stop, narrow, or pivot if:

- The personalized model fails to beat the best simple baseline by 20-30% on chronological splits.
- Low-recovery recall is poor, especially false `Push` recommendations on bad days.
- Confidence does not correlate with error, or abstention does not improve reliability.
- Performance collapses under production-like sparse Apple Watch inputs.
- SDNN is too sparse/noisy and adds little beyond sleep, RHR, activity, and subjective labels.
- Users say the app mostly tells them what sleep duration already told them.
- Bevel, Athlytic, or Apple ship credible confidence-aware abstention before this project has accuracy proof.

The project is only worth continuing if it can become validated, confidence-aware readiness: a system that proves it beats simple baselines, handles sparse signals explicitly, and knows when not to answer.

## Future App Scope After Validation

If the gates pass, build a thin watch/iPhone PoC:

- Watch: honest workout-based calibration capture.
- iPhone: HealthKit ingestion, feature store, local scoring, validation logging.
- UI: morning recommendation, confidence, drivers, strain/load, and history.
- Privacy: local-first by default with explicit export consent.
