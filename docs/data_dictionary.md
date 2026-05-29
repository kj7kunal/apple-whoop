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
