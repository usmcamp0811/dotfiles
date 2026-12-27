from datetime import date
from io import BytesIO

import pytest
from PIL import Image

from dement_street_traffic.findings import KINDS, date_range, file_name, findings, parse_file_name, weeks
from dement_street_traffic.poster import DARK, LIGHT, draw_poster, read_words


def day(when, people=0, cars=0, dogs=0, hour=9, speed=None, gap=(0, 0, 0, 0, 0)):
    def hours(number):
        return [number if h == hour else 0 for h in range(24)]

    return {"date": when, "person": hours(people), "bicycle": hours(0), "car": hours(cars), "dog": dogs, "speed": {"northbound": speed or {}}, "gap": list(gap)}


def history(days, incomplete=()):
    return {"days": days, "incomplete": list(incomplete), "limit_mph": 25}


CHRISTMAS = history(
    [
        day("2026-12-18", people=40, cars=150),
        day("2026-12-19", people=50),
        day("2026-12-23", people=20, cars=200, dogs=1, speed={"25": 3, "26": 1}, gap=(1, 1, 0, 0, 18)),
        day("2026-12-24", people=10, cars=100, dogs=1, gap=(0, 1, 0, 0, 9)),
        day("2026-12-25", people=31, cars=60, dogs=1, hour=13),
        day("2026-12-26", people=99),
    ],
    incomplete=["2026-12-19", "2026-12-26"],
)

STREET = Image.new("RGB", (1200, 1200), "#ffd13b")


def by_slug(data):
    (week,) = weeks(data)
    return {found.slug: found for found in findings(week)}


def test_every_kind_of_finding():
    found = by_slug(CHRISTMAS)
    assert len(found) == len(KINDS)
    assert "walked by 61 times" in found["in-numbers"].text and found["in-numbers"].headline.startswith("Three days")
    assert found["busiest-day"].headline.startswith("Friday")
    assert found["busiest-hour"].headline.endswith("1 PM")
    # 25 mph is not over the limit of 25.
    assert found["speeding"].headline == "25% of cars went over the 25 mph limit"
    assert found["near-a-car"].stats[1][0] == "3"
    assert "On Christmas Day, people walked by on Dement Street 31 times and 60 cars drove by. On an average day it is 150 cars." in found["holiday"].text


def test_a_tie_or_an_empty_street_is_not_a_finding():
    quiet = by_slug(history([day(f"2026-12-0{n}", people=5) for n in (7, 8, 9)]))
    assert set(quiet) == {"in-numbers", "busiest-hour"}
    assert set(by_slug(history([day(f"2026-12-0{n}") for n in (7, 8, 9)]))) == {"in-numbers"}


def test_a_record_needs_an_earlier_week():
    assert "most in a day" not in by_slug(CHRISTMAS)["busiest-day"].text
    earlier = [day("2026-12-18", people=29)]
    text = by_slug(history(earlier + CHRISTMAS["days"][1:], CHRISTMAS["incomplete"]))["busiest-day"].text
    assert "since the counting began on December 18" in text


def test_a_week_needs_three_full_days():
    assert weeks(history([day("2026-12-07"), day("2026-12-08")])) == []


def test_date_range():
    assert date_range(date(2026, 12, 21), date(2026, 12, 27)) == "December 21 to 27, 2026"
    assert date_range(date(2027, 1, 25), date(2027, 1, 31)) == "January 25 to 31, 2027"
    assert date_range(date(2026, 12, 28), date(2027, 1, 3)) == "December 28, 2026 to January 3, 2027"


def test_another_picture_gives_another_file_name():
    one, two = (file_name("2026-12-21", "a-b", picture) for picture in (b"1", b"2"))
    assert one != two
    assert parse_file_name(one) == ("2026-12-21", "a-b")
    assert parse_file_name("1.5-ab.jpg") is None


@pytest.mark.parametrize("found", findings(weeks(CHRISTMAS)[0]), ids=lambda found: found.slug)
def test_the_picture_has_the_words_of_the_post(found):
    data = draw_poster(found, "https://dementstreet.com/findings/2026-12-21/" + found.slug, STREET)
    assert Image.open(BytesIO(data)).size == (1200, 1200)
    assert read_words(BytesIO(data)) == {"headline": found.headline, "text": found.text, "source": found.source}


@pytest.mark.parametrize(("sky", "ink"), [("#ffd13b", DARK), ("#1c1a35", LIGHT)])
def test_the_text_is_readable_on_the_sky(sky, ink):
    data = draw_poster(findings(weeks(CHRISTMAS)[0])[0], "https://dementstreet.com", Image.new("RGB", (1200, 1200), sky))
    assert Image.open(BytesIO(data)).getpixel((600, 402)) == ink  # the line under the headline
