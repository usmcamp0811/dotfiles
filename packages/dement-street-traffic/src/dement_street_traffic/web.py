"""The web server's routes: the traffic, weather and wallpaper pages and their pictures, two API endpoints and the approved photos."""

from __future__ import annotations

import threading
import time
from collections.abc import Callable
from importlib import resources
from pathlib import Path

from flask import Flask, Response, abort, jsonify, request, send_file, send_from_directory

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


def create_app(source, photos: Path | None = None, wallpaper_app: Path | None = None) -> Flask:
    """source has history() and today(), see sources.py. photos holds <event_id>.jpg files. wallpaper_app is the signed app."""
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

    # The weather page needs nothing else from this server: the browser gets the weather from public services.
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
        return send_file(
            wallpaper_app.resolve(),
            mimetype="application/vnd.android.package-archive",
            as_attachment=True,
            download_name="dement-street.apk",
            max_age=0,
        )

    # The pages' own pictures. /photos is only for approved car photos, which are not in the package.
    @app.get("/img/<name>")
    def image(name: str) -> Response:
        return send_from_directory(resources.files(__package__) / "site" / "img", name)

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

    return app
