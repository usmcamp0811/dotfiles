# walking-paths

Draws painted walking paths on the streets of Five Points and the Mill District in Huntsville, Alabama that have no sidewalk. It uses
the measured width of each street to see if a path fits. The result is a map file for QGIS and a table.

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

5. Draw the paths. This writes `walking-paths.gpkg` and `walking-paths.csv`, and replaces them if they exist:

   ```sh
   nix run --refresh "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#walking-paths" -- \
     --widths widths --output walking-paths.gpkg
   ```

6. Look at it. [`mrsid-decode`](../packages/mrsid-decode/README.md) makes the photo `five-points.tif` from `3S1W.sid`. The map also
   opens without it:

   ```sh
   nix run nixpkgs#qgis -- five-points.tif walking-paths.gpkg
   ```

Expected result with the files and the OpenStreetMap streets of December 2026:

| Result | Color | Blocks | Miles |
| --- | --- | --- | --- |
| has a sidewalk | gray | 65 | 4.7 |
| path and two lanes | green | 42 | 3.0 |
| path and one shared lane | orange | 57 | 4.4 |
| too narrow | red | 17 | 1.2 |
| not measured | purple | 2 | 0.05 |

## The rules

The widths come from the guide of the Federal Highway Administration,
[Small Town and Rural Multimodal Networks](https://www.fhwa.dot.gov/environment/bicycle_pedestrian/publications/small_towns/fhwahep17024_lg.pdf)
(2016): a pedestrian lane is at least 5 ft and better 8 ft (page 5-7), and two lanes need 18 ft (page 2-20). A yield roadway, where
two directions share one lane, is 12 to 20 ft (chapter 2). Below 15 ft it needs places to pull over.

| Width of the street | Result |
| --- | --- |
| 23 ft or more | A path of 5 to 8 ft. Two lanes stay. |
| 17 to 23 ft | A path of 5 ft. 12 to 18 ft stay, and drivers wait for each other. |
| less than 17 ft | No path |

- The width of a block is its 10th percentile, so the narrow parts decide.
- A block has a sidewalk when one side is 90 percent complete. The blocks, homes and sidewalks are those of the
  [sidewalk simulation](../sidewalk-sim/README.md#the-map-data).
- The path stays on one side for the whole street: the side with more sidewalk today, or else with more homes.
- `measure_first` is true when 2 ft more or less changes the result.

To change a rule, change the constants at the start of `walking_paths.py`. `nix build .#walking-paths` runs the tests.

## Limits

- Nobody measured on the ground. The drawing and the photo of the city differ by more than 2 ft at about half of the places.
- The rules do not know about parked cars, slope, drainage, traffic, speed, garbage trucks or fire trucks. Parking next to a path takes
  7 to 8 ft more. The city's traffic engineers and the fire department must check each street.
- The guide says that a pedestrian lane is temporary and does not replace a sidewalk. It must also be accessible: at most 2 percent
  cross slope.
- Paths stop before each corner. Crosswalks are not drawn.
- On a block with a part of a sidewalk, the path runs along the whole block.
- The drawing can be some feet away from the photo.

## Before you share it

- The terms of use of the city's files were not checked. Ask the city's GIS office before you publish the files or the photo. Until
  then, share this page: each person can download the files from the city.
- Streets are © OpenStreetMap contributors (ODbL). Name them, and Overture Maps for the homes, next to the map.
