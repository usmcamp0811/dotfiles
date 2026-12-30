# mrsid-decode

Reads MrSID images (`.sid`), a format that cities and counties often use for aerial photos, and converts them to GeoTIFF or
other formats. GDAL and QGIS from nixpkgs have no reader for it.

The package has the vendor's programs from the free MrSID Decode SDK (Extensis, before that LizardTech). There is no source
code to build. It runs on x86_64 Linux.

| Program | Purpose |
| --- | --- |
| `mrsidinfo` | Shows the size, the pixel size and the position of an image |
| `mrsiddecode` | Converts an image, or a part of it |

## Look at an image

```sh
nix shell --refresh "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#mrsid-decode" -c mrsidinfo photo.sid
```

`X res` is the pixel size, `X UL` and `Y UL` are the upper left corner. Their unit is the unit of the map projection, for example
feet. The projection is in the `.sid.aux.xml` file, if the publisher supplies one.

## Convert a part of an image

A whole image can be very large: a 2 GB `.sid` file can become a 33 GB GeoTIFF. `mrsidinfo` shows this as `nominal size`. Cut out
the part that you need:

```sh
nix run --refresh "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#mrsid-decode" -- \
  -i photo.sid -o part.tif -of tifg \
  -coord geo -ulxy <WEST> <NORTH> -wh <WIDTH> <HEIGHT>
```

- `-of tifg` writes a GeoTIFF. `-of tif` writes a TIFF without a position.
- With `-coord geo`, all four numbers are in the unit of the map projection. `-wh` is **not** in pixels then.
- `-s 1` halves the resolution, `-s 2` divides it by four, and so on.

### Example: Five Points in Huntsville, Alabama

The photo is `3S1W.sid` from the city's [Data Depot](https://maps.huntsvilleal.gov/datadepot/), Aerial Imagery, 2026, MrSIDS. The
projection is NAD 1983 State Plane Alabama East in US feet (`ESRI:102629`).

```sh
nix run --refresh "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#mrsid-decode" -- \
  -i 3S1W.sid -o five-points.tif -of tifg \
  -coord geo -ulxy 429726 1546589 -wh 5593 4628
```

The result has 16796 x 13898 pixels of 4 inches, and 700 MB. [`roadwidth`](../../roadwidth/README.md) measures streets in it.

To get the numbers for another place, convert the corners from degrees:

```sh
echo "<LATITUDE> <LONGITUDE>" | nix shell nixpkgs#proj -c cs2cs -f %.0f EPSG:4269 +to ESRI:102629
```

Latitude comes first; the answer is X, then Y. Convert all four corners and take the smallest X and the largest Y for `-ulxy`:
the grid of the projection is a little rotated against north.

## Problems

| Problem | Cause and solution |
| --- | --- |
| `TIFFAppendToStrip: Write error` | The disk is full. Often `-wh` was in pixels and the output is too large. |
| White places without an image | The part goes past the edge of the photo. Use the next photo. |
| `hash mismatch` or 404 in the build | The vendor changed the download. See the next section. |

## Update the package

1. Find the new file name on the [SDK page](https://www.extensis.com/support/developers).
2. Change `version`, `url` and `hash` in [`default.nix`](./default.nix). The file name also has the name of the compiler.
3. Run `nix build .#mrsid-decode`. The build decodes a sample image from the vendor and compares it with the vendor's result.

The license is in `share/doc/mrsid-decode/LICENSE.pdf` of the package.
