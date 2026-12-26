-- Hand counts of dogs. A count that is null leaves the recorded objects of that label as they are, so
-- earlier corrections keep their recorded dogs, and a dog can be corrected alone.
ALTER TABLE frigate.corrections
    ADD COLUMN dogs integer CHECK (dogs >= 0),
    ALTER COLUMN bicycles DROP NOT NULL,
    ALTER COLUMN people DROP NOT NULL,
    -- Together, because Frigate records a rider as a bicycle and a person.
    ADD CONSTRAINT corrections_bicycles_with_people CHECK ((bicycles IS NULL) = (people IS NULL)),
    ADD CONSTRAINT corrections_not_empty CHECK (people IS NOT NULL OR dogs IS NOT NULL);
COMMENT ON TABLE frigate.corrections IS 'Hand counts. reporting.observations shows these numbers instead of the objects of the same label that the camera started to track from 10 seconds before start_time until end_time. Null: not corrected. Delete a row to undo it.';
COMMENT ON COLUMN frigate.corrections.dogs IS 'All dogs in the group. Null: keep the recorded dogs.';
COMMENT ON COLUMN frigate.corrections.bicycles IS 'All bicycles in the group, not only the missed ones. Null, together with people: keep the recorded ones.';
COMMENT ON COLUMN frigate.corrections.people IS 'All people on foot in the group. A rider is a bicycle only. Null, together with bicycles: keep the recorded ones.';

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
  )
  AND NOT EXISTS (
      SELECT 1 FROM frigate.corrections fix
      WHERE fix.camera = o.camera
        AND o.start_time BETWEEN fix.start_time - interval '10 seconds' AND fix.end_time
        -- Null for a label without a hand count, and for labels that cannot be corrected.
        AND CASE o.label WHEN 'bicycle' THEN fix.bicycles WHEN 'person' THEN fix.people WHEN 'dog' THEN fix.dogs END IS NOT NULL
  )
UNION ALL
SELECT format('by-hand-%s-%s-%s', extract(epoch FROM fix.start_time), counted.label, number),
       fix.camera, counted.label, NULL, NULL, fix.start_time, fix.end_time, fix.end_time - fix.start_time,
       NULL, '{}'::text[], NULL, NULL, NULL, false, NULL, NULL, NULL
FROM frigate.corrections fix
CROSS JOIN LATERAL (VALUES ('bicycle', fix.bicycles), ('person', fix.people), ('dog', fix.dogs)) AS counted (label, total)
CROSS JOIN LATERAL generate_series(1, counted.total) AS number;
COMMENT ON VIEW reporting.observations IS 'Finished tracked objects (end_time set), without license plates and without events of companion cameras. companion_event_id is the matching event of the companion camera, for its image. Hand counts from frigate.corrections replace the recorded objects of their group: one row each, with an event_id that starts with by-hand- and no direction.';
