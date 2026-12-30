"""The review pages: a person publishes the archived car pictures, and posts for social media. Only for the home network.

The bucket is the only state. A daily job on the camera host writes the first three objects of a car:

    <event_id>/driveway.jpg, <event_id>/driveway_ptz.jpg   pictures, not checked
    <event_id>/event.json                                  time and speed
    <event_id>/published.jpg                               public: the car, with everything else blurred
    <event_id>/rejected                                    empty; a person rejected the car

The posts are made from the counts of the public website, see findings.py. Only a published one is stored:

    findings/<monday>.<slug>.<digest>.png                  public: the picture, with the words of the post in it

The poster "We're already walking here" is published without a person, because it has only counts that are already public:

    infographics/already-walking-here.<last day>.<digest>.png   public: the poster of the last seven full days

The pictures for the Facebook page (page_pictures.py) are only downloaded, never stored.
"""

from __future__ import annotations

import argparse
import json
import logging
import re
import threading
from collections import defaultdict
from collections.abc import Callable
from datetime import date, datetime, timedelta
from functools import lru_cache
from io import BytesIO
from urllib.parse import urlencode, urlsplit
from urllib.request import Request, urlopen
from zoneinfo import ZoneInfo

import boto3
import waitress
from botocore.config import Config
from flask import Flask, Response, abort, redirect, render_template, request, url_for
from PIL.Image import Image

from . import already_walking_here
from .cutout import Cutout, NoCar
from .findings import SITE, Finding, address, date_range, file_name, findings, parse_file_name, weeks
from .infographics import daily_file_name
from .page_pictures import PROFILES, WORDS, draw_cover, draw_sign, first_words, png
from .poster import draw_poster, read_words
from .scene import COVER, TIMES, VIEWS, WEATHER, Camera, Scene, View, first_scene, profile_view
from .sources import STREET_TIME_ZONE
from .web import HISTORY_CACHE_SECONDS, Cached

PICTURES = {"driveway.jpg": "Driveway", "driveway_ptz.jpg": "Closer lens"}
CARS_PER_PAGE = 30
EVENT_ID = re.compile(r"[\w.-]+")

log = logging.getLogger(__name__)


class Bucket:
    """An S3 bucket. boto3 reads AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY from the environment."""

    def __init__(self, endpoint: str, name: str) -> None:
        # Garage does not need the checksums that newer versions of boto3 add to each request.
        config = Config(
            s3={"addressing_style": "path"},
            request_checksum_calculation="when_required",
            response_checksum_validation="when_required",
        )
        self._s3 = boto3.client("s3", endpoint_url=endpoint, region_name="garage", config=config)
        self._name = name

    def keys(self) -> list[str]:
        pages = self._s3.get_paginator("list_objects_v2").paginate(Bucket=self._name)
        return [item["Key"] for page in pages for item in page.get("Contents", [])]

    def get(self, key: str) -> bytes:
        return self._s3.get_object(Bucket=self._name, Key=key)["Body"].read()

    def put(self, key: str, data: bytes) -> None:
        self._s3.put_object(Bucket=self._name, Key=key, Body=data)

    def delete(self, key: str) -> None:
        self._s3.delete_object(Bucket=self._name, Key=key)


def fetch_history() -> dict:
    # Cloudflare refuses the default user agent of Python.
    with urlopen(Request(f"{SITE}/api/history", headers={"User-Agent": "dement-street-review"}), timeout=30) as answer:
        return json.load(answer)


def create_app(
    bucket,
    cut_out: Callable[[bytes], bytes],
    take_picture: Callable[[Scene, View], Image],
    website: str | None = None,
    read_history: Callable[[], dict] = fetch_history,
    draw_page: Callable[[str, int, int, int], Image] | None = None,
) -> Flask:
    """cut_out makes the public version of a car picture, see cutout.py. website is the address of the public website's host.
    It gets the published pictures and nothing else. take_picture draws the street, see scene.py. read_history gives the counts for the posts.
    draw_page makes a picture of HTML with a width, height and scale, for the daily poster. Without it there is no daily poster."""
    app = Flask(__name__, static_folder=None)

    @lru_cache(maxsize=None)  # event.json never changes
    def event(event_id: str) -> dict:
        data = json.loads(bucket.get(f"{event_id}/event.json"))
        at = datetime.fromtimestamp(data["start_time"], ZoneInfo(STREET_TIME_ZONE))
        return {"id": event_id, "mph": data["mph"], "at": at}

    @lru_cache(maxsize=200)
    def public_version(event_id: str, name: str) -> bytes:
        return cut_out(bucket.get(f"{event_id}/{name}"))

    history = Cached(read_history, HISTORY_CACHE_SECONDS)

    @lru_cache(maxsize=100)
    def poster(finding: Finding, link: str, scene: Scene) -> bytes:
        return draw_poster(finding, link, take_picture(scene, VIEWS[finding.drawing]))

    def chosen_scene(day: str, choice) -> Scene:
        """choice is the query of a preview, or the form that publishes it: both have the same fields."""
        try:
            return Scene(choice["weather"], choice["time"], int(choice["people"]), day)
        except ValueError:
            abort(400)

    @lru_cache(maxsize=None)  # another content has another name
    def words(name: str) -> dict[str, str]:
        return read_words(BytesIO(bucket.get(f"findings/{name}")))

    def published_findings() -> dict[tuple[str, str], str]:
        """(monday, slug) -> file name."""
        names = [key.removeprefix("findings/") for key in bucket.keys() if key.startswith("findings/")]
        return {parsed: name for name in names if (parsed := parse_file_name(name))}

    def candidate(monday: str, slug: str) -> Finding:
        for week in weeks(history.get()):
            for finding in findings(week):
                if (str(week.monday), finding.slug) == (monday, slug):
                    return finding
        abort(404)

    def cars() -> dict[str, set[str]]:
        found = defaultdict(set)
        for key in bucket.keys():
            event_id, _, name = key.partition("/")
            found[event_id].add(name)
        return {event_id: names for event_id, names in found.items() if "event.json" in names}

    def status(names: set[str]) -> str:
        if "published.jpg" in names:
            return "published"
        return "rejected" if "rejected" in names else "waiting"

    @app.before_request
    def check_sender() -> None:
        if request.remote_addr == website and request.endpoint not in ("approved", "approved_picture", "approved_finding"):
            abort(403)
        # A page on another site must not be able to press the buttons through a visitor's browser.
        # Only the host is compared: Traefik ends HTTPS, so the scheme differs here.
        if request.method == "POST" and urlsplit(request.headers.get("Origin", "")).netloc != request.host:
            abort(403)

    @app.get("/")
    def page() -> str:
        show = request.args.get("show", "waiting")
        by_status = {"waiting": [], "published": [], "rejected": []}
        if show not in by_status:
            abort(404)
        for event_id, names in cars().items():
            by_status[status(names)].append({**event(event_id), "names": names})
        fastest = sorted(by_status[show], key=lambda car: -car["mph"])
        return render_template(
            "review.html",
            show=show,
            counts={name: len(found) for name, found in by_status.items()},
            cars=fastest[:CARS_PER_PAGE],
            pictures=PICTURES,
        )

    @app.get("/picture/<event_id>/<name>")
    def picture(event_id: str, name: str) -> Response:
        if name not in (*PICTURES, "published.jpg") or name not in cars().get(event_id, ()):
            abort(404)
        return Response(bucket.get(f"{event_id}/{name}"), mimetype="image/jpeg")

    @app.get("/preview/<event_id>/<name>")
    def preview(event_id: str, name: str) -> Response:
        """Exactly what "publish" makes public."""
        if name not in PICTURES or name not in cars().get(event_id, ()):
            abort(404)
        try:
            return Response(public_version(event_id, name), mimetype="image/jpeg")
        except NoCar:
            abort(404)

    @app.post("/review/<event_id>")
    def review(event_id: str) -> Response:
        names = cars().get(event_id)
        if names is None or not EVENT_ID.fullmatch(event_id):
            abort(404)
        action = request.form["action"]
        if action == "publish":
            chosen = request.form["picture"]
            if chosen not in PICTURES or chosen not in names:
                abort(400)
            try:
                bucket.put(f"{event_id}/published.jpg", public_version(event_id, chosen))
            except NoCar:
                abort(400, "No car was found in this picture.")
            bucket.delete(f"{event_id}/rejected")
        elif action == "reject":
            bucket.put(f"{event_id}/rejected", b"")
            bucket.delete(f"{event_id}/published.jpg")
        elif action == "undo":
            bucket.delete(f"{event_id}/published.jpg")
            bucket.delete(f"{event_id}/rejected")
        else:
            abort(400)
        log.info("%s: %s", event_id, action)
        return redirect(url_for("page", show=status(names)), code=303)

    drawing = threading.Lock()

    def daily_posters() -> list[str]:
        """The file name of the daily poster. Draws it first when its numbers changed: the website asks every two minutes."""
        with drawing:
            old = [key.removeprefix("infographics/") for key in bucket.keys() if key.startswith("infographics/")]
            if draw_page is None:
                return old
            try:
                numbers = already_walking_here.week(history.get())
                html = already_walking_here.poster(numbers)
                name = daily_file_name(str(numbers["as_of"]), html)
                if name not in old:
                    picture = draw_page(html, already_walking_here.WIDTH, already_walking_here.HEIGHT, 2)
                    bucket.put(f"infographics/{name}", png(picture))
                    log.info("new poster: %s", name)
            except Exception:  # the website must still get its other pictures, and it keeps the last poster
                log.exception("no new poster of the last seven days")
                return old
            for other in set(old) - {name}:
                bucket.delete(f"infographics/{other}")
            return [name]

    # A plain list of links: "rclone sync" on the website's host reads it as a directory.
    @app.get("/approved/")
    def approved() -> str:
        published = [event_id for event_id, names in cars().items() if status(names) == "published"]
        names = sorted(f"{event_id}.jpg" for event_id in published) + sorted(published_findings().values()) + daily_posters()
        return "\n".join(f'<a href="{name}">{name}</a>' for name in names)

    @app.get("/approved/<event_id>.jpg")
    def approved_picture(event_id: str) -> Response:
        if "published.jpg" not in cars().get(event_id, ()):
            abort(404)
        return Response(bucket.get(f"{event_id}/published.jpg"), mimetype="image/jpeg")

    @app.get("/approved/<name>.png")
    def approved_finding(name: str) -> Response:
        for key in (f"findings/{name}.png", f"infographics/{name}.png"):
            if key in bucket.keys():
                return Response(bucket.get(key), mimetype="image/png")
        abort(404)

    @app.get("/social")
    def social() -> str:
        published = published_findings()
        by_monday = {str(week.monday): week for week in weeks(history.get())}
        mondays = sorted({*by_monday, *(monday for monday, _ in published)}, reverse=True)
        shown = request.args.get("week", mondays[0] if mondays else None)
        if shown is not None and shown not in mondays:
            abort(404)

        posts = []
        for (monday, slug), name in sorted(published.items()):
            if monday == shown:
                picture = url_for("approved_finding", name=name.removesuffix(".png"))
                posts.append({"slug": slug, "published": name, "picture": picture, **words(name)})
        for finding in findings(by_monday[shown]) if shown in by_monday else ():
            if (shown, finding.slug) not in published:
                scene = first_scene(shown, finding.slug)
                draft_address = url_for("draft", monday=shown, slug=finding.slug, digest=finding.digest)
                picture = f"{draft_address}?{urlencode({'weather': scene.weather, 'time': scene.time, 'people': scene.people})}"
                posts.append(
                    {
                        "slug": finding.slug,
                        "picture": picture,
                        "draft": draft_address,
                        "scene": scene,
                        "headline": finding.headline,
                        "text": finding.text,
                        "digest": finding.digest,
                    }
                )
        for post in posts:
            post["link"] = address(shown, post["slug"])

        def title(monday: str) -> str:
            first = date.fromisoformat(monday)
            return date_range(first, first + timedelta(days=6))

        return render_template(
            "social.html",
            shown=shown,
            week=by_monday.get(shown),
            titles={monday: title(monday) for monday in mondays},
            posts=posts,
            weather=WEATHER,
            times=TIMES,
        )

    @app.get("/social/<monday>/<slug>/<digest>.png")
    def draft(monday: str, slug: str, digest: str) -> Response:
        """Exactly what "publish" makes public."""
        finding = candidate(monday, slug)
        if finding.digest != digest:
            abort(404)
        return Response(poster(finding, address(monday, slug), chosen_scene(monday, request.args)), mimetype="image/png")

    @app.post("/social/<monday>/<slug>")
    def review_finding(monday: str, slug: str) -> Response:
        action = request.form["action"]
        old = published_findings().get((monday, slug))
        if action == "publish":
            finding = candidate(monday, slug)
            if finding.digest != request.form["digest"]:
                abort(409, "The numbers changed after you opened the page. Go back, load the page again and check the picture.")
            picture = poster(finding, address(monday, slug), chosen_scene(monday, request.form))
            name = file_name(monday, slug, picture)
            bucket.put(f"findings/{name}", picture)
            if old not in (None, name):
                bucket.delete(f"findings/{old}")
        elif action == "undo":
            if old is None:
                abort(404)
            bucket.delete(f"findings/{old}")
        else:
            abort(400)
        log.info("%s/%s: %s", monday, slug, action)
        return redirect(url_for("social", week=monday, _anchor=slug), code=303)

    def today() -> date:
        return datetime.now(ZoneInfo(STREET_TIME_ZONE)).date()

    @app.get("/facebook")
    def facebook() -> str:
        day = today()
        return render_template(
            "facebook.html",
            words=first_words(day),
            suggestions=WORDS,
            scene=first_scene(str(day), "cover"),
            profiles=PROFILES,
            weather=WEATHER,
            times=TIMES,
        )

    @app.get("/facebook/cover.png")
    def cover() -> Response:
        street = take_picture(chosen_scene(str(today()), request.args), COVER)
        try:
            return Response(draw_cover(request.args["words"].replace("\r", ""), street), mimetype="image/png")
        except ValueError as error:
            abort(400, str(error))

    @app.get("/facebook/profile.png")
    def profile() -> Response:
        who = request.args["who"]
        if who not in PROFILES:
            abort(400)
        scene = chosen_scene(str(today()), request.args)
        if who == "sign":
            return Response(draw_sign(take_picture(scene, profile_view(None))), mimetype="image/png")
        return Response(png(take_picture(scene, profile_view(who))), mimetype="image/png")

    return app


def main() -> None:
    parser = argparse.ArgumentParser(
        prog="dement-street-review", description="Review the archived car pictures and the posts for social media. Only for the home network."
    )
    parser.add_argument("--host", default="127.0.0.1", help="address to listen on (default: %(default)s)")
    parser.add_argument("--port", type=int, default=8097, help="port to listen on (default: %(default)s)")
    parser.add_argument("--endpoint", required=True, help="S3 address")
    parser.add_argument("--bucket", required=True, help="bucket with the archived pictures")
    parser.add_argument("--model", required=True, help="U2-Net model file (ONNX)")
    parser.add_argument("--chromium", required=True, help="Chromium program, which draws the street behind the posts")
    parser.add_argument("--website", metavar="ADDRESS", help="host that may read the published pictures only")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
    camera = Camera(args.chromium)
    app = create_app(Bucket(args.endpoint, args.bucket), Cutout(args.model), camera, args.website, draw_page=camera.page)
    waitress.serve(app, host=args.host, port=args.port, threads=8)
