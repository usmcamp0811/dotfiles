from datetime import datetime, timezone

from frigate_event_recorder.events import (
    CameraDirections,
    observation_from_message,
    travel_direction,
)

NAMES = CameraDirections(right_to_left="northbound", left_to_right="southbound")


def message(**after):
    base = {
        "id": "1607123955.475377-mxklsc",
        "camera": "driveway",
        "label": "car",
        "sub_label": None,
        "top_score": 0.9,
        "false_positive": False,
        "start_time": 1607123955.475377,
        "end_time": None,
        "box": [400, 100, 600, 200],
        "entered_zones": ["speed_trap"],
        "average_estimated_speed": 31.5,
        "velocity_angle": 180,
        "recognized_license_plate": "ABC123",
        "recognized_license_plate_score": 0.93,
        "has_snapshot": True,
        "has_clip": False,
    }
    base.update(after)
    return {"type": "update", "before": {}, "after": base}


def test_observation_fields():
    obs = observation_from_message(message())
    assert obs.event_id == "1607123955.475377-mxklsc"
    assert obs.start_time == datetime.fromtimestamp(1607123955.475377, tz=timezone.utc)
    assert obs.end_time is None
    assert obs.center_x == 500
    assert obs.average_speed == 31.5
    assert obs.velocity_angle == 180
    assert obs.license_plate == "ABC123"


def test_false_positive_is_skipped():
    assert observation_from_message(message(false_positive=True)) is None


def test_zero_speed_means_no_speed():
    obs = observation_from_message(message(average_estimated_speed=0, velocity_angle=90))
    assert obs.average_speed is None
    assert obs.velocity_angle is None


def test_sub_label_list_and_string():
    assert observation_from_message(message(sub_label=["Bob", 0.8])).sub_label == "Bob"
    assert observation_from_message(message(sub_label="Bob")).sub_label == "Bob"


def test_missing_box():
    assert observation_from_message(message(box=None)).center_x is None


def test_direction():
    assert travel_direction(600, 100, 50, NAMES) == "northbound"
    assert travel_direction(100, 600, 50, NAMES) == "southbound"
    assert travel_direction(300, 320, 50, NAMES) is None
    assert travel_direction(None, 320, 50, NAMES) is None
