import io
from datetime import date

import pytest
from PIL import Image

from dement_street_traffic.already_walking_here import HEIGHT, WIDTH, poster, week
from dement_street_traffic.infographics import DAILY
from dement_street_traffic.review import create_app as create_review
from dement_street_traffic.sources import Sample
from dement_street_traffic.web import create_app

WEBSITE = "10.0.0.9"


def history(last=28, people=2, **changes):
    """Counts of December 19 to `last`. The first and the last day are not complete."""

    def at_noon(count):
        return [count if hour == 12 else 0 for hour in range(24)]

    days = [
        {"date": f"2026-12-{day}", "person": at_noon(people), "bicycle": at_noon(1), "car": at_noon(200), "dog": 3} for day in range(19, last + 1)
    ]
    return {"days": days, "incomplete": ["2026-12-19", f"2026-12-{last}"], "sample": False, **changes}


class Bucket(dict):
    put = dict.__setitem__
    delete = dict.pop


def test_the_poster_has_the_last_seven_full_days():
    numbers = week(history())
    assert (numbers["first"], numbers["as_of"]) == (date(2026, 12, 21), date(2026, 12, 27))
    page = poster(numbers)
    assert "<b>14 times.</b>" in page and "about <b>2 a day.</b>" in page and "1,400" in page and "21 dogs" in page
    assert "December 21 to December 27, 2026, including Christmas" in page


def test_no_poster_of_made_up_or_missing_counts():
    gap = history()
    del gap["days"][5]
    for wrong in (history(sample=True), history(last=24), history(people=0), gap):
        with pytest.raises(ValueError):
            week(wrong)


def test_the_review_page_draws_a_poster_when_the_counts_change():
    bucket, now, drawn = Bucket(), {"counts": history()}, []

    def draw_page(html, width, height, scale):
        if "boom" in now:
            raise RuntimeError("Chromium made no picture")
        drawn.append(html)
        return Image.new("RGB", (width * scale, height * scale), (len(drawn), 0, 0))

    def names():
        # Another app each time: the old one keeps the counts for five minutes.
        client = create_review(bucket, None, None, WEBSITE, lambda: now["counts"], draw_page).test_client()
        found = client.get("/approved/", environ_base={"REMOTE_ADDR": WEBSITE}).text.split('"')[1::2]
        for name in found:
            assert client.get(f"/approved/{name}", environ_base={"REMOTE_ADDR": WEBSITE}).data == bucket[f"infographics/{name}"]
        return found

    (first,) = names()
    assert first.startswith(f"{DAILY}.2026-12-27.") and names() == [first] and len(drawn) == 1
    now["counts"] = history(last=29)
    (second,) = names()
    assert second.startswith(f"{DAILY}.2026-12-28.") and list(bucket) == [f"infographics/{second}"]
    # The last poster stays when there is no new one.
    now["counts"] = history(sample=True)
    assert names() == [second]
    now.update(counts=history(last=30), boom=True)
    assert names() == [second]


def test_the_website_shows_the_newest_poster(tmp_path):
    client = create_app(Sample(), tmp_path).test_client()
    addresses = (f"/img/infographic-{DAILY}.webp", f"/img/infographic-{DAILY}-small.webp", f"/infographics/{DAILY}.jpg")
    packaged = [client.get(address).data for address in addresses]
    for day, color in (("27", "red"), ("28", "blue")):
        Image.new("RGB", (2 * WIDTH, 2 * HEIGHT), color).save(tmp_path / f"{DAILY}.2026-12-{day}.0123.png")
    sizes = []
    for address, old in zip(addresses, packaged):
        answer = client.get(address)
        assert answer.data != old and answer.headers["Cache-Control"] == "no-store"
        picture = Image.open(io.BytesIO(answer.data))
        red, _, blue = picture.convert("RGB").getpixel((5, 5))
        assert blue > 200 > 50 > red
        sizes.append(picture.size)
    assert sizes == [(2400, 3710), (600, 928), (1200, 630)]
    assert client.get("/findings").status_code == 200  # the poster is not a finding
