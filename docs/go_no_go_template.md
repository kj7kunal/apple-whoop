# Go/No-Go Decision Template

Decision date:

Dataset:

Collection window:

## Gate 1: Data Density

Default pass threshold for a 14-day one-person study: at least 10 sleep nights, HR median density of 48+ samples/day, SDNN median density of 2+ samples/day, HR p95 gap no worse than 240 minutes, SDNN p95 gap no worse than 1,440 minutes, and 70%+ planned calibration blocks captured. Mark `Narrow` instead of `Go` if SDNN is below threshold but sleep/RHR/activity coverage is strong.

| Metric | Result | Pass/Fail |
| --- | ---: | --- |
| HR samples/day |  |  |
| SDNN samples/day |  |  |
| HR p95 gap minutes |  |  |
| SDNN p95 gap minutes |  |  |
| Sleep nights with coverage |  |  |
| Workout sessions captured |  |  |

Decision:

## Gate 2: SDNN Signal

Pass for SDNN targeting requires `R^2 >= 0.6` against chronological holdout or a clearly useful recovery model in Gate 3. If `R^2 < 0.3`, SDNN must become a sparse feature only or be removed as a target.

| Metric | Result | Pass/Fail |
| --- | ---: | --- |
| SDNN MAE |  |  |
| SDNN RMSE |  |  |
| SDNN `R^2` |  |  |
| Carry-forward improvement |  |  |

Decision:

## Gate 3: Recovery Outcome

Pass requires the personalized model to beat the best simple baseline by at least 20% on macro F1 or Spearman rank on chronological splits. Prefer 30%+ before a consumer MVP. Low-recovery recall must be at least 0.60, and false `Push` recommendations on labeled low-readiness days must be zero for the one-person validation set.

| Metric | Best baseline | Personalized model | Relative lift |
| --- | ---: | ---: | ---: |
| Accuracy |  |  |  |
| Macro F1 |  |  |  |
| Spearman rank |  |  |  |
| Low-recovery recall |  |  |  |
| False Push on low-readiness days |  |  |  |

Decision:

## Gate 4: Personalization

Pass requires the 14-day personalized window to improve recovery classification or rank correlation by 20-30% over the best baseline. A 21-day window can improve further, but the product is not viable for the initial study if it needs materially more than 14 days before becoming useful.

| Training window | Result |
| --- | ---: |
| 3 days |  |
| 7 days |  |
| 14 days |  |
| 21 days |  |

Decision:

## Gate 5: Distribution Shift And Confidence

Pass requires production-sparse inference to lose no more than 15% relative performance versus calibration-rich inputs, confidence/error correlation of at least 0.30, and abstention to reduce error by at least 20% on low-confidence windows. Missingness must abstain or mark low confidence; it must not silently default to `Push`.

| Test | Result | Pass/Fail |
| --- | ---: | --- |
| Production-sparse inference drop |  |  |
| Missingness stress test |  |  |
| Confidence/error correlation |  |  |
| Abstention error reduction |  |  |

Decision:

## Final Decision

Choose one:

- `Go`: specify watch/iPhone PoC.
- `Narrow`: morning readiness only.
- `Pivot`: use SDNN as sparse feature only.
- `Stop`: signal not strong enough.

Rationale:
