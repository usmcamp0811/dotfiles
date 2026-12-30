# walking-paths

Makes a map to plan painted walkways in Five Points and the Mill District in Huntsville, Alabama. It shows the road as it is today,
and has a walkway for each side of each block that you can turn on or off. **You decide** which blocks get one: the map shows if it
fits. It also writes files for a web page.

## Make the map again

These steps start from the files of the city and end with the map. Use one new directory for all of them.

1. Download the files from the city's [Data Depot](https://maps.huntsvilleal.gov/datadepot/) into the directory:

   | File | What it is |
   | --- | --- |
   | `3s1w25.dgn`, `3s1w36.dgn`, `3s1e30.dgn`, `3s1e31.dgn` | Base Maps, DGN: the edges of the pavement, and the sidewalks |
   | `queryrackspace.pdf` | Metadata of the base maps, which explains the layers |
   | `3S1W.sid` | Aerial photo of 2026. Only the background of the map. |

2. Check that they are the files of December 2026. A file that the city changed since then says `FAILED`. You can still use it, but the
   results can be different.

   ```sh
   curl -sO https://gitlab.com/usmcamp0811/dotfiles/-/raw/nixos/packages/walking-paths/sources.sha256
   sha256sum -c sources.sha256
   ```

3. Copy the edges of the pavement (layer 6) and the sidewalks (layer 10) from the drawings
   ([`dgn8-to-gpkg`](../dgn8-to-gpkg/README.md)):

   ```sh
   nix run --refresh "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#dgn8-to-gpkg" -- \
     3s1w25.dgn 3s1w36.dgn 3s1e30.dgn 3s1e31.dgn --layer 6 --crs ESRI:102629 --output pavement.gpkg
   nix run --refresh "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#dgn8-to-gpkg" -- \
     3s1w25.dgn 3s1w36.dgn 3s1e30.dgn 3s1e31.dgn --layer 10 --crs ESRI:102629 --output sidewalks.gpkg
   ```

4. Measure the streets ([`roadwidth`](../roadwidth/README.md)). It downloads the streets of today from OpenStreetMap:

   ```sh
   nix run --refresh "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#roadwidth" -- collect \
     --bbox -86.5860 34.7368 -86.5695 34.7478 --output widths --pavement-file pavement.gpkg
   ```

5. Make the map:

   ```sh
   nix run --refresh "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#walking-paths" -- \
     --widths widths --pavement pavement.gpkg --sidewalks sidewalks.gpkg --output paths
   ```

   With the files of December 2026 it says `183 blocks. 360 walkways, two for each measured block. 116 are on.`

6. Look at it. [`mrsid-decode`](../packages/mrsid-decode/README.md) makes the photo `five-points.tif` from `3S1W.sid`. The map also
   opens without it:

   ```sh
   nix run nixpkgs#qgis -- five-points.tif paths/walking-paths.gpkg
   ```

   Add all layers.

## The layers

Each layer is in `paths/walking-paths.gpkg` for QGIS, and in a `.geojson` file with the same name for a web page.

| Layer | Contents |
| --- | --- |
| `wide_enough` | Green road. A walkway and two lanes fit. |
| `could_go_either_way` | Yellow road. Measure it on the ground first. |
| `needs_one_way` | Red road. A walkway and two lanes do not fit. |
| `centerlines` | Yellow. The middle of each block, with its width and the share of each side that has a sidewalk today (0 to 1) |
| `road_edges` | Red. The edges of the pavement in the city's drawing |
| `sidewalks_today` | Blue. The outlines of sidewalks in the city's drawing. It also has driveways and front walks. |
| `walkways` | Green when it is on. One shape for each side of each block, along the edge of the road |

## What is possible

Each block without a complete sidewalk is in one of three layers. A walkway of 6 ft and two lanes of 9 ft need 24 ft. A width can be
about 2 ft wrong, so the clear answers start 2 ft away from that:

| Layer | Width of the narrow parts | Blocks | Miles |
| --- | --- | --- | --- |
| `wide_enough` | 26 ft or more. This also leaves 20 ft for a fire truck. | 28 | 2.0 |
| `could_go_either_way` | 22 to 26 ft | 20 | 1.5 |
| `needs_one_way` | less than 22 ft. Look at `left_for_cars_ft`: below 10 ft, one lane is tight too. | 68 | 5.1 |

With `--walkway`, the limits move with the width of the walkway.

## The walkways

Fields of `walkways`:

| Field | Meaning |
| --- | --- |
| `block`, `side` | Together they name one walkway, for example block 101, `west`. `block` is the position in `network.json` of the simulation. |
| `show` | On or off |
| `walkway_ft` | 6 ft: 5 to walk, and a row of posts. Change it with `--walkway`. |
| `narrow_width_ft` | The width of the narrow parts of the block (10th percentile) |
| `left_for_cars_ft` | `narrow_width_ft` less one walkway. With both sides on, take off `walkway_ft` once more. |
| `sidewalk_today` | The share of this side that has a sidewalk today |

## Turn a walkway on or off

1. In QGIS, select the layer `walkways` and click the pencil (Toggle Editing).
2. Zoom in until the walkways that are off show as dashed outlines.
3. Click a walkway with the Identify tool, open its form, and change `show`.
4. Save the edits.
5. Run step 5 again with the same `--output`. It keeps your choices and writes the `.geojson` files with them.

A new map starts with one side on for each block without a sidewalk: the side with more sidewalk today, or else with more homes. That is
only a start. To begin again, delete the directory `paths`. Changes other than `show`, such as a moved corner, are lost in step 5.

## Which sidewalk data to believe

There are two sources. `sidewalk_today` is from the [sidewalk simulation](../sidewalk-sim/README.md#the-map-data): a city map of 2018,
OpenStreetMap, and corrections by a neighbor. `sidewalks_today` is the drawing. They were compared on both sides of 180 blocks and
mostly agree. Where they do not, for example on Stevens Avenue, the simulation has sidewalks that are missing in the drawing. Use the
simulation to know if there is a sidewalk, and the drawing to see where it is.

`nix build .#walking-paths` runs the tests.

## Limits

- This is a drawing to talk about, not a design. It does not know about parked cars, slope, drainage, traffic or speed. City engineers
  must check each street, and the fire marshal too: the city asks for 20 ft of clear width on the routes of fire trucks.
- Nobody measured on the ground. The drawing and the photo of the city differ by more than 2 ft at about half of the places.
- The drawing can be some feet away from the photo.
- Walkways stop before each corner. Crosswalks are not drawn.
- Three short blocks have no width and no walkway.

## Before you share it

- The terms of use of the city's files were not checked. Ask the city's GIS office before you publish the files or the photo. Until
  then, share this page: each person can download the files from the city.
- Streets are © OpenStreetMap contributors (ODbL). Name them, and Overture Maps for the homes, next to the map.
