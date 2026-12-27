"""Where the numbers come from: the frigate_events database, or the made-up sample."""

from __future__ import annotations

import json
from collections.abc import Callable
from datetime import datetime, time, timedelta
from importlib import resources
from zoneinfo import ZoneInfo

import psycopg

from .traffic import SPEED_LIMIT_MPH, Event, summarize, today_so_far

STREET_TIME_ZONE = "America/Chicago"

# reporting.observations has no license plates and no events of companion cameras
# (modules/nixos/services/media/frigate-event-recorder/README.md, "Data").
# - driveway is the only camera that sees the street reliably.
# - No direction means the object did not travel: a parked car, or a person standing still.
#   Groups that a person counted from the video (frigate.corrections) have no direction either, and are counted.
# - The zones near_side_road and far_side_road tell on which side of the road people, bicycles and dogs were. An object
#   from before these zones existed (December 27, 2026) has no side.
# - A person in the zone "visitor" came up to the house and is not street traffic.
EVENTS = """
SELECT event_id, label, start_time, end_time, direction,
       CASE speed_unit WHEN 'kph' THEN average_speed * 0.621371 ELSE average_speed END,
       CASE WHEN entered_zones @> '{near_side_road,far_side_road}' THEN 'both'
            WHEN 'near_side_road' = ANY (entered_zones) THEN 'near'
            WHEN 'far_side_road' = ANY (entered_zones) THEN 'far' END
FROM reporting.observations
WHERE camera = 'driveway'
  AND label IN ('car', 'person', 'bicycle', 'dog')
  AND (direction IS NOT NULL OR event_id LIKE 'by-hand-%%')
  AND NOT (label = 'person' AND 'visitor' = ANY (entered_zones))
  AND start_time >= %(start)s AND start_time < %(end)s
ORDER BY start_time
"""


def street_now() -> datetime:
    return datetime.now(ZoneInfo(STREET_TIME_ZONE))


class Database:
    """Reads finished events from the plate-free reporting view."""

    def __init__(self, conninfo: str, now: Callable[[], datetime] = street_now) -> None:
        self._conninfo = conninfo
        self._now = now

    def _events(self, start: datetime, end: datetime) -> list[Event]:
        # The session time zone makes psycopg return street time.
        options = f"-c TimeZone={STREET_TIME_ZONE} -c default_transaction_read_only=on"
        with psycopg.connect(self._conninfo, connect_timeout=10, options=options) as conn:
            return [Event(*row) for row in conn.execute(EVENTS, {"start": start, "end": end})]

    def _midnight(self) -> datetime:
        now = self._now()
        return datetime.combine(now.date(), time(), now.tzinfo)

    def history(self) -> dict:
        beginning = datetime(2000, 1, 1, tzinfo=ZoneInfo(STREET_TIME_ZONE))
        now = self._now()
        data = summarize(self._events(beginning, now))
        # Recording started during the first day, and today is not over: the page shows both days, but
        # leaves them out of the daily averages.
        first = [day["date"] for day in data["days"][:1]]
        return {
            "sample": False,
            "generated_at": now.isoformat(timespec="seconds"),
            "incomplete": sorted({*first, now.date().isoformat()}),
            **data,
        }

    def today(self) -> dict:
        midnight = self._midnight()
        events = self._events(midnight, midnight + timedelta(days=1))
        return today_so_far(events, midnight.date().isoformat())


class Sample:
    """Made-up numbers to show the design without a database. The page says so in a banner."""

    def __init__(self, now: Callable[[], datetime] = street_now) -> None:
        self._now = now
        self._data = json.loads(resources.files(__package__).joinpath("sample.json").read_text())

    def history(self) -> dict:
        return self._data

    def today(self) -> dict:
        """Replays the last sample day up to the current time of day, so the strip moves."""
        now = self._now()
        day = self._data["days"][-1]

        def so_far(hours: list[int]) -> int:
            return sum(hours[: now.hour]) + hours[now.hour] * now.minute // 60

        cars = so_far(day["car"])
        speeds = [
            int(mph) for by_mph in day["speed"].values() for mph, count in by_mph.items() for _ in range(count)
        ]
        fast = sum(mph > SPEED_LIMIT_MPH for mph in speeds)
        return {
            "date": now.date().isoformat(),
            "car": cars,
            "person": so_far(day["person"]),
            "bicycle": so_far(day["bicycle"]),
            "dog": day["dog"] * now.hour // 24,
            "timed": cars,
            "speeding": cars * fast // len(speeds),
            "latest": {
                "at": now.strftime("%Y-%m-%dT%H:%M"),
                "direction": "northbound",
                "mph": speeds[now.minute * 7 % len(speeds)],
            },
        }
