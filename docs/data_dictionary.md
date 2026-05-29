# Data Dictionary

## RawHealthSample

Canonical representation of an Apple Health export record.

| Field | Type | Required | Notes |
| --- | --- | --- | --- |
| `sample_type` | string | yes | Normalized type such as `heart_rate`, `hrv_sdnn`, `sleep`, `active_energy`, `steps`, `respiratory_rate`, `resting_heart_rate`, `walking_heart_rate`, `wrist_temperature`, `workout` |
| `value` | number/string | yes | Numeric value for quantities, category value for sleep/workout |
| `unit` | string | no | Health export unit |
| `start` | datetime | yes | Sample start |
| `end` | datetime | yes | Sample end |
| `source` | string | no | Health export source name |
| `device` | string | no | Health export device string |
| `metadata` | JSON object | no | Context such as heart-rate motion context |
| `ingested_at` | datetime | yes | Local ingestion timestamp |

## Study Bundle Raw Sample

The companion app export extends `RawHealthSample` with app-ingestion fields so HealthKit exports can be reproduced and audited:

| Field | Type | Notes |
| --- | --- | --- |
| `schema_version` | string | Export schema version |
| `participant_id` | string | Pseudonymous participant id |
| `ingestion_run_id` | string | Export run id |
| `hk_uuid` | string | HealthKit sample UUID |
| `raw_type_identifier` | string | Native HealthKit type identifier |
| `source_bundle_id` | string | HealthKit source bundle id |
| `source_version` | string | HealthKit source revision version |
| `creation_date_utc` | datetime/null | HealthKit creation date when available |
| `is_deleted` | integer | Deletion marker for anchored-query workflows |
| `workout_id` | string/null | Joined workout id |
| `calibration_block_id` | string/null | App-owned calibration block id |
| `quality_flags_json` | JSON object | Missingness, manual entry, source, or calibration flags |

## FeatureWindow

Fixed window used for validation and future model inputs.

| Field | Type | Notes |
| --- | --- | --- |
| `window_start` | datetime | Inclusive start |
| `window_minutes` | integer | One of 1, 5, 15, 60 |
| `hr_last` | number/null | Last observed HR before or inside window |
| `hr_dt_minutes` | number/null | Minutes since last HR |
| `sdnn_last` | number/null | Last observed SDNN before or inside window |
| `sdnn_dt_minutes` | number/null | Minutes since last SDNN |
| `active_energy_sum` | number | Sum in window |
| `steps_sum` | number | Sum in window |
| `is_sleep` | integer | Any sleep overlap |
| `sleep_stage` | string/null | Dominant stage if available |
| `is_workout` | integer | Any workout overlap |
| `circadian_sin` | number | Hour-of-day sine encoding |
| `circadian_cos` | number | Hour-of-day cosine encoding |
| `hr_density_24h` | integer | HR samples in prior 24h |
| `sdnn_density_24h` | integer | SDNN samples in prior 24h |
| `sleep_minutes_24h` | number | Sleep minutes in prior 24h |
| `data_quality` | string | `good`, `limited`, or `insufficient` |
| `features_as_of` | datetime/null | Latest timestamp allowed for leakage-safe labels |
| `available_in_production` | integer/null | Whether feature survives production-sparse masking |
| `feature_schema_version` | string/null | Feature schema version |
| `label_timestamp` | datetime/null | Same-day label timestamp, used to drop post-label windows |

## Calibration Events

`calibration_segments.csv` stores watch-to-phone event history for each calibration block.

| Field | Type | Notes |
| --- | --- | --- |
| `event_id` | string | App-generated event UUID |
| `calibration_block_id` | string | Required block UUID |
| `event_type` | string | `started`, `manual_stop`, `auto_stopped`, `skipped`, `abandoned`, or `failed` |
| `timestamp` | datetime | Watch-generated timestamp when available |
| `details` | string | Context or failure detail |
| `workout_uuid` | string/null | Saved HealthKit workout UUID on stop events |

## Prediction

| Field | Type | Notes |
| --- | --- | --- |
| `target` | string | `sdnn`, `recovery_class`, `recovery_score`, or `strain_load` |
| `value` | number/string | Prediction output |
| `confidence` | number | 0-1 confidence |
| `model_version` | string | Baseline or trained model id |
| `input_coverage` | number | 0-1 recent data coverage |
| `abstention_reason` | string/null | Reason if confidence is too low |

## Score

| Field | Type | Notes |
| --- | --- | --- |
| `date` | date | Score date |
| `recovery` | number/null | 0-100 future product score |
| `strain_load` | number/null | Daytime load proxy |
| `recommendation` | string | `Push`, `Maintain`, `Recover`, or `Insufficient data` |
| `confidence_low` | number/null | Lower confidence band |
| `confidence_high` | number/null | Upper confidence band |
| `drivers` | JSON array | Top driver explanations |
| `data_sufficiency` | string | `good`, `limited`, or `insufficient` |
