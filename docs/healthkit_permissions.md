# HealthKit Permission Inventory

This is the minimum consumer-app permission plan if validation passes. The validation CLI uses Apple Health exports and does not request permissions directly.

## Read Types

Required:

- `HKQuantityTypeIdentifierHeartRate`
- `HKQuantityTypeIdentifierHeartRateVariabilitySDNN`
- `HKCategoryTypeIdentifierSleepAnalysis`
- `HKQuantityTypeIdentifierActiveEnergyBurned`
- `HKObjectType.workoutType()`
- `HKQuantityTypeIdentifierStepCount`
- `HKQuantityTypeIdentifierRestingHeartRate`
- `HKQuantityTypeIdentifierWalkingHeartRateAverage`

Optional:

- `HKQuantityTypeIdentifierRespiratoryRate`
- `HKQuantityTypeIdentifierAppleSleepingWristTemperature`
- `HKQuantityTypeIdentifierVO2Max`

## Share Types

MVP should avoid writing derived biometric claims into HealthKit. If the PoC needs to save calibration workouts, share only:

- `HKObjectType.workoutType()`

## Purpose Strings

Use plain explanations:

```text
Read heart, sleep, activity, and workout data to estimate fitness readiness and show data-quality confidence.
```

Avoid:

```text
Read health data to diagnose recovery, detect illness, or measure continuous HRV.
```

## Background Delivery

If validation passes, the iPhone app should use HealthKit background delivery through observer queries and then fetch deltas through anchored queries. The watch should only run dense collection during honest workout/calibration sessions.
