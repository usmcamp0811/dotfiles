"""Facts worth a post, from the counts of one week. No web code and no drawing here.

To add a kind of finding: write a function that takes a Week and returns a Finding or None, and add it to KINDS.
It returns None when the week has nothing to say, for example when two days are equally busy.

painted_walkway and one_way explain an idea instead. They have another headline each week, and the new counts, so that they
can be posted again and again.
"""

from __future__ import annotations

import hashlib
import json
import re
from collections import defaultdict
from dataclasses import asdict, dataclass
from datetime import date, timedelta

SITE = "https://dementstreet.com"
CAMERA_NOTE = "Counted by a camera on the street"
# Fewer full days than this say more about the days than about the street.
MIN_DAYS = 3
HOLIDAYS = {
    (1, 1): "New Year's Day",
    (7, 4): "the Fourth of July",
    (10, 31): "Halloween",
    (12, 24): "Christmas Eve",
    (12, 25): "Christmas Day",
    (12, 31): "New Year's Eve",
}
NUMBER_WORDS = {3: "three", 4: "four", 5: "five", 6: "six"}


@dataclass(frozen=True)
class Finding:
    """One post. The picture has the headline, then stats (value, label) or bars (label, value), then the source."""

    slug: str
    headline: str
    text: str
    source: str
    stats: tuple[tuple[str, str], ...] = ()
    bars: tuple[tuple[str, int], ...] = ()
    highlight: int | None = None
    drawing: str = ""  # what is under the words, a name of VIEWS in scene.py; "" is the street

    @property
    def digest(self) -> str:
        """Changes when anything in the post changes."""
        return hashlib.sha256(json.dumps(asdict(self)).encode()).hexdigest()


def hour_name(hour: int) -> str:
    return f"{hour % 12 or 12} {'AM' if hour < 12 else 'PM'}"


def day_name(day: date) -> str:
    return f"{day:%B} {day.day}"


def date_range(first: date, last: date) -> str:
    if first == last:
        return f"{day_name(first)}, {first.year}"
    if first.year != last.year:
        return f"{day_name(first)}, {first.year} to {day_name(last)}, {last.year}"
    end = str(last.day) if first.month == last.month else day_name(last)
    return f"{day_name(first)} to {end}, {last.year}"


class Week:
    """The full days of one week, Monday to Sunday. history is the answer of /api/history."""

    def __init__(self, monday: date, days: list[dict], history: dict) -> None:
        self.monday = monday
        self.days = days
        self.limit = history["limit_mph"]
        self.counting_since = date.fromisoformat(history["days"][0]["date"])
        self.all_days = full_days(history)

    @property
    def dates(self) -> list[date]:
        return [date.fromisoformat(day["date"]) for day in self.days]

    @property
    def complete(self) -> bool:
        return len(self.days) == 7

    @property
    def title(self) -> str:
        return date_range(self.dates[0], self.dates[-1])

    @property
    def span(self) -> str:
        return "one week" if self.complete else f"{NUMBER_WORDS[len(self.days)]} days"

    @property
    def source(self) -> str:
        return f"{CAMERA_NOTE}, {self.title}."

    def total(self, label: str) -> int:
        return sum(count(day, label) for day in self.days)

    def by_hour(self, *labels: str) -> list[int]:
        return [sum(day[label][hour] for day in self.days for label in labels) for hour in range(24)]

    def speeds(self) -> dict[int, int]:
        """Whole mph -> number of cars."""
        found: dict[int, int] = defaultdict(int)
        for day in self.days:
            for by_mph in day["speed"].values():
                for mph, cars in by_mph.items():
                    found[int(mph)] += cars
        return found


def count(day: dict, label: str) -> int:
    return day["dog"] if label == "dog" else sum(day[label])


def full_days(history: dict) -> list[dict]:
    return [day for day in history["days"] if day["date"] not in history["incomplete"]]


def weeks(history: dict) -> list[Week]:
    """Newest first."""
    by_monday: dict[date, list[dict]] = defaultdict(list)
    for day in full_days(history):
        when = date.fromisoformat(day["date"])
        by_monday[when - timedelta(days=when.weekday())].append(day)
    return [
        Week(monday, days, history)
        for monday, days in sorted(by_monday.items(), reverse=True)
        if len(days) >= MIN_DAYS
    ]


def the_most(values: list[int]) -> int | None:
    """Position of the largest value; None if it is shared or zero."""
    top = max(values)
    return values.index(top) if top and values.count(top) == 1 else None


def week_in_numbers(week: Week) -> Finding | None:
    people, bikes, cars = (week.total(label) for label in ("person", "bicycle", "car"))
    return Finding(
        "in-numbers",
        f"{week.span.capitalize()} on Dement Street",
        f"{week.span.capitalize()} on Dement Street, {week.title}: people walked by {people:,} times, "
        f"rode by {bikes:,} times, and drove by {cars:,} times.",
        week.source,
        stats=((f"{people:,}", "people walked by"), (f"{bikes:,}", "bikes rode by"), (f"{cars:,}", "cars drove by")),
    )


def busiest_day(week: Week) -> Finding | None:
    walked = [count(day, "person") for day in week.days]
    top = the_most(walked)
    if top is None:
        return None
    day = week.dates[top]
    record = len(week.all_days) > len(week.days) and walked[top] > max(
        count(other, "person") for other in week.all_days if other is not week.days[top]
    )
    since = f" That is the most in a day since the counting began on {day_name(week.counting_since)}." if record else ""
    return Finding(
        "busiest-day",
        f"{day:%A} was the busiest day for walking on Dement Street",
        f"{day:%A}, {day_name(day)} was the busiest day for walking on Dement Street: people walked by {walked[top]} times.{since}",
        f"People walking, by day. {week.source}",
        bars=tuple((f"{when:%a}", people) for when, people in zip(week.dates, walked)),
        highlight=top,
    )


def busiest_hour(week: Week) -> Finding | None:
    outside = week.by_hour("person", "bicycle")
    hour = the_most(outside)
    if hour is None:
        return None
    first, last = min(6, hour), max(21, hour)
    cars = week.by_hour("car")[hour]
    return Finding(
        "busiest-hour",
        f"Dement Street's favorite time for a walk: {hour_name(hour)}",
        f"When do people walk and bike on Dement Street? Most often in the hour after {hour_name(hour)}: {outside[hour]} times in "
        f"{week.span}. In that same hour, {cars} cars came through.",
        f"Walking and biking, by hour. {week.source}",
        bars=tuple((hour_name(h) if (h - first) % 3 == 0 else "", outside[h]) for h in range(first, last + 1)),
        highlight=hour - first,
    )


def speeding(week: Week) -> Finding | None:
    speeds = week.speeds()
    measured = sum(speeds.values())
    over = sum(cars for mph, cars in speeds.items() if mph > week.limit)
    if not over:
        return None
    share = round(100 * over / measured)
    return Finding(
        "speeding",
        f"{share}% of cars went over the {week.limit} mph limit",
        f"In {week.span} on Dement Street, {over:,} of {measured:,} cars went over the {week.limit} mph limit. That is {share}%. "
        f"The fastest went about {max(speeds)} mph.",
        f"{week.source} Speeds are estimates.",
        stats=((f"{over:,}", f"cars over {week.limit} mph"), (f"{measured:,}", "cars measured"), (f"{max(speeds)} mph", "the fastest car")),
    )


def near_a_car(week: Week) -> Finding | None:
    # The first two groups of GAP_SECONDS in traffic.py: at the same moment, and within 10 seconds.
    together = sum(day["gap"][0] for day in week.days)
    near = together + sum(day["gap"][1] for day in week.days)
    everyone = sum(sum(day["gap"]) for day in week.days)
    if near < 3:
        return None
    return Finding(
        "near-a-car",
        f"{near} times, someone here was within 10 seconds of a moving car",
        f"In {week.span}, people walked or biked by on Dement Street {everyone:,} times. {near} of those times, a moving car was there "
        "within 10 seconds. Where the sidewalk runs out, they share the same pavement.",
        week.source,
        stats=((f"{everyone:,}", "on foot or on a bike"), (str(near), "with a car within 10 seconds"), (str(together), "with a car at the same moment")),
    )


def dogs(week: Week) -> Finding | None:
    walked = week.total("dog")
    if walked < 3:
        return None
    return Finding(
        "dogs",
        f"Dogs took their people down Dement Street {walked} times",
        f"In {week.span}, dogs took their people for a walk down Dement Street {walked} times. In the same days, {week.total('car'):,} cars drove by.",
        week.source,
        stats=((str(walked), "dogs walked by"), (f"{week.total('person'):,}", "people walked by"), (f"{week.total('car'):,}", "cars drove by")),
    )


def holiday(week: Week) -> Finding | None:
    # From the end of the week: Christmas Day before Christmas Eve.
    for day, when in zip(reversed(week.days), reversed(week.dates)):
        name = HOLIDAYS.get((when.month, when.day))
        others = [other for other in week.all_days if other is not day]
        if not name or len(others) < MIN_DAYS:
            continue
        people, cars = count(day, "person"), count(day, "car")
        usual = round(sum(count(other, "car") for other in others) / len(others))
        return Finding(
            "holiday",
            f"Dement Street on {name}",
            f"On {name}, people walked by on Dement Street {people} times and {cars} cars drove by. On an average day it is {usual} cars.",
            f"{CAMERA_NOTE}. The average is of the other {len(others)} full days so far.",
            stats=((str(people), "people walked by"), (str(cars), "cars drove by"), (str(usual), "cars on an average day")),
        )
    return None


def this_week(week: Week, versions: tuple) -> tuple:
    """The next version each week."""
    return versions[week.monday.toordinal() // 7 % len(versions)]


def painted_walkway(week: Week) -> Finding | None:
    people, bikes, cars, dogs = (week.total(label) for label in ("person", "bicycle", "car", "dog"))
    if not people:
        return None
    walked, rode, drove = (f"{people:,}", "times people walked by"), (f"{bikes:,}", "times bikes rode by"), (f"{cars:,}", "times cars drove by")
    idea = (
        "A painted walkway is a strip of the road marked with paint, with posts or curb blocks to keep cars out. "
        "It gives people a place to walk until there is money for a real sidewalk."
    )
    counts = f"In {week.span}, people walked by on Dement Street {people:,} times, in the same road as {cars:,} passing cars."
    # The costs are also in site/index.html, with a link to the source.
    seattle = "On NE 110th Street in Seattle, a walking lane with paint and concrete bumpers cost $26,000. A full sidewalk was estimated at $300,000."
    headline, text, source, stats = this_week(
        week,
        (
            (
                "Paint a walkway now. Pour a sidewalk later.",
                f"{idea} {counts} Where would you want it to start?",
                week.source,
                (walked, rode, drove),
            ),
            (
                "Seattle made a protected walking lane for $26,000",
                f"{idea} {seattle} Prices here will differ. {counts} Would you like to see one here?",
                f"Costs: NE 110th Street, Streetsblog, 2018. Prices here will differ. {week.source}",
                (("$26,000", "walking lane in Seattle"), ("$300,000", "full sidewalk there, estimated"), walked),
            ),
            (
                "Who would use a painted walkway on Dement Street?",
                f"{idea} {counts} Bikes rode by {bikes:,} times, and dogs walked by {dogs:,} times. Would you use it?",
                week.source,
                (walked, rode, (f"{dogs:,}", "times dogs walked by")),
            ),
        ),
    )
    return Finding("painted-walkway", headline, text, source, stats=stats, drawing="walkway")


def one_way(week: Week) -> Finding | None:
    people, bikes, cars = (week.total(label) for label in ("person", "bicycle", "car"))
    if not people:
        return None
    idea = (
        "If cars on Dement Street only went south toward Pratt, they would need one lane instead of two. "
        "The other half of the road could be the place to walk, without widening the road or taking anyone's yard."
    )
    counts = f"In {week.span}, people walked by {people:,} times and cars drove by {cars:,} times."
    note = "This is a neighbor's idea, not a city plan, and no engineer has studied it."
    space = (("1", "lane for cars"), ("1", "side for people"), ("0", "yards taken"))
    use = ((f"{people:,}", "times people walked by"), (f"{bikes:,}", "times bikes rode by"), (f"{cars:,}", "times cars drove by"))
    headline, question, source, stats = this_week(
        week,
        (
            ("What if Dement Street were one-way?", "What would it change for you?", "", space),
            ("Two lanes for cars, none for walking. What if we split it?", "Would that be a fair split?", f" {week.source}", use),
            ("Would you trade one car lane for a place to walk?", "Would you make that trade?", f" {week.source}", use),
        ),
    )
    return Finding(
        "one-way",
        headline,
        f"{idea} {counts} {note} {question}",
        f"A neighbor's idea, not a city plan. No engineer has studied it.{source}",
        stats=stats,
        drawing="one-way",
    )


KINDS = (week_in_numbers, busiest_day, busiest_hour, speeding, near_a_car, dogs, holiday, painted_walkway, one_way)


def findings(week: Week) -> list[Finding]:
    return [found for kind in KINDS if (found := kind(week))]


def address(monday: str, slug: str) -> str:
    return f"{SITE}/findings/{monday}/{slug}"


# A published picture is one file, <monday>.<slug>.<digest>.png. Another picture has another name, so a copy job that compares
# only names and sizes does not miss a change.
FILE_NAME = re.compile(r"(\d{4}-\d\d-\d\d)\.([a-z-]+)\.[0-9a-f]{64}\.png")


def file_name(monday: str, slug: str, picture: bytes) -> str:
    return f"{monday}.{slug}.{hashlib.sha256(picture).hexdigest()}.png"


def parse_file_name(name: str) -> tuple[str, str] | None:
    """(monday, slug), or None for another kind of file."""
    match = FILE_NAME.fullmatch(name)
    return (match[1], match[2]) if match else None
