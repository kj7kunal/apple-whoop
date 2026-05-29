from __future__ import annotations

import csv
import math
from collections import deque
from datetime import datetime, timedelta
from pathlib import Path

from .contracts import FeatureWindow, RawHealthSample


def build_feature_windows(samples: list[RawHealthSample], window_minutes: int = 15) -> list[FeatureWindow]:
    if not samples:
        return []

    ordered = sorted(samples, key=lambda sample: sample.start)
    start = _floor_time(min(sample.start for sample in ordered), window_minutes)
    end = _ceil_time(max(sample.end for sample in ordered), window_minutes)

    hr_samples = [s for s in ordered if s.sample_type == "heart_rate" and isinstance(s.value, float)]
    sdnn_samples = [s for s in ordered if s.sample_type == "hrv_sdnn" and isinstance(s.value, float)]
    sleep_samples = [s for s in ordered if s.sample_type == "sleep"]
    workout_samples = [s for s in ordered if s.sample_type == "workout"]
    active_energy = [s for s in ordered if s.sample_type == "active_energy" and isinstance(s.value, float)]
    steps = [s for s in ordered if s.sample_type == "steps" and isinstance(s.value, float)]

    windows: list[FeatureWindow] = []
    last_hr: RawHealthSample | None = None
    last_sdnn: RawHealthSample | None = None
    hr_idx = 0
    sdnn_idx = 0

    current = start
    delta = timedelta(minutes=window_minutes)
    while current < end:
        window_end = current + delta

        while hr_idx < len(hr_samples) and hr_samples[hr_idx].start < window_end:
            last_hr = hr_samples[hr_idx]
            hr_idx += 1
        while sdnn_idx < len(sdnn_samples) and sdnn_samples[sdnn_idx].start < window_end:
            last_sdnn = sdnn_samples[sdnn_idx]
            sdnn_idx += 1

        hr_dt = _minutes_between(last_hr.start, current) if last_hr else None
        sdnn_dt = _minutes_between(last_sdnn.start, current) if last_sdnn else None
        active_sum = _sum_values(active_energy, current, window_end)
        steps_sum = _sum_values(steps, current, window_end)
        sleep_stage = _dominant_sleep_stage(sleep_samples, current, window_end)
        is_sleep = 1 if sleep_stage and sleep_stage.startswith("asleep") else 0
        is_workout = 1 if _overlaps_any(current, window_end, workout_samples) else 0
        hr_density_24h = _count_in_range(hr_samples, current - timedelta(hours=24), current)
        sdnn_density_24h = _count_in_range(sdnn_samples, current - timedelta(hours=24), current)
        sleep_minutes_24h = _sleep_minutes(sleep_samples, current - timedelta(hours=24), current)
        circ_sin, circ_cos = _circadian(current)
        quality = _quality(hr_dt, sdnn_dt, hr_density_24h, sdnn_density_24h)

        windows.append(
            FeatureWindow(
                window_start=current,
                window_minutes=window_minutes,
                hr_last=float(last_hr.value) if last_hr else None,
                hr_dt_minutes=hr_dt,
                sdnn_last=float(last_sdnn.value) if last_sdnn else None,
                sdnn_dt_minutes=sdnn_dt,
                active_energy_sum=round(active_sum, 4),
                steps_sum=round(steps_sum, 4),
                is_sleep=is_sleep,
                sleep_stage=sleep_stage,
                is_workout=is_workout,
                circadian_sin=circ_sin,
                circadian_cos=circ_cos,
                hr_density_24h=hr_density_24h,
                sdnn_density_24h=sdnn_density_24h,
                sleep_minutes_24h=round(sleep_minutes_24h, 2),
                data_quality=quality,
            )
        )
        current = window_end

    return windows


def write_feature_windows(windows: list[FeatureWindow], out_csv: str | Path) -> None:
    path = Path(out_csv)
    path.parent.mkdir(parents=True, exist_ok=True)
    fieldnames = [
        "window_start",
        "window_minutes",
        "hr_last",
        "hr_dt_minutes",
        "sdnn_last",
        "sdnn_dt_minutes",
        "active_energy_sum",
        "steps_sum",
        "is_sleep",
        "sleep_stage",
        "is_workout",
        "circadian_sin",
        "circadian_cos",
        "hr_density_24h",
        "sdnn_density_24h",
        "sleep_minutes_24h",
        "data_quality",
    ]
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        for window in windows:
            row = {
                "window_start": window.window_start.isoformat(),
                "window_minutes": window.window_minutes,
                "hr_last": _empty_none(window.hr_last),
                "hr_dt_minutes": _empty_none(window.hr_dt_minutes),
                "sdnn_last": _empty_none(window.sdnn_last),
                "sdnn_dt_minutes": _empty_none(window.sdnn_dt_minutes),
                "active_energy_sum": window.active_energy_sum,
                "steps_sum": window.steps_sum,
                "is_sleep": window.is_sleep,
                "sleep_stage": window.sleep_stage or "",
                "is_workout": window.is_workout,
                "circadian_sin": round(window.circadian_sin, 6),
                "circadian_cos": round(window.circadian_cos, 6),
                "hr_density_24h": window.hr_density_24h,
                "sdnn_density_24h": window.sdnn_density_24h,
                "sleep_minutes_24h": window.sleep_minutes_24h,
                "data_quality": window.data_quality,
            }
            writer.writerow(row)


def _floor_time(value: datetime, window_minutes: int) -> datetime:
    minute = (value.minute // window_minutes) * window_minutes
    return value.replace(minute=minute, second=0, microsecond=0)


def _ceil_time(value: datetime, window_minutes: int) -> datetime:
    floored = _floor_time(value, window_minutes)
    if floored == value.replace(second=0, microsecond=0):
        return floored + timedelta(minutes=window_minutes)
    return floored + timedelta(minutes=window_minutes)


def _minutes_between(start: datetime, end: datetime) -> float:
    return round(max((end - start).total_seconds() / 60.0, 0.0), 2)


def _sum_values(samples: list[RawHealthSample], start: datetime, end: datetime) -> float:
    return sum(float(sample.value) for sample in samples if start <= sample.start < end)


def _dominant_sleep_stage(samples: list[RawHealthSample], start: datetime, end: datetime) -> str | None:
    overlaps: dict[str, float] = {}
    for sample in samples:
        overlap = _overlap_minutes(start, end, sample.start, sample.end)
        if overlap <= 0:
            continue
        stage = str(sample.value)
        overlaps[stage] = overlaps.get(stage, 0.0) + overlap
    if not overlaps:
        return None
    return max(overlaps.items(), key=lambda item: item[1])[0]


def _sleep_minutes(samples: list[RawHealthSample], start: datetime, end: datetime) -> float:
    return sum(
        _overlap_minutes(start, end, sample.start, sample.end)
        for sample in samples
        if str(sample.value).startswith("asleep")
    )


def _count_in_range(samples: list[RawHealthSample], start: datetime, end: datetime) -> int:
    return sum(1 for sample in samples if start <= sample.start < end)


def _overlaps_any(start: datetime, end: datetime, samples: list[RawHealthSample]) -> bool:
    return any(_overlap_minutes(start, end, sample.start, sample.end) > 0 for sample in samples)


def _overlap_minutes(a_start: datetime, a_end: datetime, b_start: datetime, b_end: datetime) -> float:
    start = max(a_start, b_start)
    end = min(a_end, b_end)
    return max((end - start).total_seconds() / 60.0, 0.0)


def _circadian(value: datetime) -> tuple[float, float]:
    minute_of_day = value.hour * 60 + value.minute
    angle = 2 * math.pi * minute_of_day / 1440.0
    return math.sin(angle), math.cos(angle)


def _quality(hr_dt: float | None, sdnn_dt: float | None, hr_density_24h: int, sdnn_density_24h: int) -> str:
    if hr_dt is None or sdnn_dt is None:
        return "insufficient"
    if hr_dt > 180 or sdnn_dt > 1440 or hr_density_24h < 8:
        return "insufficient"
    if hr_dt > 30 or sdnn_dt > 360 or sdnn_density_24h < 2:
        return "limited"
    return "good"


def _empty_none(value: object | None) -> object:
    return "" if value is None else value
