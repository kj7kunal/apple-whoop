from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime
from typing import Any


@dataclass(frozen=True)
class RawHealthSample:
    sample_type: str
    value: float | str
    unit: str | None
    start: datetime
    end: datetime
    source: str | None = None
    device: str | None = None
    metadata: dict[str, Any] = field(default_factory=dict)
    ingested_at: datetime | None = None


@dataclass(frozen=True)
class FeatureWindow:
    window_start: datetime
    window_minutes: int
    hr_last: float | None
    hr_dt_minutes: float | None
    sdnn_last: float | None
    sdnn_dt_minutes: float | None
    active_energy_sum: float
    steps_sum: float
    is_sleep: int
    sleep_stage: str | None
    is_workout: int
    circadian_sin: float
    circadian_cos: float
    hr_density_24h: int
    sdnn_density_24h: int
    sleep_minutes_24h: float
    data_quality: str


@dataclass(frozen=True)
class Prediction:
    target: str
    value: float | str
    confidence: float
    model_version: str
    input_coverage: float
    abstention_reason: str | None = None


@dataclass(frozen=True)
class Score:
    date: str
    recovery: float | None
    strain_load: float | None
    recommendation: str
    confidence_low: float | None
    confidence_high: float | None
    drivers: list[str]
    data_sufficiency: str
