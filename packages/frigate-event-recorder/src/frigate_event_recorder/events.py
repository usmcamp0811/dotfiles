"""Turn a Frigate `frigate/events` MQTT message into one tracked-object row.

Frigate publishes a message when a tracked object starts (type "new"), changes zone or gets a
better snapshot ("update") and ends ("end"). Every message carries the object's full current state
in "after", so each one is stored as an upsert of the same row, keyed by the Frigate event id.
Field reference: https://docs.frigate.video/integrations/mqtt#frigateevents
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Any


@dataclass(frozen=True)
class CameraDirections:
    """What to call movement across one camera's frame.

    Frigate reports positions in image pixels, so "left" and "right" are as seen in the picture.
    """

    right_to_left: str = "right_to_left"
    left_to_right: str = "left_to_right"


@dataclass(frozen=True)
class Observation:
    """One message's view of a tracked object, ready to upsert."""

    event_id: str
    camera: str
    label: str
    sub_label: str | None
    top_score: float | None
    start_time: datetime
    end_time: datetime | None
    center_x: float | None
    entered_zones: list[str]
    average_speed: float | None
    velocity_angle: float | None
    license_plate: str | None
    license_plate_score: float | None
    has_snapshot: bool
    has_clip: bool


def _timestamp(value: Any) -> datetime | None:
    if value is None:
        return None
    return datetime.fromtimestamp(float(value), tz=timezone.utc)


def _sub_label(value: Any) -> str | None:
    # Frigate sends either null, a plain string, or [name, score].
    if isinstance(value, list):
        return str(value[0]) if value else None
    return str(value) if value else None


def _center_x(box: Any) -> float | None:
    # box is [x_min, y_min, x_max, y_max] in pixels of the detect stream.
    if not isinstance(box, list) or len(box) != 4:
        return None
    return (float(box[0]) + float(box[2])) / 2


def observation_from_message(message: dict[str, Any]) -> Observation | None:
    """Return the row for this message, or None when it must not be stored.

    Frigate marks objects it is not yet sure about as false positives; those are skipped.
    Raises KeyError or ValueError for a message without the required fields.
    """
    after = message["after"]
    if after.get("false_positive"):
        return None

    # Frigate reports 0 when the object never crossed a zone with speed estimation.
    speed = after.get("average_estimated_speed") or None
    angle = after.get("velocity_angle") if speed is not None else None

    start_time = _timestamp(after["start_time"])
    if start_time is None:
        raise ValueError("start_time is null")

    return Observation(
        event_id=str(after["id"]),
        camera=str(after["camera"]),
        label=str(after["label"]),
        sub_label=_sub_label(after.get("sub_label")),
        top_score=after.get("top_score"),
        start_time=start_time,
        end_time=_timestamp(after.get("end_time")),
        center_x=_center_x(after.get("box")),
        entered_zones=[str(zone) for zone in after.get("entered_zones") or []],
        average_speed=float(speed) if speed is not None else None,
        velocity_angle=float(angle) if angle is not None else None,
        license_plate=after.get("recognized_license_plate") or None,
        license_plate_score=after.get("recognized_license_plate_score"),
        has_snapshot=bool(after.get("has_snapshot")),
        has_clip=bool(after.get("has_clip")),
    )


def travel_direction(
    first_x: float | None,
    last_x: float | None,
    min_travel_pixels: float,
    names: CameraDirections,
) -> str | None:
    """Name the horizontal direction from the first to the last seen box centre.

    Returns None when either position is unknown or the object moved less than
    min_travel_pixels (parked cars, people standing still).
    """
    if first_x is None or last_x is None:
        return None
    travel = last_x - first_x
    if travel <= -min_travel_pixels:
        return names.right_to_left
    if travel >= min_travel_pixels:
        return names.left_to_right
    return None
