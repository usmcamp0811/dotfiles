"""Write one average day of the recorded traffic into site/weather.html, for the Android wallpaper.

The app cannot read the counts, so it has this copy. Run this file again now and then, see README.md. It uses only the
standard library.
"""

from __future__ import annotations

import json
import re
import sys
from collections import Counter
from pathlib import Path
from urllib.request import Request, urlopen

HISTORY = "https://dementstreet.com/api/history"
PAGE = Path(__file__).parent / "site" / "weather.html"


def average_day(history: dict) -> dict:
    """The answer of /api/history with one day in it: the average of the complete days. The speeds are totals."""
    if history["sample"]:
        raise ValueError("These are made-up numbers, not recorded days.")
    days = [day for day in history["days"] if day["date"] not in history["incomplete"]]
    if not days:
        raise ValueError("There is no complete day yet.")

    def by_hour(kind: str) -> list[float]:
        return [round(sum(day[kind][hour] for day in days) / len(days), 2) for hour in range(24)]

    speeds: Counter[int] = Counter()
    for day in days:
        for by_mph in day["speed"].values():
            speeds.update({int(mph): count for mph, count in by_mph.items()})
    return {
        "from": days[0]["date"],
        "to": days[-1]["date"],
        "limit_mph": history["limit_mph"],
        "days": [
            {
                "person": by_hour("person"),
                "bicycle": by_hour("bicycle"),
                "car": by_hour("car"),
                "dog": round(sum(day["dog"] for day in days) / len(days), 2),
                "speed": {"both": {str(mph): speeds[mph] for mph in sorted(speeds)}},
            }
        ],
    }


def with_average(page: str, average: dict) -> str:
    line = f"const AVERAGE={json.dumps(average, separators=(',', ':'))};"
    page, count = re.subn(r"^const AVERAGE=.*;$", lambda _: line, page, flags=re.M)
    if count != 1:
        raise ValueError("weather.html changed: it must have one line that starts with const AVERAGE=")
    return page


if __name__ == "__main__":
    # Cloudflare can refuse the standard name of Python.
    with urlopen(Request(HISTORY, headers={"User-Agent": "average_day.py"}), timeout=60) as answer:
        average = average_day(json.load(answer))
    PAGE.write_text(with_average(PAGE.read_text(encoding="utf-8"), average), encoding="utf-8")
    day = average["days"][0]
    print(f"{average['from']} to {average['to']}: {sum(day['car']):.0f} cars and {sum(day['person']):.0f} people on foot a day")
    print(f"changed {PAGE}", file=sys.stderr)
