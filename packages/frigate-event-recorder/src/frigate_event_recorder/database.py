"""PostgreSQL access: schema migrations and the tracked-object upsert."""

from __future__ import annotations

import logging
from importlib import resources

import psycopg
from psycopg import sql

from .events import CameraDirections, Observation, travel_direction

log = logging.getLogger(__name__)

# Migrations are the numbered .sql files in the migrations/ package directory, applied in name
# order. Each runs in its own transaction together with its row in schema_migrations.
MIGRATIONS_PACKAGE = "frigate_event_recorder.migrations"


def migrate(conn: psycopg.Connection) -> None:
    """Apply every migration that has not been applied yet."""
    with conn.transaction():
        conn.execute(
            "CREATE TABLE IF NOT EXISTS public.schema_migrations ("
            " version text PRIMARY KEY,"
            " applied_at timestamptz NOT NULL DEFAULT now())"
        )
    applied = {row[0] for row in conn.execute("SELECT version FROM public.schema_migrations")}
    files = sorted(
        (f for f in resources.files(MIGRATIONS_PACKAGE).iterdir() if f.name.endswith(".sql")),
        key=lambda f: f.name,
    )
    for migration in files:
        version = migration.name.removesuffix(".sql")
        if version in applied:
            continue
        log.info("applying migration %s", version)
        with conn.transaction():
            conn.execute(migration.read_text())
            conn.execute("INSERT INTO public.schema_migrations (version) VALUES (%s)", (version,))


UPSERT = """
INSERT INTO frigate.tracked_objects (
    event_id, camera, label, sub_label, top_score, start_time, end_time,
    first_center_x, last_center_x, direction, entered_zones,
    average_speed, speed_unit, velocity_angle, license_plate, license_plate_score,
    has_snapshot, has_clip
) VALUES (
    %(event_id)s, %(camera)s, %(label)s, %(sub_label)s, %(top_score)s, %(start_time)s, %(end_time)s,
    %(first_center_x)s, %(last_center_x)s, %(direction)s, %(entered_zones)s,
    %(average_speed)s, %(speed_unit)s, %(velocity_angle)s, %(license_plate)s, %(license_plate_score)s,
    %(has_snapshot)s, %(has_clip)s
)
ON CONFLICT (event_id) DO UPDATE SET
    label               = EXCLUDED.label,
    sub_label           = COALESCE(EXCLUDED.sub_label, tracked_objects.sub_label),
    top_score           = GREATEST(EXCLUDED.top_score, tracked_objects.top_score),
    end_time            = COALESCE(EXCLUDED.end_time, tracked_objects.end_time),
    first_center_x      = EXCLUDED.first_center_x,
    last_center_x       = COALESCE(EXCLUDED.last_center_x, tracked_objects.last_center_x),
    direction           = EXCLUDED.direction,
    entered_zones       = EXCLUDED.entered_zones,
    average_speed       = COALESCE(EXCLUDED.average_speed, tracked_objects.average_speed),
    speed_unit          = EXCLUDED.speed_unit,
    velocity_angle      = COALESCE(EXCLUDED.velocity_angle, tracked_objects.velocity_angle),
    license_plate       = COALESCE(EXCLUDED.license_plate, tracked_objects.license_plate),
    license_plate_score = COALESCE(EXCLUDED.license_plate_score, tracked_objects.license_plate_score),
    has_snapshot        = EXCLUDED.has_snapshot OR tracked_objects.has_snapshot,
    has_clip            = EXCLUDED.has_clip OR tracked_objects.has_clip,
    updated_at          = now()
"""


def store(
    conn: psycopg.Connection,
    obs: Observation,
    names: CameraDirections,
    min_travel_pixels: float,
    speed_unit: str,
) -> None:
    """Insert or update the row for obs, recomputing the direction from the first seen position."""
    with conn.transaction():
        row = conn.execute(
            "SELECT first_center_x, last_center_x FROM frigate.tracked_objects"
            " WHERE event_id = %s FOR UPDATE",
            (obs.event_id,),
        ).fetchone()
        first_x = row[0] if row and row[0] is not None else obs.center_x
        last_x = obs.center_x if obs.center_x is not None else (row[1] if row else None)
        conn.execute(
            UPSERT,
            {
                "event_id": obs.event_id,
                "camera": obs.camera,
                "label": obs.label,
                "sub_label": obs.sub_label,
                "top_score": obs.top_score,
                "start_time": obs.start_time,
                "end_time": obs.end_time,
                "first_center_x": first_x,
                "last_center_x": last_x,
                "direction": travel_direction(first_x, last_x, min_travel_pixels, names),
                "entered_zones": obs.entered_zones,
                "average_speed": obs.average_speed,
                "speed_unit": speed_unit,
                "velocity_angle": obs.velocity_angle,
                "license_plate": obs.license_plate,
                "license_plate_score": obs.license_plate_score,
                "has_snapshot": obs.has_snapshot,
                "has_clip": obs.has_clip,
            },
        )


def apply_settings(conn: psycopg.Connection, companions: dict[str, str | None], time_zone: str) -> None:
    """Write the configured camera roles and the database's default time zone.

    companions maps each configured camera to the camera it is a companion of, or None. The time
    zone decides where a "day" starts in the reporting views; it applies to new sessions.
    """
    with conn.transaction():
        conn.execute("DELETE FROM frigate.cameras")
        for camera, companion_of in companions.items():
            conn.execute(
                "INSERT INTO frigate.cameras (camera, companion_of) VALUES (%s, %s)",
                (camera, companion_of),
            )
        conn.execute(
            sql.SQL("ALTER DATABASE {} SET timezone TO {}").format(
                sql.Identifier(conn.info.dbname), sql.Literal(time_zone)
            )
        )
