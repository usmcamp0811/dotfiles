"""Turns tracked objects into the numbers on the page. No database and no web code here."""

from __future__ import annotations

from bisect import bisect_left, bisect_right
from collections import Counter, defaultdict
from collections.abc import Iterable
from dataclasses import dataclass
from datetime import datetime

SPEED_LIMIT_MPH = 25

# A rider is tracked as a bicycle and as a person. Two such objects that go the same way, overlap
# and start at most this many seconds apart are one rider, counted as a bicycle.
RIDER_START_SECONDS = 5

# A car that parks in view keeps one long event, and nothing records when it moved. Only cars that
# were in view for at most this long are used as "moving cars" near a person.
PASSING_CAR_SECONDS = 60

# Upper bounds of the first gap groups on the page; the last group is everything beyond.
GAP_SECONDS = (0, 10, 60, 300)

# The side of the road, seen from the camera, that has the lane of each direction. Cars have no zones for the sides:
# one that moves over to pass somebody still counts in its own lane.
LANE = {"northbound": "far", "southbound": "near"}

# The page lists this many cars. It filters by date range, so each day must supply that many.
FASTEST_PER_DAY = 6
SHARED_PER_DAY = 7


@dataclass(frozen=True)
class Event:
    """One object that moved through the picture. start and end are in the street's time zone."""

    event_id: str
    label: str
    start: datetime
    end: datetime
    direction: str | None  # None: counted by hand from the video, already one event per rider
    mph: float | None = None
    side: str | None = None  # of the road: near, far, both (crossed it, or walked near the middle), or not known

    # Epoch seconds: subtracting local datetimes is an hour wrong across a clock change.
    @property
    def start_seconds(self) -> float:
        return self.start.timestamp()

    @property
    def end_seconds(self) -> float:
        return self.end.timestamp()

    @property
    def speeding(self) -> bool:
        return self.mph is not None and int(self.mph) > SPEED_LIMIT_MPH


def seconds_apart(a: Event, b: Event) -> float:
    """Time between two events; 0 when both objects were in view at the same moment."""
    return max(0.0, a.start_seconds - b.end_seconds, b.start_seconds - a.end_seconds)


def without_riders(events: Iterable[Event]) -> list[Event]:
    """Drop the person event that belongs to each bicycle event."""
    events = sorted(events, key=lambda e: e.start_seconds)
    people = [e for e in events if e.label == "person" and e.direction]
    starts = [p.start_seconds for p in people]
    riders: set[str] = set()
    for bike in (e for e in events if e.label == "bicycle" and e.direction):
        first = bisect_left(starts, bike.start_seconds - RIDER_START_SECONDS)
        last = bisect_right(starts, bike.start_seconds + RIDER_START_SECONDS)
        candidates = [
            p
            for p in people[first:last]
            if p.event_id not in riders and p.direction == bike.direction and seconds_apart(p, bike) == 0
        ]
        if candidates:
            rider = min(candidates, key=lambda p: abs(p.start_seconds - bike.start_seconds))
            riders.add(rider.event_id)
    return [e for e in events if e.event_id not in riders]


def _gap_group(seconds: float) -> int:
    return next((i for i, limit in enumerate(GAP_SECONDS) if seconds <= limit), len(GAP_SECONDS))


def _empty_day(date: str) -> dict:
    return {
        "date": date,
        "car": [0] * 24,
        "person": [0] * 24,
        "bicycle": [0] * 24,
        "dog": 0,
        "speed": {},
        "gap": [0] * (len(GAP_SECONDS) + 1),
        "together": [0] * 24,
        # People on foot and on bikes with a known side.
        "side": {"near": 0, "far": 0, "both": 0},
        # Those of "together" who kept to one side: was a car in the lane on their side, or only in the other lane?
        "lane": {"same": 0, "other": 0},
    }


def summarize(events: Iterable[Event]) -> dict:
    """The page's history: one entry per day with traffic, the fastest cars and shared moments."""
    events = without_riders(events)
    days: dict[str, dict] = {}
    speeds: dict[str, dict[str, Counter]] = defaultdict(lambda: defaultdict(Counter))
    speeders: dict[str, list[Event]] = defaultdict(list)

    for e in events:
        date = e.start.date().isoformat()
        day = days.setdefault(date, _empty_day(date))
        if e.label == "dog":
            day["dog"] += 1
        else:
            day[e.label][e.start.hour] += 1
        if e.label == "car" and e.mph is not None:
            speeds[date][e.direction][int(e.mph)] += 1
            if e.speeding:
                speeders[date].append(e)

    shared = _near_cars(events, days)

    for date, directions in speeds.items():
        days[date]["speed"] = {
            direction: {str(mph): count for mph, count in sorted(counts.items())}
            for direction, counts in sorted(directions.items())
        }

    return {
        "limit_mph": SPEED_LIMIT_MPH,
        "days": [days[date] for date in sorted(days)],
        "fastest": [
            {
                "event_id": e.event_id,
                "at": e.start.strftime("%Y-%m-%dT%H:%M"),
                "direction": e.direction,
                "mph": round(e.mph, 1),
            }
            for date in sorted(speeders)
            for e in sorted(speeders[date], key=lambda e: -e.mph)[:FASTEST_PER_DAY]
        ],
        "shared": shared,
    }


def _near_cars(events: list[Event], days: dict[str, dict]) -> list[dict]:
    """Fill each day's gap, together, side and lane counts; return the fastest cars that passed someone."""
    cars = [
        e for e in events if e.label == "car" and e.end_seconds - e.start_seconds <= PASSING_CAR_SECONDS
    ]
    starts = [c.start_seconds for c in cars]
    # Car event id -> (car, who was there). A car that passes two people is listed once.
    met: dict[str, tuple[Event, Event]] = {}

    for walker in (e for e in events if e.label in ("person", "bicycle")):
        first = bisect_left(starts, walker.start_seconds - GAP_SECONDS[-1] - PASSING_CAR_SECONDS)
        last = bisect_right(starts, walker.end_seconds + GAP_SECONDS[-1])
        near = cars[first:last]
        group = _gap_group(min((seconds_apart(walker, c) for c in near), default=float("inf")))
        day = days[walker.start.date().isoformat()]
        day["gap"][group] += 1
        if walker.side:
            day["side"][walker.side] += 1
        if group == 0:
            day["together"][walker.start.hour] += 1
            if walker.side in LANE.values():
                lanes = {LANE.get(c.direction) for c in near if seconds_apart(walker, c) == 0}
                day["lane"]["same" if walker.side in lanes else "other"] += 1
        for car in near:
            if car.mph is not None and seconds_apart(walker, car) == 0:
                met.setdefault(car.event_id, (car, walker))

    per_day: dict[str, list[dict]] = defaultdict(list)
    for car, walker in sorted(met.values(), key=lambda pair: -pair[0].mph):
        date = car.start.date().isoformat()
        if len(per_day[date]) < SHARED_PER_DAY:
            # To the hour only, to protect the person.
            per_day[date].append(
                {"date": date, "hour": car.start.hour, "who": walker.label, "mph": round(car.mph)}
            )
    return [row for date in sorted(per_day) for row in per_day[date]]


def today_so_far(events: Iterable[Event], date: str) -> dict:
    """The live strip: today's counts and the latest car with a speed reading."""
    events = without_riders(events)
    counts = Counter(e.label for e in events)
    timed = [e for e in events if e.label == "car" and e.mph is not None]
    latest = max(timed, key=lambda e: e.end_seconds, default=None)
    return {
        "date": date,
        "car": counts["car"],
        "person": counts["person"],
        "bicycle": counts["bicycle"],
        "dog": counts["dog"],
        "timed": len(timed),
        "speeding": sum(e.speeding for e in timed),
        "latest": latest
        and {
            "at": latest.start.strftime("%Y-%m-%dT%H:%M"),
            "direction": latest.direction,
            "mph": round(latest.mph, 1),
        },
    }
