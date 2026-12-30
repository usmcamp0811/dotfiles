import csv
import io
import re
from html.parser import HTMLParser
from statistics import correlation

import pytest
from PIL import Image
from test_findings import CHRISTMAS, STREET

from dement_street_traffic.findings import file_name, findings, weeks
from dement_street_traffic.infographics import INFOGRAPHICS
from dement_street_traffic.poster import draw_poster
from dement_street_traffic.sources import Sample
from dement_street_traffic.web import create_app


class Source:
    def __init__(self):
        self.date = "2026-12-02"
        self.queries = 0

    def history(self):
        self.queries += 1
        cars = [{"event_id": name, "at": "2026-12-01T12:00", "mph": 40} for name in ("1.5-ab", "2.5-cd")]
        return {"days": [], "fastest": cars}

    def today(self):
        return {"date": self.date}


class BrokenSource(Source):
    def today(self):
        raise RuntimeError("database is down")


def test_sample_pages():
    client = create_app(Sample()).test_client()
    assert b"Dement Street" in client.get("/").data
    history = client.get("/api/history").json
    assert history["sample"] is True and history["days"]
    assert set(client.get("/api/today").json) >= {"date", "car", "person", "bicycle", "latest"}


def test_every_picture_on_the_page_is_packaged():
    client = create_app(Sample()).test_client()
    pictures = re.findall(r'src="(img/[^"]+)"', client.get("/").text)
    assert pictures
    assert all(client.get(f"/{name}").status_code == 200 for name in pictures)


def test_the_page_states_the_correlation_of_its_state_data():
    client = create_app(Sample()).test_client()
    answer = client.get("/driving-and-activity-by-state.csv")
    assert answer.mimetype == "text/csv"
    rows = [row for row in csv.DictReader(answer.text.splitlines()) if row["no_physical_activity_pct_2025"]]

    def r(rows):
        return correlation(*([float(row[name]) for row in rows] for name in ("drive_alone_pct_2025", "no_physical_activity_pct_2025")))

    page = client.get("/").text
    assert f"{len(rows)} states" in page and f"r = {r(rows):.2f} " in page
    assert f"r = {r([row for row in rows if row['abbr'] != 'NY']):.2f} for {len(rows) - 1} states" in page


class WithoutScript(HTMLParser):
    """What a crawler that runs no JavaScript reads. It ignores the "hidden" attribute, as many do."""

    def __init__(self, html):
        super().__init__()
        self.skipping, self.heading, self.text, self.headings, self.meta = [], False, "", [], {}
        self.feed(html)

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag in ("script", "style", "template"):
            self.skipping.append(tag)
        elif tag == "meta":
            self.meta[attrs.get("property") or attrs.get("name")] = attrs.get("content")
        elif tag in ("h1", "h2", "h3") and not self.skipping:
            self.heading = True
            self.headings.append("")

    def handle_endtag(self, tag):
        if self.skipping and tag == self.skipping[-1]:
            self.skipping.pop()
        elif tag in ("h1", "h2", "h3"):
            self.heading = False

    def handle_data(self, data):
        if not self.skipping:
            self.text += data
            if self.heading:
                self.headings[-1] += data


def test_the_page_is_accurate_without_javascript():
    client = create_app(Sample()).test_client()
    html = client.get("/").text
    page = WithoutScript(html)
    assert "sample data" not in page.text.lower()
    assert "What this page measures" in page.headings
    assert all(heading.strip() for heading in page.headings)
    assert "Star Market" in page.text and "Strong Towns" in page.text
    # Also for a crawler that reads templates: no heading waits for the script.
    assert not re.search(r"<h[1-3][^>]*></h", html)
    assert page.meta["og:description"] == page.meta["description"]
    picture = page.meta["og:image"].removeprefix("https://dementstreet.com")
    assert client.get(picture).status_code == 200


def test_the_weather_page_has_its_own_name_and_path():
    client = create_app(BrokenSource()).test_client()  # it does not need the database
    weather = client.get("/", headers={"Host": "weather.dementstreet.com"})
    assert weather.status_code == 200 and "<title>Dement Street weather</title>" in weather.text
    for path in ("/weather", "/weather/"):
        assert client.get(path, headers={"Host": "dementstreet.com"}).text == weather.text
    assert "weather</title>" not in client.get("/", headers={"Host": "dementstreet.com"}).text

    page = WithoutScript(weather.text)
    assert "sample" not in page.text.lower()
    assert page.headings and all(heading.strip() for heading in page.headings)
    assert page.meta["og:description"] == page.meta["description"]
    picture = page.meta["og:image"].removeprefix("https://weather.dementstreet.com")
    assert client.get(picture).status_code == 200


def test_the_wallpaper_page_offers_the_app_and_the_pictures(tmp_path):
    signed = tmp_path / "signed.apk"
    signed.write_bytes(b"PK app")
    client = create_app(BrokenSource(), wallpaper_app=signed).test_client()  # it does not need the database
    html = client.get("/wallpaper").text
    paths = set(re.findall(r'(?:src|href)="(/[^"]+)"', html))
    assert {"/wallpaper/street", "/wallpaper/dement-street.apk", "/img/wallpaper-qr.svg"} <= paths
    for path in paths:
        assert client.get(path).status_code == 200, path
    page = WithoutScript(html)
    assert page.meta["og:description"] == page.meta["description"]
    assert client.get(page.meta["og:image"].removeprefix("https://dementstreet.com")).status_code == 200

    app = client.get("/wallpaper/dement-street.apk")
    assert app.data.startswith(b"PK") and app.mimetype == "application/vnd.android.package-archive"
    assert app.headers["Cache-Control"] == "no-store"
    # Before the first signing there is no app.
    signed.unlink()
    assert client.get("/wallpaper/dement-street.apk").status_code == 404


def test_every_infographic_has_its_own_page_and_link_preview():
    client = create_app(BrokenSource()).test_client()  # it does not need the database
    listed = re.findall(r'<a href="/infographics/([^"]+)"', client.get("/infographics").text)
    assert listed == [poster.slug for poster in INFOGRAPHICS]
    for path in ("/infographics", *(f"/infographics/{slug}" for slug in listed)):
        html = client.get(path).text
        page = WithoutScript(html)
        assert page.meta["og:url"] == f"https://dementstreet.com{path}"
        assert page.meta["og:description"] == page.meta["description"]
        preview = client.get(page.meta["og:image"].removeprefix("https://dementstreet.com"))
        assert Image.open(io.BytesIO(preview.data)).size == (1200, 630)
        for link in set(re.findall(r'(?:src|href)="(/[^"]*)"', html)) - {"/"}:
            assert client.get(link).status_code == 200, link
    for slug in listed:
        for name, size in ((f"infographic-{slug}.webp", (2400, 3710)), (f"infographic-{slug}-small.webp", (600, 928))):
            picture = client.get(f"/img/{name}")
            assert picture.mimetype == "image/webp" and Image.open(io.BytesIO(picture.data)).size == size
    assert client.get("/infographics/unknown").status_code == client.get("/infographics/unknown.jpg").status_code == 404


def test_the_wallpaper_has_the_street_without_the_forecast():
    street = create_app(BrokenSource()).test_client().get("/wallpaper/street").text
    assert 'id="scene"' in street and "setScene" in street and "window.street={" in street
    # sky() needs these; the forecast has the originals.
    assert 'id="days"' in street and 'id="moon-line"' in street and "F=null" in street
    assert 'id="list"' not in street and "windy.com" not in street


def test_both_pages_calculate_the_same_sky():
    client = create_app(BrokenSource()).test_client()
    block = re.compile(r"// where the sun and moon really are.*?^window\.iss=[^\n]*\n[^\n]*", re.S | re.M)
    traffic, weather = (block.search(client.get(path).text) for path in ("/", "/weather"))
    assert traffic and weather and traffic[0] == weather[0]


def test_an_old_copy_of_the_page_is_replaced():
    client = create_app(Sample()).test_client()
    answer = client.get("/", headers={"If-Modified-Since": "Thu, 01 Jan 1970 00:00:01 GMT"})
    assert answer.status_code == 200
    assert "Last-Modified" not in answer.headers


def test_every_page_has_the_street_sign_as_its_icon():
    client = create_app(Sample()).test_client()
    for page in ("/", "/weather", "/wallpaper", "/sidewalk-sim", "/findings", "/infographics", "/infographics/walmart-walk"):
        icons = re.findall(r'<link rel="(?:icon|apple-touch-icon)"[^>]*href="([^"]+)"', client.get(page).text)
        assert icons == ["/img/street-sign.svg", "/img/touch-icon.png"], page
    assert client.get("/img/street-sign.svg").mimetype == "image/svg+xml" and client.get("/img/touch-icon.png").status_code == 200


def test_only_photos_in_the_directory_are_published(tmp_path):
    (tmp_path / "1.5-ab.jpg").write_bytes(b"jpeg")
    (tmp_path / "notes.txt").write_text("private")
    client = create_app(Source(), tmp_path).test_client()
    cars = client.get("/api/history").json["fastest"]
    assert [c["photo"] for c in cars] == ["photos/1.5-ab.jpg", None]
    assert all("event_id" not in c for c in cars)
    photo = client.get("/photos/1.5-ab.jpg")
    assert photo.data == b"jpeg" and photo.headers["Cache-Control"] == "no-store"
    assert client.get("/photos/notes.txt").status_code == 404
    assert client.get("/photos/2.5-cd.jpg").status_code == 404
    assert create_app(Source()).test_client().get("/photos/1.5-ab.jpg").status_code == 404


def test_history_is_cached_until_the_date_changes(monkeypatch):
    monkeypatch.setattr("dement_street_traffic.web.TODAY_CACHE_SECONDS", 0)
    source = Source()
    client = create_app(source).test_client()
    client.get("/api/history")
    client.get("/api/history")
    assert source.queries == 1
    source.date = "2026-12-03"
    client.get("/api/history")
    assert source.queries == 2


@pytest.mark.parametrize("path", ["/api/today", "/api/history"])
def test_a_failed_query_is_an_error_not_empty_data(path):
    assert create_app(BrokenSource()).test_client().get(path).status_code == 500


def test_a_published_finding_has_its_own_page(tmp_path):
    client = create_app(BrokenSource(), tmp_path).test_client()  # it does not need the database
    path = "/findings/2026-12-21/speeding"
    assert client.get(path).status_code == client.get(f"{path}.png").status_code == 404
    assert "Nothing is published yet" in client.get("/findings").text

    (week,) = weeks(CHRISTMAS)
    found = next(found for found in findings(week) if found.slug == "speeding")
    picture = draw_poster(found, f"https://dementstreet.com{path}", STREET)
    (tmp_path / file_name("2026-12-21", found.slug, picture)).write_bytes(picture)
    page = WithoutScript(client.get(path).text)
    assert page.headings == [found.headline]
    assert page.meta["og:url"] == f"https://dementstreet.com{path}"
    assert page.meta["og:image"] == f"https://dementstreet.com{path}.png"
    assert page.meta["og:description"] == found.text
    answer = client.get(f"{path}.png")
    assert answer.data == picture and answer.headers["Cache-Control"] == "no-store"
    assert f'href="{path}"' in client.get("/findings").text
