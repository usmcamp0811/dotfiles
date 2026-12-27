---
type: NixOS Module
title: Frigate event recorder (fmf.services.media.frigate-event-recorder)
description: Stores every Frigate tracked object (label, camera, time, direction, speed, license plate) from a NATS JetStream stream in a local PostgreSQL database, with plate-free reporting views for dashboards.
resource: ./default.nix
tags: [services, frigate, cameras, nats, jetstream, postgresql]
---

# Frigate event recorder (`fmf.services.media.frigate-event-recorder`)

Keeps a history of what Frigate sees: one database row per tracked object (car, person, bicycle,
dog, ...) with its camera, start and end time, travel direction, estimated speed and recognized
license plate. Use it for traffic counts, patterns of life and speed statistics.

```
Frigate --MQTT frigate/events--> nats-server (MQTT listener) --subject frigate.events-->
  JetStream stream FRIGATE_EVENTS --durable pull consumer--> frigate-event-recorder --> PostgreSQL frigate_events
```

- Program: [`packages/frigate-event-recorder`](../../../../../packages/frigate-event-recorder/) (Python;
  `events.py` parses messages, `database.py` holds migrations and the upsert, `main.py` the NATS loop).
- Frigate side: [`fmf.services.media.frigate`](../frigate/README.md) `mqtt.*`.
- Broker: [`fmf.services.data.nats`](../../data/nats/README.md) with `mqtt.enable`.

## Quick start

On the host that runs PostgreSQL (the recorder connects through the local socket):

```nix
fmf.services.media.frigate-event-recorder = {
  enable = true;
  nats = {
    url = "tls://nats.lan.example.com:4222";
    vault-path = "secret/example/nats-frigate-event-recorder";
    caVaultPath = "nats-pki/cert/ca";
  };
  speedUnit = "mph";                # match Frigate's ui.unit_system
  cameras.driveway = {
    rightToLeft = "northbound";
    leftToRight = "southbound";
  };
};
```

The module creates the database `frigate_events`, a role and system user of the same name (peer
authentication, no database password), and the `frigate-event-recorder` systemd service. On every
start the program applies new schema migrations, creates or updates the JetStream stream, and
consumes it.

### NATS user

The recorder's NATS user needs these permissions and nothing else. On the NATS host:

```nix
fmf.services.data.nats.users.frigate-event-recorder = {
  vault-path = "secret/example/nats-frigate-event-recorder";
  passwordField = "password";
  connectionTypes = ["STANDARD"];
  permissions = {
    publish.allow = [
      "$JS.API.STREAM.CREATE.FRIGATE_EVENTS"
      "$JS.API.STREAM.UPDATE.FRIGATE_EVENTS"
      "$JS.API.STREAM.INFO.FRIGATE_EVENTS"
      "$JS.API.CONSUMER.INFO.FRIGATE_EVENTS.frigate-event-recorder"
      "$JS.API.CONSUMER.CREATE.FRIGATE_EVENTS.>"
      "$JS.API.CONSUMER.DURABLE.CREATE.FRIGATE_EVENTS.frigate-event-recorder"
      "$JS.API.CONSUMER.MSG.NEXT.FRIGATE_EVENTS.frigate-event-recorder"
      "$JS.ACK.FRIGATE_EVENTS.>"
    ];
    subscribe.allow = ["_INBOX.>"];
  };
};
```

The names `frigate.events`, `FRIGATE_EVENTS` and `frigate-event-recorder` are constants in `main.py`.
If you change them there, change these permissions too.

### Vault

```bash
vault kv put secret/example/nats-frigate-event-recorder password="$(openssl rand -hex 32)"
```

Use a password without quotes or backslashes (hex): systemd reads it as an EnvironmentFile. Then run
`vault-access` (the templates read `nats.vault-path` and `caVaultPath`), deploy the Vault host, the NATS
host, then this host.

## Options

All under `fmf.services.media.frigate-event-recorder`.

| Option | Default | Purpose |
| --- | --- | --- |
| `enable` | `false` | Enable the recorder |
| `package` | `pkgs.fmf.frigate-event-recorder` | Program |
| `nats.url` | required | NATS server URL |
| `nats.user` | `"frigate-event-recorder"` | NATS user |
| `nats.vault-path` | required | KV secret with the NATS password |
| `nats.passwordField` | `"password"` | Field of that secret |
| `nats.caVaultPath` | `null` | Vault path of the NATS CA (`certificate` field); null: system trust store |
| `databaseSocketDir` | `/run/postgresql` | Local PostgreSQL socket directory |
| `speedUnit` | `"kph"` | Unit Frigate reports speeds in (`mph` with `ui.unit_system = imperial`) |
| `minTravelPixels` | `50` | Minimum horizontal travel (detect-stream pixels) before an object gets a direction |
| `cameras.<id>.rightToLeft` | `"right_to_left"` | Direction name for right-to-left movement in the picture |
| `cameras.<id>.leftToRight` | `"left_to_right"` | Direction name for left-to-right movement in the picture |
| `cameras.<id>.companionOf` | `null` | Camera that this one is a second view of; see [Companion cameras](#companion-cameras) |
| `timeZone` | `time.timeZone`, else `UTC` | Default time zone of the database: where a day starts in the reporting views |
| `weather.enable` | `false` | Store the hourly weather too; see [Weather](#weather) |
| `weather.latitude`, `weather.longitude` | required with `weather.enable` | Place of the cameras, as text, for example `"52.52"` |
| `kvVersion`, `vault-address`, `role-id`, `secret-id` | the host's vault-agent settings | Sidecar login |

## Data

Two schemas in the `frigate_events` database, and a third with [`weather.enable`](#weather):

- **`frigate.tracked_objects`**: one row per Frigate event id, written only by the recorder. It
  contains license plates: query it yourself, but never publish from it.
- **`reporting`**: plate-free views. `reporting.observations` lists finished objects (`end_time`
  set) of the counted cameras. `reporting.daily_top_speeders` lists the five fastest cars of each day in the session time
  zone. Give dashboard or publishing roles access to this schema only.

Each column is described in the database (`\d+ frigate.tracked_objects` in psql). Notes:

- **Direction** comes from the horizontal centre of the first and the latest box of the object, in
  picture coordinates, so it works for every label. It is null when the object moved less than
  `minTravelPixels` (parked cars, people standing). Set the names per camera to match how it faces the street.
- **Speed** is Frigate's `average_estimated_speed`. It is only set for objects that crossed a
  Frigate zone with speed estimation (`zones.<zone>.distances`), so it is null for everything else.
- **Snapshots** stay in Frigate. `event_id` opens them at `<frigate>/api/events/<event_id>/snapshot.jpg`
  for as long as Frigate retains the event. Frigate saves them only with `snapshots.enabled = true` (off by default).
- Frigate does not publish objects it still considers false positives; they are not recorded.

### Weather

With `weather.enable`, `frigate-event-weather` stores one row per hour in `weather.hourly`, every day at 04:10: temperature and
what it feels like (Fahrenheit), rain and melted snow (inches), cloud cover, wind (mph) and the WMO weather code. Use it to
see how the weather changes what the cameras count.

```nix
fmf.services.media.frigate-event-recorder.weather = {
  enable = true;
  latitude = "52.52";
  longitude = "13.41";
};
```

The data comes from [Open-Meteo](https://open-meteo.com), free for non-commercial use, without a key. Weather models calculate it;
it is not measured at the camera. Each run (`store-weather.sh`) asks for the last 92 days and replaces those hours. So the first
run fills in the past, and a missed run repairs itself. To run it now:

```bash
sudo systemctl start frigate-event-weather
journalctl -u frigate-event-weather -n 5 --no-pager   # ends with "... hours of weather stored, ... to ..."
```

`curl` errors in the journal mean that Open-Meteo or the internet connection is down.

### Companion cameras

A dual-lens camera is two cameras in Frigate, and both track the same car. To count it once, make the second lens
a companion:

```nix
cameras.driveway_ptz.companionOf = "driveway";
```

Its events are still stored in `frigate.tracked_objects`, but the `reporting` views do not count them. Instead, each
one is matched to an object of the main camera, and that object's row names it in `companion_event_id`. Use it for the
closer image of a tracking PTZ lens:

```sql
SELECT place, start_time, direction, average_speed,
       '/api/events/' || companion_event_id || '/snapshot.jpg' AS ptz_image
FROM reporting.daily_top_speeders
WHERE day = current_date AND companion_has_snapshot ORDER BY place;
```

A match needs the same label, overlapping times and starts at most 10 seconds apart; the closest start wins
(`frigate.companion_matches`, in migration 0002). Limits: when two cars pass together, the lens follows one of them and
the match can name the other. Check the image before you publish it. License plates can be readable in it.

The roles are in `frigate.cameras`, rewritten from the config at every start, so a change also applies to old rows.

### Corrections

Frigate can miss or mislabel people, bicycles and dogs, mostly in a group. Count the group from the video and add a row to
`frigate.corrections`: camera, start and end time, and **all** its bicycles, people on foot (a rider is a bicycle only) and dogs.
Leave out `dogs`, or `bicycles` and `people` together, to keep what was recorded.
`reporting.observations` then shows these numbers instead of the objects of the same label that this camera started to track from
10 seconds before `start_time` until `end_time`. These rows have no direction, and their `event_id` starts with `by-hand-`.
`frigate.tracked_objects` does not change. Delete the row to undo the correction.

```sql
INSERT INTO frigate.corrections (camera, start_time, end_time, bicycles, people)
VALUES ('driveway', '2026-12-25 13:55:22-06', '2026-12-25 13:55:36-06', 5, 0);
```

Example queries (`sudo -u frigate_events psql frigate_events`, or as `postgres`):

```sql
-- Objects per label and hour today
SELECT date_trunc('hour', start_time) AS hour, label, count(*)
FROM reporting.observations WHERE start_time >= current_date GROUP BY 1, 2 ORDER BY 1, 2;

-- Today's top five
SELECT * FROM reporting.daily_top_speeders WHERE day = current_date ORDER BY place;
```

To give a read-only role (for example Grafana's) access to the reporting views, run as `postgres`:

```sql
GRANT CONNECT ON DATABASE frigate_events TO <role>;
\c frigate_events
GRANT USAGE ON SCHEMA reporting TO <role>;
GRANT SELECT ON ALL TABLES IN SCHEMA reporting TO <role>;
```

The views read `frigate.tracked_objects` with the view owner's rights, so the role needs no access to
the `frigate` schema. Run the last `GRANT` again after a migration adds a view.

## Change the schema

1. Add a new file in `packages/frigate-event-recorder/src/frigate_event_recorder/migrations/` with
   the next number, for example `0002_add_color.sql`. Never edit a migration that has been applied:
   the program records applied versions in `public.schema_migrations` and skips them.
2. If the recorder must write a new column, change `events.py` (parse it), `database.py` (`UPSERT`)
   and `tests/test_events.py`.
3. Build the package (the tests run in the build), then deploy. The migration runs at the next start,
   in one transaction together with its `schema_migrations` row.

A migration is not undone by a rollback: an older program ignores new columns, but a migration that
drops or renames something the older program writes breaks it. Write such changes so the old and new
program both work, or restore the database from the dump.

## Checks on the host

```bash
systemctl status frigate-event-recorder detsys-vaultAgent-frigate-event-recorder
journalctl -u frigate-event-recorder -n 50
sudo -u frigate_events psql frigate_events -c 'SELECT label, count(*) FROM frigate.tracked_objects GROUP BY 1'
nats stream info FRIGATE_EVENTS          # messages waiting, with an admin login
nats consumer info FRIGATE_EVENTS frigate-event-recorder
```

A healthy start logs `database schema is current` and `consuming frigate.events ...`.

| Symptom | Cause and fix |
| --- | --- |
| `KeyError: 'NATS_PASSWORD'` | The sidecar did not render the password: check `detsys-vaultAgent-frigate-event-recorder` for `permission denied` (run `vault-access`, deploy the Vault host) or a wrong `nats.vault-path`. |
| `Authorization Violation` | Wrong password, or the NATS host does not have the user yet (deploy it). |
| `Permissions Violation for Publish to "$JS.API..."` | The NATS user's permissions miss that subject; compare with the list above. |
| `certificate verify failed` | `nats.caVaultPath` is unset or not the CA of the server certificate. |
| `role "frigate_events" does not exist` / `Peer authentication failed` | PostgreSQL has not run its setup yet, or a pg_hba rule before ours rejects local connections: `sudo -u postgres psql -c 'TABLE pg_hba_file_rules'`. |
| Stream grows, rows do not | The service is failing in a loop on one message: read the journal. Malformed messages are dropped and logged; database errors restart the service. |
| No new rows, no stream messages | Frigate does not publish: see the MQTT section of the [Frigate module](../frigate/README.md). |

The stream keeps unrecorded events for seven days. When the recorder is down longer, older events are lost.

## Remove

Disable the module and deploy. The database, role and stream stay. Remove them by hand if they are no longer needed
(destructive; take a dump first):

```bash
sudo -u postgres pg_dump frigate_events > frigate_events.sql
sudo -u postgres psql -c 'DROP DATABASE frigate_events' -c 'DROP ROLE frigate_events'
nats stream rm FRIGATE_EVENTS
```
