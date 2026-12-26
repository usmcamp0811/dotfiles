"""The review page: a person publishes or rejects the archived car pictures. Only for the home network.

The bucket is the only state. A daily job on the camera host writes the first three objects of a car:

    <event_id>/driveway.jpg, <event_id>/driveway_ptz.jpg   pictures, not checked
    <event_id>/event.json                                  time and speed
    <event_id>/published.jpg                               public: the car, with everything else blurred
    <event_id>/rejected                                    empty; a person rejected the car
"""

from __future__ import annotations

import argparse
import json
import logging
import re
from collections import defaultdict
from collections.abc import Callable
from datetime import datetime
from functools import lru_cache
from urllib.parse import urlsplit
from zoneinfo import ZoneInfo

import boto3
import waitress
from botocore.config import Config
from flask import Flask, Response, abort, redirect, render_template, request, url_for

from .cutout import Cutout, NoCar
from .sources import STREET_TIME_ZONE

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


def create_app(bucket, cut_out: Callable[[bytes], bytes], website: str | None = None) -> Flask:
    """cut_out makes the public version of a picture, see cutout.py. website is the address of the public website's host. It gets the published pictures and nothing else."""
    app = Flask(__name__, static_folder=None)

    @lru_cache(maxsize=None)  # event.json never changes
    def event(event_id: str) -> dict:
        data = json.loads(bucket.get(f"{event_id}/event.json"))
        at = datetime.fromtimestamp(data["start_time"], ZoneInfo(STREET_TIME_ZONE))
        return {"id": event_id, "mph": data["mph"], "at": at}

    @lru_cache(maxsize=200)
    def public_version(event_id: str, name: str) -> bytes:
        return cut_out(bucket.get(f"{event_id}/{name}"))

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
        if request.remote_addr == website and request.endpoint not in ("approved", "approved_picture"):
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

    # A plain list of links: "rclone sync" on the website's host reads it as a directory.
    @app.get("/approved/")
    def approved() -> str:
        published = [event_id for event_id, names in cars().items() if status(names) == "published"]
        return "\n".join(f'<a href="{event_id}.jpg">{event_id}.jpg</a>' for event_id in sorted(published))

    @app.get("/approved/<event_id>.jpg")
    def approved_picture(event_id: str) -> Response:
        if "published.jpg" not in cars().get(event_id, ()):
            abort(404)
        return Response(bucket.get(f"{event_id}/published.jpg"), mimetype="image/jpeg")

    return app


def main() -> None:
    parser = argparse.ArgumentParser(
        prog="dement-street-review", description="Review the archived car pictures. Only for the home network."
    )
    parser.add_argument("--host", default="127.0.0.1", help="address to listen on (default: %(default)s)")
    parser.add_argument("--port", type=int, default=8097, help="port to listen on (default: %(default)s)")
    parser.add_argument("--endpoint", required=True, help="S3 address")
    parser.add_argument("--bucket", required=True, help="bucket with the archived pictures")
    parser.add_argument("--model", required=True, help="U2-Net model file (ONNX)")
    parser.add_argument("--website", metavar="ADDRESS", help="host that may read the published pictures only")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
    app = create_app(Bucket(args.endpoint, args.bucket), Cutout(args.model), args.website)
    waitress.serve(app, host=args.host, port=args.port, threads=8)
