# walking-paths

Draws painted walking paths on the streets of Five Points and the Mill District in Huntsville, Alabama that have **no sidewalk**. The
measured width of each street decides the layout, with the layouts of [dementstreet.com](https://dementstreet.com). The results are
a map for QGIS, files for a web page, and a table.

It is a first drawing to talk about, not a design. See "Limits".

## Make the map again

These steps start from the files of the city and end with the map. Use one new directory for all of them.

1. Download the files from the city's [Data Depot](https://maps.huntsvilleal.gov/datadepot/) into the directory:

   | File | What it is |
   | --- | --- |
   | `3s1w25.dgn`, `3s1w36.dgn`, `3s1e30.dgn`, `3s1e31.dgn` | Base Maps, DGN: the edges of the pavement |
   | `queryrackspace.pdf` | Metadata of the base maps, which explains the layers |
   | `3S1W.sid` | Aerial photo of 2026. Only the background of the map. |

2. Check that they are the files of December 2026. A file that the city changed since then says `FAILED`. You can still use it, but the
   results can be different.

   ```sh
   curl -sO https://gitlab.com/usmcamp0811/dotfiles/-/raw/nixos/packages/walking-paths/sources.sha256
   sha256sum -c sources.sha256
   ```

3. Copy the edges of the pavement from the drawings ([`dgn8-to-gpkg`](../dgn8-to-gpkg/README.md)):

   ```sh
   nix run --refresh "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#dgn8-to-gpkg" -- \
     3s1w25.dgn 3s1w36.dgn 3s1e30.dgn 3s1e31.dgn --layer 6 --crs ESRI:102629 --output pavement.gpkg
   ```

4. Measure the streets ([`roadwidth`](../roadwidth/README.md)). It downloads the streets of today from OpenStreetMap:

   ```sh
   nix run --refresh "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#roadwidth" -- collect \
     --bbox -86.5860 34.7368 -86.5695 34.7478 --output widths --pavement-file pavement.gpkg
   ```

5. Draw the paths. This replaces the results of an earlier run in the same directory:

   ```sh
   nix run --refresh "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#walking-paths" -- \
     --widths widths --output paths
   ```

6. Look at it. [`mrsid-decode`](../packages/mrsid-decode/README.md) makes the photo `five-points.tif` from `3S1W.sid`. The map also
   opens without it:

   ```sh
   nix run nixpkgs#qgis -- five-points.tif paths/walking-paths.gpkg
   ```

   Add all layers. Then show one option at a time with the check boxes: they lie on top of each other.

| File in `paths/` | Contents |
| --- | --- |
| `walking-paths.gpkg` | All layers with their colors, for QGIS |
| `keep_two_way.geojson`, `one_way.geojson` | The shapes of each option, for a web page |
| `blocks.geojson` | A line for each block, also those with a sidewalk, with the layout of each option |
| `blocks.csv` | The same as a table |

## The options

A block with a sidewalk on one side gets no path. The other blocks get the first layout that fits.

Option `keep_two_way`: cars go in both directions.

| Width of the street | Layout | Blocks | Miles |
| --- | --- | --- | --- |
| 30 ft or more | 10 ft for a walkway and a solid barrier, two lanes | 13 | 1.0 |
| 24 to 30 ft | 6 ft walkway, two lanes of 9 ft or more | 23 | 1.6 |
| 18 to 24 ft | 6 ft walkway. 12 to 18 ft stay, and drivers wait for each other. | 57 | 4.4 |
| less than 18 ft | People and slow cars share the street | 23 | 1.6 |

Option `one_way`: cars go in one direction.

| Width of the street | Layout | Blocks | Miles |
| --- | --- | --- | --- |
| 28 ft or more | 6 ft walkway, 7 ft for parking, one lane of 15 ft or more | 20 | 1.4 |
| 16 to 28 ft | 6 ft walkway, one lane of 10 ft or more | 84 | 6.3 |
| less than 16 ft | People and slow cars share the street | 12 | 0.9 |

In both, 65 blocks (4.7 miles) have a sidewalk, and 2 very short pieces have no measurement. The counts are for the files and the
OpenStreetMap streets of December 2026.

| Number | Source |
| --- | --- |
| Walkway 6 ft: 5 ft to walk, and bending posts | dementstreet.com, "Barriers" |
| Solid barrier when 20 ft stay clear, so from 30 ft | dementstreet.com, "Barriers" |
| Lane 9 ft, parking 7 ft, one lane 15 ft next to parking, one lane about 10 ft | dementstreet.com, "One-way" |
| 12 ft for two directions that take turns | FHWA, [Small Town and Rural Multimodal Networks](https://www.fhwa.dot.gov/environment/bicycle_pedestrian/publications/small_towns/fhwahep17024_lg.pdf), "Yield Roadway". Below 15 ft it needs places to pull over. |
| Shared street | A choice of this program for streets where nothing else fits. The site does not describe it. |

- The width of a block is its 10th percentile, so the narrow parts decide.
- The blocks, homes and sidewalks are those of the [sidewalk simulation](../sidewalk-sim/README.md#the-map-data).
- The path stays on one side for the whole street: the side with more sidewalk today, or else with more homes.
- `measure_first` is true when 2 ft more or less changes the layout. `fire_truck_width` is true when 20 ft stay for cars.

To change a number or to add an option, change `OPTIONS` and `COLORS` at the start of `walking_paths.py`.
`nix build .#walking-paths` runs the tests.

## Limits

- Nobody measured on the ground. The drawing and the photo of the city differ by more than 2 ft at about half of the places.
- Most layouts leave less than the 20 ft that the city asks for on the routes of fire trucks. The fire marshal and the traffic
  engineers must check each street.
- `one_way` makes each street one-way without a plan for the directions. Neighbors need a way around, and main streets such as Holmes
  Avenue probably stay two-way.
- The rules do not know about cars that park there today, slope, drainage, traffic, speed or garbage trucks.
- The guide says that a pedestrian lane is temporary and does not replace a sidewalk. It must also be accessible: at most 2 percent
  cross slope.
- Paths stop before each corner. Crosswalks are not drawn.
- On a block with a part of a sidewalk, the path runs along the whole block.
- The drawing can be some feet away from the photo.

## Before you share it

- The terms of use of the city's files were not checked. Ask the city's GIS office before you publish the files or the photo. Until
  then, share this page: each person can download the files from the city.
- Streets are © OpenStreetMap contributors (ODbL). Name them, and Overture Maps for the homes, next to the map.
