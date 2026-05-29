## Summary

## Linked Issue

## Files Changed

## Behavior Changed

## Validation Run

```text
python -m unittest discover -s tests
```

## Claim Boundary Check

- [ ] No medical diagnosis claims.
- [ ] No AFib analysis claims.
- [ ] No blood pressure, ECG, or SpO2 claims unless directly supported and validated.
- [ ] No raw PPG, raw RR interval, or continuous tachogram claims.
- [ ] No continuous-HRV claims.
- [ ] No continuous RMSSD-from-Apple-Watch claims.
- [ ] No WHOOP-equivalence claims.
- [ ] No physician, coach, clinical-device replacement, illness-detection, or safety-critical monitoring claims.
- [ ] No all-day fake-workout workflow claims.
- [ ] No raw health exports or generated artifacts committed.
- [ ] HealthKit permission strings match any added or removed HealthKit data types.

## Conflict Notes

## Handoff Notes
