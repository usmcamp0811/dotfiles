# Dement Street traffic

The source of [dementstreet.com](https://dementstreet.com): one page, and the small web server behind it. The page shows
how many people, bicycles, dogs and cars use Dement Street in Huntsville, Alabama, and how fast the cars go.

## How the numbers are made

1. A camera watches the street. [Frigate](https://frigate.video) finds people, bicycles, dogs and cars in the video, follows
   each one while it is in view, and estimates the speed of cars.
2. [`frigate-event-recorder`](../../modules/nixos/services/media/frigate-event-recorder/README.md) stores one row for each
   of them in PostgreSQL. The view that this website reads has no license plates.
3. `sources.py` selects what counts as street traffic. Objects that did not travel across the picture, and visitors to the
   house with the camera, are left out. Groups that a person counted from the video replace what the camera found.
4. `traffic.py` turns the rows into the numbers on the page. A person on a bicycle counts once, as a bicycle.

Frigate can miss people, bicycles and dogs, mostly in groups. The speeds are estimates of the camera, not of a calibrated
radar.

## Files

All in `src/dement_street_traffic/`:

| File | Content |
| --- | --- |
| `site/index.html` | The page: HTML, CSS, JavaScript and drawings |
| `sources.py` | The database query, and which objects count |
| `traffic.py` | Calculations: hours, speeds, time to the nearest car |
| `web.py` | Web server: the page, `/api/history`, `/api/today` and the published photos |
| `review.py`, `cutout.py` | Private page to check car photos; a published photo has everything except the car blurred |
| `sample.json` | Made-up numbers, for a server without a database |

## Run and change it

```bash
nix run .#dement-street-traffic      # http://127.0.0.1:8095, with made-up numbers and a notice that says so
nix build .#dement-street-traffic    # runs the tests
```

`--database "dbname=frigate_events"` shows real data. The database must have the views of `frigate-event-recorder`.
The configuration of the server that hosts the website is not in this repository.
