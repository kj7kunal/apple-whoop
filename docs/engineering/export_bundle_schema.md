# Study Export Bundle Schema

The validation companion app exports a folder bundle. A zip can be added later, but the folder shape is the contract.

## Files

```text
manifest.json
raw_samples.csv
workouts.csv
calibration_blocks.csv
calibration_segments.csv
motion_windows.csv
feature_windows.csv
readiness_labels.csv
permissions.json
```

## Compatibility Rules

- `feature_windows.csv` keeps the existing validation CLI columns.
- `readiness_labels.csv` keeps `date,readiness_1_5`.
- `date` is wake-date for readiness labels.
- Morning readiness features must use `features_as_of <= label_timestamp`.
- Calibration workouts must include `calibration_block_id` metadata.
- App-owned calibration samples must be distinguishable from normal wear and real workouts.
- `feature_windows.csv` includes `label_timestamp` when a same-day label exists so baseline analysis can drop post-label windows.

## Raw Samples

`raw_samples.csv` includes:

```text
schema_version,participant_id,ingestion_run_id,ingestion_source,
sample_id,hk_uuid,raw_type_identifier,sample_type,value,unit,
start_utc,end_utc,start_local,end_local,timezone_id,timezone_offset_minutes,
creation_date_utc,source_name,source_bundle_id,source_version,device,
metadata_json,is_deleted,deleted_at_utc,workout_id,calibration_block_id,
quality_flags_json,ingested_at
```

`workout_id` is inferred from overlapping HealthKit workouts when HealthKit does not directly join the sample to a workout. `calibration_block_id` is taken from sample/workout metadata first, then from app-recorded calibration block intervals.

## Feature Windows

`feature_windows.csv` keeps the existing validation CLI columns first, then app-export metadata:

```text
window_start,window_minutes,hr_last,hr_dt_minutes,sdnn_last,
sdnn_dt_minutes,active_energy_sum,steps_sum,is_sleep,sleep_stage,
is_workout,circadian_sin,circadian_cos,hr_density_24h,
sdnn_density_24h,sleep_minutes_24h,data_quality,window_end,
local_date,features_as_of,participant_id,available_in_production,
feature_schema_version,label_timestamp
```

## Labels

`readiness_labels.csv` includes:

```text
date,readiness_1_5,label_id,participant_id,label_timestamp,wake_time,
timezone_id,soreness_1_5,sleep_quality_1_5,stress_1_5,illness_flag,
alcohol_flag,caffeine_flag,travel_flag,late_meal_flag,notes,created_at,updated_at
```

## Calibration Blocks

`calibration_blocks.csv` includes planned and actual timing, context, status, and workout UUID. `calibration_segments.csv` stores block events such as scheduled, started, stopped, auto-stopped, skipped, abandoned, and failed. Stop events include `workout_uuid` when HealthKit returns the saved workout.

```text
event_id,calibration_block_id,event_type,timestamp,details,workout_uuid
```

## Manifest

`manifest.json` includes schema version, app build, generated time, participant pseudonym, timezone, and file list.
