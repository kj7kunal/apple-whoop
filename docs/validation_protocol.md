# Validation Protocol

## Thesis

Sparse Apple Watch observations contain enough information to infer a useful latent recovery state for a specific person.

The first validation target is morning readiness, not dense HRV. HRV SDNN is a sparse and noisy input/label, not the product.

## Study Design

### Phase 0: Setup

Dates: May 29-June 2, 2026

Deliverables:

- Apple Health export path and local storage location.
- Subjective readiness label format.
- Optional comparison source: WHOOP, Oura, Polar H10, or manual journal.
- "Do not claim" checklist.
- Baseline model list.

### Phase 1: One-Person Data Collection

Dates: June 3-June 16, 2026

Collect:

- Normal Apple Watch wear.
- Overnight sleep.
- Normal workouts.
- Optional controlled `Other Workout` calibration blocks.
- Daily subjective readiness label within 30 minutes of waking.

Daily label:

```text
date, readiness_1_5, soreness_1_5, sleep_quality_1_5, stress_1_5, illness_flag, alcohol_flag, notes
```

### Phase 2: Density And Quality Audit

Dates: June 17-June 24, 2026

Metrics:

- HR samples/day.
- SDNN samples/day.
- p50/p95 gap minutes for HR and SDNN.
- Samples by context: sleep, workout, normal waking day.
- Sleep-stage coverage.
- Workout coverage.
- Stale-signal windows at 1/5/15/60-minute grids.

Decision:

- If SDNN is too sparse, use SDNN only as a feature and focus on recovery labels.
- If HR gaps are pathological, stop app work and re-evaluate acquisition strategy.

### Phase 3: Baseline Modeling

Dates: June 25-July 8, 2026

Baselines:

- Carry-forward SDNN/readiness.
- Circadian median by time-of-day.
- Sleep/RHR/activity-only readiness.
- Population/no-personalization proxy.
- Personalized tabular model.

Metrics:

- SDNN `R^2`, MAE, RMSE.
- Recovery class accuracy.
- Macro F1 for low/normal/high recovery.
- Spearman rank correlation with subjective readiness.
- Brier score or calibration error for confidence.

Gates:

- Pivot away from SDNN target if `R^2 < 0.3`.
- Continue SDNN research if `R^2 > 0.6`.
- Proceed to app PoC only if recovery prediction beats the best baseline by 20-30%.

### Phase 4: Stress Tests

Run before app PoC:

- Missingness at 10%, 20%, 35%, and 60%.
- Train with calibration-rich features; infer with production-available features only.
- Compare 3, 7, 14, and 21-day personal training windows.
- Confirm confidence declines when errors increase.

## Schedule

| Dates | Work | Exit Criteria |
| --- | --- | --- |
| May 29-June 2, 2026 | Protocol, data dictionary, permissions, labels | Ready to collect data |
| June 3-June 16, 2026 | One-person collection | 14 days of Health export plus labels |
| June 17-June 24, 2026 | Density report | HR/SDNN viability decision |
| June 25-July 8, 2026 | Baselines and personalization | Go/no-go on thesis |
| July 9-July 22, 2026 | Thin PoC spec if gates pass | App architecture only after proof |
| July 23-August 12, 2026 | 5-10 person pilot | Utility, lift, and confidence evidence |
| August 13-August 21, 2026 | MVP PRD revision | Product scope based on data |

## Required Reports

- `density_summary.csv`
- `gap_summary.csv`
- `daily_context_counts.csv`
- `feature_windows.csv`
- `baseline_report.md`
- `go_no_go.md`
