import json
from importlib import resources

import pytest

from dement_street_traffic.average_day import average_day, with_average


def day(date: str, cars: int, speed: dict) -> dict:
    hours = [0] * 24
    return {"date": date, "person": hours, "bicycle": hours, "dog": cars, "car": [*hours[:12], cars, *hours[13:]], "speed": speed}


HISTORY = {
    "sample": False,
    "limit_mph": 25,
    "incomplete": ["2026-12-03"],
    "days": [
        day("2026-12-01", 10, {"northbound": {"30": 2}, "southbound": {"9": 1, "30": 1}}),
        day("2026-12-02", 21, {"northbound": {"30": 4}}),
        day("2026-12-03", 900, {"northbound": {"80": 9}}),
    ],
}


def test_the_average_has_only_complete_days():
    average = average_day(HISTORY)
    assert (average["from"], average["to"], average["limit_mph"]) == ("2026-12-01", "2026-12-02", 25)
    (only,) = average["days"]
    assert only["car"][12] == 15.5 and sum(only["car"]) == 15.5 and only["dog"] == 15.5
    assert only["speed"] == {"both": {"9": 1, "30": 7}}


def test_made_up_numbers_and_a_history_without_a_complete_day_are_refused():
    with pytest.raises(ValueError, match="made-up"):
        average_day({**HISTORY, "sample": True})
    with pytest.raises(ValueError, match="no complete day"):
        average_day({**HISTORY, "days": HISTORY["days"][2:]})


def test_the_weather_page_has_one_line_for_the_average():
    page = resources.files("dement_street_traffic").joinpath("site/weather.html").read_text(encoding="utf-8")
    changed = with_average(page, average_day(HISTORY))
    different = [new for old, new in zip(page.splitlines(), changed.splitlines(), strict=True) if old != new]
    assert len(different) == 1 and json.loads(different[0].removeprefix("const AVERAGE=").removesuffix(";")) == average_day(HISTORY)
    with pytest.raises(ValueError, match="AVERAGE"):
        with_average("", average_day(HISTORY))
