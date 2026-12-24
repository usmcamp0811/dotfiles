-- Initial schema. Applied once by frigate-event-recorder (database.py); never edit an applied
-- migration: add a new numbered file instead.

-- Raw data, written only by the recorder. Includes license plates: do not publish from here.
CREATE SCHEMA frigate;
COMMENT ON SCHEMA frigate IS 'Tracked objects recorded from Frigate MQTT events by frigate-event-recorder. Contains license plates; publish only from the reporting schema.';

CREATE TABLE frigate.tracked_objects (
    event_id            text PRIMARY KEY,
    camera              text        NOT NULL,
    label               text        NOT NULL,
    sub_label           text,
    top_score           real,
    start_time          timestamptz NOT NULL,
    end_time            timestamptz,
    first_center_x      real,
    last_center_x       real,
    direction           text,
    entered_zones       text[]      NOT NULL DEFAULT '{}',
    average_speed       real,
    speed_unit          text,
    velocity_angle      real,
    license_plate       text,
    license_plate_score real,
    has_snapshot        boolean     NOT NULL DEFAULT false,
    has_clip            boolean     NOT NULL DEFAULT false,
    updated_at          timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE frigate.tracked_objects IS 'One row per Frigate tracked object (event id). Updated by every new/update/end message; end_time is set once the object has left.';
COMMENT ON COLUMN frigate.tracked_objects.event_id IS 'Frigate event id; the snapshot is at <frigate>/api/events/<event_id>/snapshot.jpg while Frigate retains it.';
COMMENT ON COLUMN frigate.tracked_objects.label IS 'Frigate object label: car, person, bicycle, dog, ...';
COMMENT ON COLUMN frigate.tracked_objects.first_center_x IS 'Horizontal centre (detect-stream pixels) of the first box the recorder saw.';
COMMENT ON COLUMN frigate.tracked_objects.last_center_x IS 'Horizontal centre (detect-stream pixels) of the latest box.';
COMMENT ON COLUMN frigate.tracked_objects.direction IS 'Name of the horizontal travel direction from the recorder''s per-camera config; null if the object moved less than the minimum travel.';
COMMENT ON COLUMN frigate.tracked_objects.average_speed IS 'Frigate average_estimated_speed; only set for objects that crossed a zone with speed estimation.';
COMMENT ON COLUMN frigate.tracked_objects.speed_unit IS 'Unit of average_speed (mph or kph), from the recorder config; must match Frigate''s ui.unit_system.';
COMMENT ON COLUMN frigate.tracked_objects.velocity_angle IS 'Frigate velocity_angle in degrees, relative to the frame; only set with average_speed.';
COMMENT ON COLUMN frigate.tracked_objects.license_plate IS 'Frigate recognized_license_plate. Private: never expose it in reporting views.';

CREATE INDEX tracked_objects_start_time_idx ON frigate.tracked_objects (start_time);
CREATE INDEX tracked_objects_label_start_time_idx ON frigate.tracked_objects (label, start_time);

-- Views for dashboards and anything published. They never contain license plates.
CREATE SCHEMA reporting;
COMMENT ON SCHEMA reporting IS 'Read-only views over frigate.tracked_objects without license plates. Grant dashboard and publishing roles access to this schema only.';

CREATE VIEW reporting.observations AS
SELECT event_id,
       camera,
       label,
       sub_label,
       top_score,
       start_time,
       end_time,
       end_time - start_time AS duration,
       direction,
       entered_zones,
       average_speed,
       speed_unit,
       velocity_angle,
       has_snapshot
FROM frigate.tracked_objects
WHERE end_time IS NOT NULL;

COMMENT ON VIEW reporting.observations IS 'Finished tracked objects (end_time set), without license plates.';

-- start_time::date uses the session TimeZone, so "day" is the local day of whoever queries.
CREATE VIEW reporting.daily_top_speeders AS
SELECT day, place, event_id, camera, start_time, direction, average_speed, speed_unit
FROM (
    SELECT start_time::date AS day,
           row_number() OVER (PARTITION BY start_time::date ORDER BY average_speed DESC, start_time) AS place,
           event_id, camera, start_time, direction, average_speed, speed_unit
    FROM reporting.observations
    WHERE label = 'car' AND average_speed IS NOT NULL
) ranked
WHERE place <= 5;

COMMENT ON VIEW reporting.daily_top_speeders IS 'The five fastest cars of each day (session time zone), without license plates.';
