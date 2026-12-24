"""Consume Frigate events from a NATS JetStream stream and store them in PostgreSQL.

Frigate publishes MQTT topic frigate/events; nats-server's MQTT listener turns that into the NATS
subject frigate.events. The recorder keeps a JetStream stream (STREAM) on that subject, so events
published while it is down are stored and delivered when it is back, and reads it with a durable
pull consumer (DURABLE). A message is acknowledged only after its row is committed.

Error handling: a message that is not valid Frigate event JSON is logged and terminated (never
redelivered). Any database or NATS error ends the process with an error; systemd restarts it and
the unacknowledged message is delivered again.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import logging
import os
import ssl
import sys
from typing import Any

import nats
import psycopg
from nats.errors import TimeoutError as FetchTimeout
from nats.js import JetStreamContext
from nats.js.api import ConsumerConfig, StorageType, StreamConfig
from nats.js.errors import NotFoundError

from .database import apply_settings, migrate, store
from .events import CameraDirections, observation_from_message

log = logging.getLogger("frigate_event_recorder")

SUBJECT = "frigate.events"
STREAM = "FRIGATE_EVENTS"
DURABLE = "frigate-event-recorder"
# How long the stream keeps events that were not yet recorded (seconds).
STREAM_MAX_AGE = 7 * 24 * 3600


def load_config(path: str) -> dict[str, Any]:
    """Read the JSON config written by the NixOS module (see its README for the fields)."""
    with open(path, encoding="utf-8") as f:
        return json.load(f)


async def ensure_stream(js: JetStreamContext) -> None:
    config = StreamConfig(
        name=STREAM,
        subjects=[SUBJECT],
        storage=StorageType.FILE,
        max_age=STREAM_MAX_AGE,
    )
    try:
        await js.update_stream(config)
    except NotFoundError:
        log.info("creating JetStream stream %s on %s", STREAM, SUBJECT)
        await js.add_stream(config)


async def run(config: dict[str, Any]) -> None:
    nats_cfg = config["nats"]
    tls = ssl.create_default_context(cafile=nats_cfg.get("caFile"))
    password = os.environ["NATS_PASSWORD"]

    cameras = {
        name: CameraDirections(
            right_to_left=names["rightToLeft"],
            left_to_right=names["leftToRight"],
        )
        for name, names in config.get("cameras", {}).items()
    }
    default_names = CameraDirections()
    min_travel = float(config["minTravelPixels"])
    speed_unit = config["speedUnit"]

    conn = psycopg.connect(config["database"]["conninfo"], autocommit=True)
    migrate(conn)
    log.info("database schema is current")
    apply_settings(
        conn,
        {name: camera.get("companionOf") for name, camera in config.get("cameras", {}).items()},
        config["timeZone"],
    )

    async def on_error(e: Exception) -> None:
        log.warning("NATS: %s", e)

    nc = await nats.connect(
        servers=[nats_cfg["url"]],
        user=nats_cfg["user"],
        password=password,
        tls=tls,
        name="frigate-event-recorder",
        max_reconnect_attempts=-1,
        error_cb=on_error,
    )
    js = nc.jetstream()
    await ensure_stream(js)
    sub = await js.pull_subscribe(
        SUBJECT,
        durable=DURABLE,
        stream=STREAM,
        config=ConsumerConfig(ack_wait=60),
    )
    log.info("consuming %s from stream %s as %s", SUBJECT, STREAM, DURABLE)

    while True:
        try:
            messages = await sub.fetch(batch=20, timeout=30)
        except FetchTimeout:
            continue
        for msg in messages:
            try:
                obs = observation_from_message(json.loads(msg.data))
            except (ValueError, KeyError, TypeError) as e:
                log.error("dropping malformed message (%s): %.200r", e, msg.data)
                await msg.term()
                continue
            if obs is not None:
                store(conn, obs, cameras.get(obs.camera, default_names), min_travel, speed_unit)
            await msg.ack()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--config", required=True, help="JSON config file")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
    try:
        asyncio.run(run(load_config(args.config)))
    except KeyboardInterrupt:
        sys.exit(0)


if __name__ == "__main__":
    main()
