-- Companion cameras: a second lens that sees the same objects as another camera (for example the
-- PTZ lens of a dual-lens camera). Its events are kept for their images, but are not counted.

CREATE TABLE frigate.cameras (
    camera       text PRIMARY KEY,
    companion_of text
);
COMMENT ON TABLE frigate.cameras IS 'Camera roles, rewritten from the recorder''s config at every start. Do not edit by hand.';
COMMENT ON COLUMN frigate.cameras.companion_of IS 'The camera whose objects this camera also sees; null for a camera that is counted.';

-- Each companion event belongs to at most one object: same label, overlapping in time, and the
-- closest start, at most 10 seconds apart. The start decides, not the overlap, because a parked
-- car overlaps every car that passes it.
CREATE VIEW frigate.companion_matches AS
SELECT DISTINCT ON (companion.event_id)
       companion.event_id     AS companion_event_id,
       companion.camera       AS companion_camera,
       companion.has_snapshot AS companion_has_snapshot,
       companion.top_score    AS companion_top_score,
       object.event_id        AS event_id,
       abs(extract(epoch FROM companion.start_time - object.start_time)) AS start_difference
FROM frigate.tracked_objects companion
JOIN frigate.cameras role ON role.camera = companion.camera AND role.companion_of IS NOT NULL
JOIN frigate.tracked_objects object
  ON object.camera = role.companion_of
 AND object.label = companion.label
 AND object.start_time BETWEEN companion.start_time - interval '10 seconds'
                           AND companion.start_time + interval '10 seconds'
 AND object.start_time <= companion.end_time
 AND object.end_time >= companion.start_time
ORDER BY companion.event_id, start_difference, object.event_id;
COMMENT ON VIEW frigate.companion_matches IS 'The counted object that each companion-camera event shows.';

-- CREATE OR REPLACE keeps existing grants; new columns can only be added at the end.
CREATE OR REPLACE VIEW reporting.observations AS
SELECT o.event_id,
       o.camera,
       o.label,
       o.sub_label,
       o.top_score,
       o.start_time,
       o.end_time,
       o.end_time - o.start_time AS duration,
       o.direction,
       o.entered_zones,
       o.average_speed,
       o.speed_unit,
       o.velocity_angle,
       o.has_snapshot,
       best.companion_event_id,
       best.companion_camera,
       best.companion_has_snapshot
FROM frigate.tracked_objects o
LEFT JOIN (
    -- An object can have several companion events (the lens lost and found it): show the best one.
    SELECT DISTINCT ON (event_id) *
    FROM frigate.companion_matches
    ORDER BY event_id, companion_has_snapshot DESC, companion_top_score DESC NULLS LAST, start_difference
) best ON best.event_id = o.event_id
WHERE o.end_time IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM frigate.cameras c WHERE c.camera = o.camera AND c.companion_of IS NOT NULL
  );
COMMENT ON VIEW reporting.observations IS 'Finished tracked objects (end_time set), without license plates and without events of companion cameras. companion_event_id is the matching event of the companion camera, for its image.';

CREATE OR REPLACE VIEW reporting.daily_top_speeders AS
SELECT day, place, event_id, camera, start_time, direction, average_speed, speed_unit,
       companion_event_id, companion_camera, companion_has_snapshot
FROM (
    SELECT start_time::date AS day,
           row_number() OVER (PARTITION BY start_time::date ORDER BY average_speed DESC, start_time) AS place,
           event_id, camera, start_time, direction, average_speed, speed_unit,
           companion_event_id, companion_camera, companion_has_snapshot
    FROM reporting.observations
    WHERE label = 'car' AND average_speed IS NOT NULL
) ranked
WHERE place <= 5;
