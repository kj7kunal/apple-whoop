from __future__ import annotations

import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Iterable
from xml.etree.ElementTree import iterparse

from .contracts import RawHealthSample


TYPE_MAP = {
    "HKQuantityTypeIdentifierHeartRate": "heart_rate",
    "HKQuantityTypeIdentifierHeartRateVariabilitySDNN": "hrv_sdnn",
    "HKQuantityTypeIdentifierActiveEnergyBurned": "active_energy",
    "HKQuantityTypeIdentifierStepCount": "steps",
    "HKQuantityTypeIdentifierRestingHeartRate": "resting_heart_rate",
    "HKQuantityTypeIdentifierWalkingHeartRateAverage": "walking_heart_rate",
    "HKQuantityTypeIdentifierRespiratoryRate": "respiratory_rate",
    "HKQuantityTypeIdentifierAppleSleepingWristTemperature": "wrist_temperature",
    "HKQuantityTypeIdentifierBodyTemperature": "body_temperature",
    "HKQuantityTypeIdentifierVO2Max": "vo2_max",
    "HKCategoryTypeIdentifierSleepAnalysis": "sleep",
}

QUANTITY_TYPES = {
    "heart_rate",
    "hrv_sdnn",
    "active_energy",
    "steps",
    "resting_heart_rate",
    "walking_heart_rate",
    "respiratory_rate",
    "wrist_temperature",
    "body_temperature",
    "vo2_max",
}


def parse_apple_datetime(value: str) -> datetime:
    value = value.strip()
    formats = (
        "%Y-%m-%d %H:%M:%S %z",
        "%Y-%m-%d %H:%M:%S.%f %z",
        "%Y-%m-%d %H:%M:%S",
        "%Y-%m-%d %H:%M:%S.%f",
    )
    for fmt in formats:
        try:
            parsed = datetime.strptime(value, fmt)
            if parsed.tzinfo is None:
                return parsed.replace(tzinfo=timezone.utc)
            return parsed
        except ValueError:
            continue
    raise ValueError(f"Unsupported Apple Health datetime: {value!r}")


def parse_value(value: str | None) -> float | str:
    if value is None:
        return ""
    try:
        return float(value)
    except ValueError:
        return value


def normalize_sleep_value(value: float | str) -> str:
    text = str(value)
    if text.endswith("AsleepCore"):
        return "asleep_core"
    if text.endswith("AsleepDeep"):
        return "asleep_deep"
    if text.endswith("AsleepREM"):
        return "asleep_rem"
    if text.endswith("AsleepUnspecified"):
        return "asleep_unspecified"
    if text.endswith("Awake"):
        return "awake"
    if text.endswith("InBed"):
        return "in_bed"
    return text


def iter_health_samples(export_xml: str | Path) -> Iterable[RawHealthSample]:
    """Stream supported records from an Apple Health export.xml file."""
    ingested_at = datetime.now(timezone.utc)
    path = Path(export_xml)

    for _event, elem in iterparse(path, events=("end",)):
        if elem.tag == "Record":
            sample = _record_to_sample(elem, ingested_at)
            elem.clear()
            if sample is not None:
                yield sample
        elif elem.tag == "Workout":
            sample = _workout_to_sample(elem, ingested_at)
            elem.clear()
            if sample is not None:
                yield sample
        elif elem.tag == "HealthData":
            elem.clear()


def load_health_samples(export_xml: str | Path) -> list[RawHealthSample]:
    return list(iter_health_samples(export_xml))


def _record_to_sample(elem, ingested_at: datetime) -> RawHealthSample | None:
    raw_type = elem.attrib.get("type")
    sample_type = TYPE_MAP.get(raw_type or "")
    if sample_type is None:
        return None

    start_raw = elem.attrib.get("startDate")
    end_raw = elem.attrib.get("endDate") or start_raw
    if not start_raw or not end_raw:
        return None

    value = parse_value(elem.attrib.get("value"))
    if sample_type == "sleep":
        value = normalize_sleep_value(value)

    metadata = {
        child.attrib.get("key"): child.attrib.get("value")
        for child in list(elem)
        if child.tag == "MetadataEntry" and child.attrib.get("key")
    }

    return RawHealthSample(
        sample_type=sample_type,
        value=value,
        unit=elem.attrib.get("unit"),
        start=parse_apple_datetime(start_raw),
        end=parse_apple_datetime(end_raw),
        source=elem.attrib.get("sourceName"),
        device=elem.attrib.get("device"),
        metadata=metadata,
        ingested_at=ingested_at,
    )


def _workout_to_sample(elem, ingested_at: datetime) -> RawHealthSample | None:
    start_raw = elem.attrib.get("startDate")
    end_raw = elem.attrib.get("endDate") or start_raw
    if not start_raw or not end_raw:
        return None

    metadata = dict(elem.attrib)
    activity = elem.attrib.get("workoutActivityType", "workout")
    return RawHealthSample(
        sample_type="workout",
        value=activity.replace("HKWorkoutActivityType", ""),
        unit=elem.attrib.get("durationUnit"),
        start=parse_apple_datetime(start_raw),
        end=parse_apple_datetime(end_raw),
        source=elem.attrib.get("sourceName"),
        device=elem.attrib.get("device"),
        metadata=metadata,
        ingested_at=ingested_at,
    )


def sample_to_row(sample: RawHealthSample) -> dict[str, str]:
    value = sample.value
    return {
        "sample_type": sample.sample_type,
        "value": str(value),
        "unit": sample.unit or "",
        "start": sample.start.isoformat(),
        "end": sample.end.isoformat(),
        "source": sample.source or "",
        "device": sample.device or "",
        "metadata": json.dumps(sample.metadata, sort_keys=True),
        "ingested_at": sample.ingested_at.isoformat() if sample.ingested_at else "",
    }
