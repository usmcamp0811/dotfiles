"""The web server's routes: the traffic, weather, wallpaper, simulation and infographics pages and their pictures, two API endpoints, and the car photos and findings that a person published."""

from __future__ import annotations

import threading
import time
from collections.abc import Callable
from importlib import resources
from pathlib import Path
from urllib.parse import urlsplit

from flask import Flask, Response, abort, jsonify, render_template, request, send_file, send_from_directory

from .findings import SITE, address, parse_file_name
from .infographics import DAILY, INFOGRAPHICS, daily_picture, daily_webp, link_preview
from .poster import read_words
from .simulation import Simulation, Unavailable
from .wallpaper import street_page

HISTORY_CACHE_SECONDS = 5 * 60
TODAY_CACHE_SECONDS = 10


class Cached:
    """Keeps a result for a while, so that visitors do not cause a database query each.

    A new key (the date, for the history) also loads the result again.
    """

    def __init__(self, load: Callable[[], dict], seconds: float) -> None:
        self._load = load
        self._seconds = seconds
        self._lock = threading.Lock()
        self._value: dict | None = None
        self._key: str | None = None
        self._expires = 0.0

    def get(self, key: str | None = None) -> dict:
        with self._lock:
            if self._value is None or key != self._key or time.monotonic() >= self._expires:
                self._value = self._load()
                self._key = key
                self._expires = time.monotonic() + self._seconds
            return self._value


def create_app(source, photos: Path | None = None, wallpaper_app: Path | None = None, simulation: Simulation | None = None) -> Flask:
    """source has history() and today(), see sources.py. photos holds the published pictures: <event_id>.jpg, the findings, see findings.py, and the daily poster, see infographics.py. wallpaper_app is the signed app. simulation answers /sidewalk-sim, see simulation.py."""
    app = Flask(__name__, static_folder=None)
    history = Cached(source.history, HISTORY_CACHE_SECONDS)
    today = Cached(source.today, TODAY_CACHE_SECONDS)

    def with_photo(car: dict) -> dict:
        name = f"{car.get('event_id')}.jpg"
        published = photos is not None and (photos / name).is_file()
        shown = {key: value for key, value in car.items() if key != "event_id"}
        return {**shown, "photo": f"photos/{name}" if published else None}

    def html(name: str) -> Response:
        response = send_file(resources.files(__package__) / "site" / name, max_age=0)
        # Files in the Nix store are all dated 1970, so a browser would keep the old page after a deploy.
        del response.headers["Last-Modified"]
        return response

    @app.get("/")
    def page() -> Response:
        # weather.dementstreet.com is this same server.
        return html("weather.html" if request.host.startswith("weather.") else "index.html")

    # The browser gets the weather from public services. The moving street of this page follows /api/history.
    @app.get("/weather", strict_slashes=False)
    def weather() -> Response:
        return html("weather.html")

    @app.get("/wallpaper", strict_slashes=False)
    def wallpaper() -> Response:
        return html("wallpaper.html")

    street = street_page((resources.files(__package__) / "site" / "weather.html").read_text(encoding="utf-8"))

    @app.get("/wallpaper/street")
    def wallpaper_street() -> Response:
        return Response(street, mimetype="text/html")

    # Built and signed by the deploy, see packages/dement-street-wallpaper/README.md.
    @app.get("/wallpaper/dement-street.apk")
    def wallpaper_download() -> Response:
        if wallpaper_app is None or not wallpaper_app.is_file():
            abort(404)
        response = send_file(
            wallpaper_app.resolve(),
            mimetype="application/vnd.android.package-archive",
            as_attachment=True,
            download_name="dement-street.apk",
        )
        # Cloudflare keeps .apk files for hours, also with max-age=0. People then install an old version.
        response.headers["Cache-Control"] = "no-store"
        return response

    def fresh(data: bytes, mimetype: str) -> Response:
        """A picture that changes every day: browsers and Cloudflare must not keep it."""
        response = Response(data, mimetype=mimetype)
        response.headers["Cache-Control"] = "no-store"
        return response

    def infographics_page(number: int | None = None) -> str:
        """The list, or the poster with this number. The poster before the first one is the last one."""
        shown = None if number is None else INFOGRAPHICS[number]
        around = {} if number is None else {"previous": INFOGRAPHICS[number - 1], "next": INFOGRAPHICS[(number + 1) % len(INFOGRAPHICS)]}
        link = f"{SITE}/infographics" + (f"/{shown.slug}" if shown else "")
        preview = f"{SITE}/infographics/{(shown or INFOGRAPHICS[0]).slug}.jpg"
        return render_template("infographics.html", posters=INFOGRAPHICS, shown=shown, link=link, preview=preview, **around)

    numbers = {poster.slug: number for number, poster in enumerate(INFOGRAPHICS)}

    @app.get("/infographics", strict_slashes=False)
    def infographics() -> str:
        return infographics_page()

    @app.get("/infographics/<slug>")
    def infographic(slug: str) -> str:
        if slug not in numbers:
            abort(404)
        return infographics_page(numbers[slug])

    @app.get("/infographics/<slug>.jpg")
    def infographic_preview(slug: str) -> Response:
        if slug not in numbers:
            abort(404)
        if slug == DAILY and (picture := daily_picture(photos)):
            return fresh(link_preview(INFOGRAPHICS[numbers[slug]], picture), "image/jpeg")
        return Response(link_preview(INFOGRAPHICS[numbers[slug]]), mimetype="image/jpeg")

    # The pages' own pictures. /photos is only for approved car photos, which are not in the package.
    @app.get("/img/<name>")
    def image(name: str) -> Response:
        width = {f"infographic-{DAILY}.webp": 2400, f"infographic-{DAILY}-small.webp": 600}.get(name)
        if width and (picture := daily_picture(photos)):
            return fresh(daily_webp(picture, width), "image/webp")
        return send_from_directory(resources.files(__package__) / "site" / "img", name)

    @app.get("/sidewalk-sim", strict_slashes=False)
    def sidewalk_sim() -> Response:
        return html("sidewalk-sim.html")

    def simulated(ask: Callable[[Simulation], bytes]) -> Response:
        """The page shows the text of "error"."""
        try:
            if simulation is None:
                raise Unavailable("The simulation does not run on this server.")
            return Response(ask(simulation), mimetype="application/json")
        except ValueError as problem:
            return jsonify(error=str(problem)), 400
        except Unavailable as problem:
            return jsonify(error=str(problem)), 503

    @app.post("/sidewalk-sim")
    def sidewalk_sim_answer() -> Response:
        if (request.content_length or 0) > 2000:
            abort(413)
        return simulated(lambda simulation: simulation.answer(request.get_json()))

    @app.get("/sidewalk-sim/<any(knobs, map):name>")
    def sidewalk_sim_file(name: str) -> Response:
        return simulated(lambda simulation: simulation.file(name))

    # The numbers behind the chart of the poster cost-of-driving.
    @app.get("/driving-and-activity-by-state.csv")
    def health_data() -> Response:
        return send_from_directory(resources.files(__package__) / "site", "driving-and-activity-by-state.csv", mimetype="text/csv", as_attachment=True)

    # A failed query is a 500 with a traceback in the journal; the page then says it has no data.
    @app.get("/api/history")
    def api_history() -> Response:
        data = history.get(today.get()["date"])
        return jsonify({**data, "fastest": [with_photo(car) for car in data["fastest"]]})

    @app.get("/api/today")
    def api_today() -> Response:
        return jsonify(today.get())

    @app.get("/photos/<name>")
    def photo(name: str) -> Response:
        if photos is None or not name.endswith(".jpg"):
            abort(404)
        response = send_from_directory(photos.resolve(), name)
        # Browsers and Cloudflare must not keep a photo that is taken off the website.
        response.headers["Cache-Control"] = "no-store"
        return response

    def published_findings() -> dict[tuple[str, str], Path]:
        """(monday, slug) -> picture, newest week first."""
        files = photos.glob("*.png") if photos is not None else ()
        found = {parsed: path for path in files if (parsed := parse_file_name(path.name))}
        return dict(sorted(found.items(), reverse=True))

    def post(key: tuple[str, str], path: Path) -> dict[str, str]:
        link = address(*key)
        return {**read_words(path), "link": link, "path": urlsplit(link).path}

    @app.get("/findings", strict_slashes=False)
    def all_findings() -> str:
        posts = [post(key, path) for key, path in published_findings().items()]
        return render_template("findings.html", posts=posts, single=False, link=f"{SITE}/findings")

    @app.get("/findings/<monday>/<slug>")
    def finding(monday: str, slug: str) -> str:
        path = published_findings().get((monday, slug)) or abort(404)
        shown = post((monday, slug), path)
        return render_template("findings.html", posts=[shown], single=True, link=shown["link"])

    @app.get("/findings/<monday>/<slug>.png")
    def finding_picture(monday: str, slug: str) -> Response:
        path = published_findings().get((monday, slug)) or abort(404)
        response = send_file(path.resolve(), mimetype="image/png")
        response.headers["Cache-Control"] = "no-store"  # as for the photos
        return response

    return app
