# Go/No-Go Decision Template

Decision date:

Dataset:

Collection window:

## Gate 1: Data Density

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

| Metric | Result | Pass/Fail |
| --- | ---: | --- |
| SDNN MAE |  |  |
| SDNN RMSE |  |  |
| SDNN `R^2` |  |  |
| Carry-forward improvement |  |  |

Decision:

## Gate 3: Recovery Outcome

| Metric | Best baseline | Personalized model | Relative lift |
| --- | ---: | ---: | ---: |
| Accuracy |  |  |  |
| Macro F1 |  |  |  |
| Spearman rank |  |  |  |
| Low-recovery recall |  |  |  |

Decision:

## Gate 4: Personalization

| Training window | Result |
| --- | ---: |
| 3 days |  |
| 7 days |  |
| 14 days |  |
| 21 days |  |

Decision:

## Gate 5: Distribution Shift And Confidence

| Test | Result | Pass/Fail |
| --- | ---: | --- |
| Production-sparse inference drop |  |  |
| Missingness stress test |  |  |
| Confidence/error correlation |  |  |
| Abstention precision |  |  |

Decision:

## Final Decision

Choose one:

- `Go`: specify watch/iPhone PoC.
- `Narrow`: morning readiness only.
- `Pivot`: use SDNN as sparse feature only.
- `Stop`: signal not strong enough.

Rationale:
