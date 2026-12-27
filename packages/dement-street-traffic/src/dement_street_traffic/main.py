"""Command line entry point."""

from __future__ import annotations

import argparse
import logging
from pathlib import Path

import waitress

from .sources import Database, Sample
from .web import create_app

log = logging.getLogger(__name__)


def main() -> None:
    parser = argparse.ArgumentParser(
        prog="dement-street-traffic", description="Serve the Dement Street traffic website."
    )
    parser.add_argument("--host", default="127.0.0.1", help="address to listen on (default: %(default)s)")
    parser.add_argument("--port", type=int, default=8095, help="port to listen on (default: %(default)s)")
    parser.add_argument(
        "--database",
        metavar="CONNINFO",
        help='PostgreSQL connection, for example "dbname=frigate_events". Without it, made-up sample data is served.',
    )
    parser.add_argument(
        "--photos", type=Path, metavar="DIR", help="directory of published pictures: car photos named <event_id>.jpg, and findings"
    )
    parser.add_argument("--wallpaper-app", type=Path, metavar="APK", help="signed Android app that /wallpaper offers")
    args = parser.parse_args()

    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
    if args.database is None:
        log.warning("no --database: serving made-up sample data")
        source = Sample()
    else:
        source = Database(args.database)

    log.info("open http://%s:%s", args.host, args.port)
    waitress.serve(create_app(source, args.photos, args.wallpaper_app), host=args.host, port=args.port)
