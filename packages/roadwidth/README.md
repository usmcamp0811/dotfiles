# roadwidth

Measures the pavement width of all public roads in a rectangle, and saves the results as local files for a map. It gets the
roads from OpenStreetMap and the aerial images from the USGS, or it reads your own files. It needs no database, server or GPU.

The widths are estimates from images. They are not a survey, and they do not say that a street has room for anything. Read
[Limits](#limits) before you quote a number.

## Run it

```sh
nix run "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#roadwidth" -- collect \
  --bbox -86.587 34.733 -86.554 34.755 \
  --output ./huntsville-road-widths \
  --review-sample 29 --review-images --seed 83119
```

`--bbox` is west south east north, in degrees. This rectangle holds Five Points and the Mill District in Huntsville, Alabama.
It is the one that [`sidewalk-sim`](../sidewalk-sim/README.md) uses, not an official boundary.

Look before you download: `--dry-run` gets the roads, plans the work and shows the size of the images. Continue after it, after
Ctrl-C or after a network failure with the same command and `--resume`.

| Command | Purpose |
| --- | --- |
| `roadwidth collect` | Measure a rectangle. `roadwidth collect --help` has all options. |
| `roadwidth status --run DIR` | Counts, and the state of the reviews |
| `roadwidth sample --run DIR --count 29 --seed N --images` | Draw review sites from a finished run |
| `roadwidth validate --run DIR --observations FILE` | Compare the predictions with the observations |
| `roadwidth export --run DIR --format csv\|geojson\|all` | Write the CSV and GeoJSON files again |

The exit code is 0 for success, 1 for a run with failed segments (`--resume` tries them again), 2 for a wrong option or a
missing source, and 130 after Ctrl-C.

`--config FILE` reads the same options from YAML, for example `segment-yards: 50`. The command line wins.

## Sources

| Option | Source |
| --- | --- |
| `--roads osm` | OpenStreetMap, from the public Overpass server. One request for each run. |
| `--roads-file F` | With the usual `--roads osm`: the `cache/roads-osm.json` of an earlier run, to measure the same streets again. OpenStreetMap changes each day. |
| `--roads local --roads-file F` | A vector file with centerlines, also an `.osm.pbf` extract. Optional fields use the OSM names: `highway`, `name`, `access`, `surface`, `bridge`, `tunnel`. |
| `--imagery naip` | USGS NAIP, contiguous USA, 0.6 m pixels, public domain. The newest year that covers each tile. |
| `--imagery local --imagery-file F...` | GeoTIFF or COG files, north-up. State the source with `--imagery-license` and `--imagery-date`. |
| `--pavement-file F...` | Pavement polygons or edge-of-pavement lines. The widths then come from this file and not from images. |

`--imagery auto`, the default, uses `--imagery-file` if you give one, no images if you give `--pavement-file`, and else NAIP.
Outside the contiguous USA, NAIP stops with a message. The tool never looks for another source by itself.

**Prefer better data than NAIP.** One NAIP pixel is 2 ft. Images with 10 to 15 cm pixels, taken without leaves on the trees, or
the city's own pavement layer give much better results. The City of Huntsville lists aerial images and base maps in its
[Data Depot](https://maps.huntsvilleal.gov/datadepot/). Check the license, the date, and what the city counts as pavement.
[`mrsid-decode`](../packages/mrsid-decode/README.md) converts the city's `.sid` photos to GeoTIFF, with an example for this place:

```sh
nix run "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#roadwidth" -- collect \
  --bbox -86.5860 34.7368 -86.5695 34.7478 --output ./widths-city-photo \
  --imagery-file ./five-points.tif --imagery-license "City of Huntsville Data Depot" --imagery-date 2026
```

To compare the city's widths with image widths, make two runs.

Results from OpenStreetMap are under the ODbL: show "© OpenStreetMap contributors" where you publish them.

## Output

| File | Contents |
| --- | --- |
| `roadwidth.gpkg` | The inventory, in WGS 84. QGIS opens it. Layers: `links`, `segments`, `transects`, `cross_sections` (the measured lines from edge to edge), `excluded_roads` |
| `segments.csv`, `segments.geojson`, `transects.csv` | Exports of the inventory, with extra columns in feet |
| `manifest.json` | Options, versions, sources, licenses, photo names and dates, checksums, coordinate system, status |
| `summary.json` | Counts by status and reason |
| `checkpoint.jsonl` | Finished segments, for `--resume` |
| `cache/` | The downloaded roads and images |
| `review/` | The review sample |

A **link** is a road between two junctions. A **segment** is a piece of a link of at most 50 yards. A **transect** is one cross
section; a full segment has 15, at 5, 15, 25 ... 145 ft. A **block** is all links between two real junctions.

Each planned transect is in the output with one status:

| Status | Meaning |
| --- | --- |
| `VALID` | Both edges are visible |
| `LOW_CONFIDENCE` | There is a width, but `reasons` says why it is doubtful. It is not in the statistics of the segment. |
| `NOT_MEASURED` | No width. `width_m` is empty, never 0. |
| `EXCLUDED` | Left out by the plan: `JUNCTION`, `SIDE_ACCESS` (a mapped driveway or alley), `CROSSING_ROAD` (a bridge), `TUNNEL` |
| `FAILED` | An error in the program or in a file. The log has the text. |

`review_state` is `REVIEWED` when a transect has an observation.

| Reason | Meaning |
| --- | --- |
| `CANOPY`, `SHADOW` | Trees or a shadow hide the road, or are less than 3 m from an edge and may hide the real one |
| `CENTER_NOT_PAVEMENT` | Nothing within 3 m of the mapped centerline looks like this road |
| `NO_EDGE` | The pavement does not end visibly, for example at a parking lot |
| `NO_IMAGERY`, `NO_PAVEMENT_DATA` | The source has a gap here |
| `EDGE_NOT_IN_LINE` | More than 1 m from the edges of the neighbors: often a driveway |
| `NOT_CONFIRMED` | Fewer than 3 transects of the segment agree |
| `PAVEMENT_CONTINUES` | Pavement starts again behind the edge: often a parked car |
| `CURB_AMBIGUOUS` | A narrow strip between the road and the grass: a gutter or a sidewalk |
| `PARALLEL_ROAD` | Another mapped road runs within 12 m: it is not clear which pavement belongs to which road |
| `OTHER_ROAD_IN_INTERVAL` | The width includes a second mapped road |
| `SOIL_IN_INTERVAL` | Only for sharp images: grass or soil lies between the two edges |
| `IMPLAUSIBLE_WIDTH`, `EDGE_BEYOND_TRANSECT` | Less than 2.5 m, or wider than the transect |

The statistics of a segment use its `VALID` transects only. `quality` is `SUFFICIENT` when at least 70 percent of the eligible
transects, and at least 3, are valid. `min_sampled_width_m` is the smallest sample, **not** the narrowest place of the street.
`longest_gap_m` and `unmeasured_stations` show where nothing is known.

## How it measures

Steps 4 to 6 are for images with pixels of more than 0.3 m. [Sharp images](#sharp-images) have their own method.

1. Roads are split where they share a node. Roads that cross without one are bridges.
2. The segments get a back-and-forth order: first along the main direction of the street grid, then across it, then the rest.
   The order is for the processing only. It is not a driving route.
3. For each transect, the median of the image from 1.5 m before to 1.5 m after it gives one profile across the road.
4. The centers of all roads together show what open pavement looks like in these images: a common, low vegetation index and a
   typical brightness. Only the parts of a segment that fit this show the color of its pavement. Without this step, a street
   under trees would look like a road made of trees.
5. The color of those parts is the pavement of the segment. If the center of a transect does not
   look like that, the real road may be up to 3 m beside the mapped line. `centerline_shift_m` records it.
6. From the center outward, the first lasting change of color or vegetation is the edge. The exact position is where the image is
   halfway between the pavement and what lies outside, so it can lie between two pixels.
7. Doubts about an edge become reasons. No width is ever filled in from neighbors or from typical lane widths.

### Sharp images

A sharp image also shows cracks, patches, paint and the shadows of bare branches. One profile cannot tell them from an edge. But
the edge of a road is a line along the segment, so with pixels of up to 0.3 m the tool looks for that line:

1. In each profile, compare the ground in strips of 0.6 m. A change to grass or soil shows in the color, also in a shadow. A
   change to concrete shows in the brightness. The border of a shadow, and paint with pavement behind it, do not count.
2. On each side, find the line closest to the middle of the road that at least 40 percent of the transects show.
3. A transect gets an edge only where its **own** pixels show one within 0.5 m of that line. Else it is `NO_EDGE`, for example at
   a driveway, a parked car or a dark shadow.
4. Grass, a shadow, or a bright strip between the edges makes the width doubtful.

A concrete curb and gutter of up to 0.9 m before the grass belongs to the road. The code is `_measure_sharp` in `measure.py`.

**What counts as an edge**: the visible change from the continuous pavement to something else. A parking lane belongs to the road.
A gutter or a paved shoulder belongs to it when it looks the same. On motorways with asphalt lanes and concrete shoulders, the
width is that of the lanes. Dry grass and dirt can look like pavement in a summer image.

Constants with their reasons are at the top of `measure.py` and `plan.py`. After a change of `measure.py`, change
`ESTIMATOR_VERSION`: results of different versions must not mix.

## Is it accurate? The review

The test asks if **more than 90 percent of the blocks are within 1 ft**, with 95 percent confidence. With 29 random blocks, all 29
must pass. A sample of 46 allows one failure, and 61 allows two. Decide the size before you look at any result.

1. Calibrate first. Draw about 10 sites with `--name calibration`, look at them, and change the estimator if necessary.
2. Then collect a new run with the final version. Draw the real sample from it, without the blocks that you already know:

   ```sh
   roadwidth sample --run ./final --count 29 --seed 83119 --images \
     --exclude-manifest ./first/calibration/sample-manifest.json
   ```

3. Open only the `-blind.png` images. Mark the two pavement edges on the dotted line, and write their pixel positions in
   `review/observations.csv` as `edge1_x`, `edge1_y`, `edge2_x`, `edge2_y`. Set `reference_type` to `blind_image` and
   `coordinate_type` to `pixel`. If you cannot see an edge, set `readable` to `no` and give a `reason`.
4. When all sites are done, run `roadwidth validate`. Only then look at the `-overlay.png` images.

The other files of the sample contain the predictions. A reviewer who saw them is not independent.

For a measurement on the street, set `reference_type` to `field` or `survey` and fill in `reference_width_ft` and
`reference_uncertainty_ft` (aim for 0.25 ft or less). `sites.geojson` has the lines to measure, without the predictions. Work
from a legal and safe place, never in a traffic lane. If a place is not safe, set `readable` to `no`.

- A place without a valid prediction or without a reference is a failure. The sample is not limited to the easy places.
- A sample is drawn once. A second one after a failure is not a valid test.
- The image review shows agreement with the image. Only field or survey widths say something about the ground.
- `--diagnostic-sample N` saves extra difficult places. They are not part of the test.

## What to expect: the first run in Huntsville

The rectangle in the example, on 30 December 2026, with NAIP images of 7 June 2023:

| | |
| --- | --- |
| Roads | 59.7 miles, 717 blocks, 2,518 segments, 31,524 transects |
| Download | About 105 MB in 30 tiles. The server was slow: 33 tiles took 12 minutes. |
| Planning, measuring and export | Less than 1 minute with 4 processes |
| Valid | 3,531 of 24,370 eligible transects (14 percent) |
| Segments with sufficient samples | 113 of 2,518, together 2.7 miles |

Trees and their shadow are the main reason: the images are from June. **This run is good for a first look, not for decisions about a
street, and it will not pass the review.** Only about 1 in 8 random review sites would have a valid prediction, and all 29 must.
Images without leaves or the city's pavement layer are the next step, not more tuning.
[The city's photo](#the-same-place-with-the-citys-photo) below is such a step.

No independent reference exists yet, so the accuracy on real streets is unknown. On synthetic images with 0.6 m pixels the error
is less than 0.15 m (0.5 ft). A quick look at 20 random valid places, which is not a review, showed the edges of the local
streets on the visible edge of the pavement. A look at the extremes showed errors that also have the status `VALID`:

- Local streets of less than 15 ft (54 transects): often one edge is in the middle of the road, next to trees.
- Local streets of more than 38 ft (225 transects): some are really that wide. Others include a parking lot or the next road.

Look at both groups in QGIS before you use them.

### The same place with the city's photo

The photo is from 2026 with 4 inch (0.1 m) pixels and almost no leaves. The rectangle is smaller, the one of the command under
[Sources](#sources): 19.1 miles, 268 blocks. The run takes about 1 minute. Streets without the motorway:

| | City photo | NAIP, same rectangle |
| --- | --- | --- |
| Valid, of about 6,340 eligible transects | 618 (10 percent) | 1,082 (17 percent) |
| Blocks with 3 or more valid transects, of 230 | 83 | 113 |

The city photo gives fewer widths because its method asks for more: both edges must be visible in the transect itself, on the
line of the segment. Driveways, parked cars, dark shadows, and gravel beside the road prevent that at most places.

The valid widths were compared by eye with the photo at 40 random segments, without the numbers. 36 looked right: 35 of 37 on
streets, 1 of 3 on the motorway. This is not the review: the author of the method looked, and nobody measured on the ground.
Known errors that have the status `VALID`:

- Motorway: an edge can be a lane line or lie past the barrier. Do not use these widths.
- Streets of more than 38 ft (65 transects): some are that wide, others include a parking lot or a sidewalk.

For a street, use the median of many transects and look at `cross_sections` on the photo in QGIS. The review will not pass with
this run either, because most random sites have no valid prediction.

### The same place with the city's pavement lines

**Use this source for Huntsville.** The city draws the edges of its streets in its base maps.
[`dgn8-to-gpkg`](../dgn8-to-gpkg/README.md) copies them from the four drawings of this place:

```sh
nix run "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#roadwidth" -- collect \
  --bbox -86.5860 34.7368 -86.5695 34.7478 --output ./widths-city-drawing --pavement-file ./city-pavement.gpkg
```

With the drawings of 2 December 2026, 6,222 of 6,341 eligible transects on streets are valid (98 percent). At the 618 places that
are also valid in the city photo, the photo width is 1.4 ft larger (median). 55 percent agree within 2 ft, 71 percent within 3 ft.
Neither is proven right: nobody measured on the ground, and the city does not state an accuracy. The drawings have no date for each
street, only the date of the export.

[`walking-paths`](../walking-paths/README.md) uses these widths to plan painted walkways. Its README has all steps from the
files of the city to the map.

## Limits

- The network is what the source has. A street that is not in OpenStreetMap is not in the results, and nothing reports it.
- Trees hide much of an old neighborhood in a summer image. Those places are flagged, not measured.
- Pavement width is not the right-of-way, and it says nothing about traffic, parking, drainage, access or emergency vehicles.
- Do not call a street wide enough because of its median. Use the smallest samples, the gaps and the validation.
- A rectangle can have at most 500 km², and cannot cross the 180th meridian.

## Problems

| Message or symptom | What to do |
| --- | --- |
| `did not answer: HTTP 429` or `504` | The public server is busy. Wait some minutes, then use `--resume`. |
| `The imagery needs about N MB` | Use a smaller rectangle, or increase `--max-download-mb`. |
| `--resume: the first run had other values` | Use the options in `manifest.json`, or a new `--output`. |
| `--resume: this run has a review sample` | The measurements are frozen. Use a new `--output`. |
| `Segment ... failed` | Read the error after it. A damaged file in `cache/`: delete that file and use `--resume`. |
| Most transects are `CENTER_NOT_PAVEMENT` | The roads and the images do not match. Compare them in QGIS. |

A run changes nothing outside its directory. To undo it, delete the directory.

## Change it

| File | Contents |
| --- | --- |
| `cli.py` | Options and messages |
| `collect.py` | The steps of a run, resume, worker processes |
| `roads.py` | Road sources, and which roads are eligible |
| `plan.py`, `sweep.py` | Links, blocks, segments, transects, and their order |
| `imagery.py` | Image sources, and reading a piece of an image |
| `measure.py` | The width of the pavement |
| `store.py` | All output files |
| `review.py`, `validate.py` | The sample with its pictures, and the statistics |

To add an image source, write a function in `imagery.py` that returns a list of `Asset`, like `download_naip`, and add its name
to `--imagery` in `cli.py` and to `collect()`. To add a road source, return a list of `Road`, like `load_osm`.

The tests use small synthetic places with known widths, and no network. `nix build .#roadwidth` runs them. To run one test:

```sh
cd packages/roadwidth
nix develop ../..#roadwidth -c sh -c 'PYTHONPATH=src:$PYTHONPATH python -m pytest tests/test_measure.py'
```
