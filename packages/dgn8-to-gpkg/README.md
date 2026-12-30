# dgn8-to-gpkg

Copies the lines of one layer from MicroStation **V8** drawings (`.dgn`) to a GeoPackage, for QGIS and for
[`roadwidth`](../roadwidth/README.md). GDAL and QGIS from nixpkgs read only the older V7 drawings.

## Run it

List the layers and the number of elements on each:

```sh
nix run --refresh "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#dgn8-to-gpkg" -- drawing.dgn
```

Copy one layer from one or more drawings:

```sh
nix run --refresh "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#dgn8-to-gpkg" -- \
  drawing1.dgn drawing2.dgn --layer <NAME> --crs <PROJECTION> --output lines.gpkg
```

The drawing does not say which map projection it uses. Get it from the publisher. `--units` is the number of drawing units in one
unit of the projection; the default is 1000. Check the result on an aerial photo in QGIS: a wrong value puts it at the wrong place.

## Example: streets of Five Points in Huntsville, Alabama

The city's [Data Depot](https://maps.huntsvilleal.gov/datadepot/) has base maps under Base Maps, DGN. Each file is one section of the
federal land survey: `3s1w25.dgn` is township 3 south, range 1 west, section 25. These four cover the neighborhood:

```sh
nix run --refresh "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#dgn8-to-gpkg" -- \
  3s1w25.dgn 3s1w36.dgn 3s1e30.dgn 3s1e31.dgn --layer 6 --crs ESRI:102629 --output city-pavement.gpkg
```

| Layer | Contents, from the city's `BaseMap_metadata.pdf` |
| --- | --- |
| `6` | Street pavement, also private and proposed streets |
| `7` | Parking lots |
| `8` | Secondary roads and trails |
| `10` | Sidewalks. The drawings also have driveways and patios on it. |
| `24` | Buildings |

## Limits

- The format has no public description. The program was made from the drawings of Huntsville and tested only with them. The start of
  `dgn8_to_gpkg.py` explains the format.
- It copies lines, line strings, shapes and arcs. It reports ellipses and curves that it did not copy, and ignores text and cells.
- Only 2D drawings with one model work.

| Message | Meaning |
| --- | --- |
| `not an OLE2 structured storage file` | This is not a V8 drawing. Try `ogr2ogr`, which reads V7. |
| `Unknown data at byte ...` | The drawing has something that the program does not know. It writes nothing. |
| `No lines on layer ...` | List the layers first: the name must be the same. |

`nix build .#dgn8-to-gpkg` runs the tests.
