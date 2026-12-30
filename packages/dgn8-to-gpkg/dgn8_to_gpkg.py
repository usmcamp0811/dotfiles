#!/usr/bin/env python3
"""Copy the lines and shapes of one layer from MicroStation V8 drawings (.dgn) to a GeoPackage.

A V8 drawing is an OLE compound file. Two of its streams matter here, both compressed with zlib after 16 bytes:

  Dgn^Nm/$1                    tables, with the names of the layers
  Dgn-Md/#000000/Dgn^G/$1      the elements of the first model

A stream is a row of records. All numbers are little-endian. Offsets in a record:

  0    u8    type
  8    u32   length of the record in 16-bit words; 4 unused bytes come before each record
  12   u32   id of the layer (elements)
  104  ...   geometry, 2D, 64-bit floats in drawing units

The format has no public description. This was found by looking at the base maps of Huntsville, Alabama, and works for
drawings like them. The program stops when a record does not fit, instead of returning a part of the drawing.
"""

import argparse
import struct
import sys
import zlib
from collections import Counter
from pathlib import Path

import geopandas
import numpy as np
import olefile
from shapely.geometry import LineString

NAMES = ["Dgn^Nm", "$1"]
ELEMENTS = ["Dgn-Md", "#000000", "Dgn^G", "$1"]
LINE, LINE_STRING, SHAPE, CURVE, ELLIPSE, ARC = 3, 4, 6, 11, 15, 16
HEADERS = {2: "cell", 12: "chain", 14: "complex shape"}  # their parts follow as elements of their own
TEXT = 17
TABLE_ENTRY, LAYER_TABLE = 95, 1
ARC_STEP = np.radians(3)


class DrawingError(Exception):
    pass


def records(drawing, stream):
    if not drawing.exists(stream):
        raise DrawingError(f"There is no stream {'/'.join(stream)}. Is this a V8 drawing with one model?")
    data = zlib.decompressobj().decompress(drawing.openstream(stream).read()[16:])
    position = 0
    while position < len(data):
        size = 4 + 2 * struct.unpack_from("<I", data, position + 8)[0] if position + 12 <= len(data) else 0
        if size < 20 or position + size > len(data):
            raise DrawingError(f"Unknown data at byte {position} of {len(data)} in {'/'.join(stream)}.")
        yield data[position + 4 : position + size]
        position += size


def layer_names(drawing) -> dict:
    names = {}
    for record in records(drawing, NAMES):
        if record[0] == TABLE_ENTRY and struct.unpack_from("<I", record, 12)[0] == LAYER_TABLE and len(record) > 116:
            identifier, length = struct.unpack_from("<I", record, 32)[0], struct.unpack_from("<I", record, 112)[0]
            names[identifier] = record[116 : 116 + length].decode("latin-1").strip("\0 ")
    return names


def points(record) -> np.ndarray | None:
    """The points of an element in drawing units. None for a type without a line."""
    kind = record[0]
    if kind == LINE:
        return np.array(struct.unpack_from("<4d", record, 104)).reshape(2, 2)
    if kind in (LINE_STRING, SHAPE):
        count = struct.unpack_from("<I", record, 104)[0]
        return np.array(struct.unpack_from(f"<{2 * count}d", record, 112)).reshape(count, 2)
    if kind == ARC:
        start, sweep, first, second, rotation, x, y = struct.unpack_from("<7d", record, 104)
        angles = np.linspace(start, start + sweep, max(2, int(abs(sweep) / ARC_STEP) + 2))
        along, across = first * np.cos(angles), second * np.sin(angles)
        cosine, sine = np.cos(rotation), np.sin(rotation)
        return np.column_stack([x + along * cosine - across * sine, y + along * sine + across * cosine])
    return None


def read(path, layer, units) -> tuple[list, Counter, Counter]:
    with olefile.OleFileIO(path) as drawing:
        names = layer_names(drawing)
        lines, skipped, layers = [], Counter(), Counter()
        for record in records(drawing, ELEMENTS):
            name = names.get(struct.unpack_from("<I", record, 12)[0], "")
            layers[name] += 1
            if name != layer or record[0] in HEADERS or record[0] == TEXT:
                continue
            found = points(record)
            if found is None:
                skipped[record[0]] += 1
            elif len(found) > 1 and np.ptp(found, axis=0).max() > 0:
                lines.append(LineString(found / units))
    return lines, skipped, layers


def main():
    parser = argparse.ArgumentParser(description="Copy the lines of one layer of MicroStation V8 drawings to a GeoPackage.")
    parser.add_argument("drawings", nargs="+", type=Path, metavar="FILE.dgn")
    parser.add_argument("--layer", help="name of the layer; without it, only list the layers")
    parser.add_argument("--crs", help="map projection of the drawing, for example ESRI:102629")
    parser.add_argument("--units", type=float, default=1000, help="drawing units in one unit of the projection (default: 1000)")
    parser.add_argument("--output", type=Path, metavar="FILE.gpkg")
    options = parser.parse_args()
    if options.layer and not (options.crs and options.output):
        parser.error("--layer needs --crs and --output")

    shapes, sources, missed = [], [], Counter()
    for path in options.drawings:
        try:
            lines, skipped, layers = read(path, options.layer, options.units)
        except (DrawingError, OSError, zlib.error, struct.error) as error:
            sys.exit(f"{path}: {error}")
        if options.layer:
            print(f"{path.name}: {len(lines)} lines")
        else:
            print(f"{path.name}: " + ", ".join(f"{name or '(none)'}: {count}" for name, count in layers.most_common()))
        shapes += lines
        sources += [path.name] * len(lines)
        missed += skipped
    if missed:
        print(f"Not copied, by element type: {dict(missed)}", file=sys.stderr)
    if options.layer:
        if not shapes:
            sys.exit(f"No lines on layer {options.layer}.")
        table = geopandas.GeoDataFrame({"drawing": sources}, geometry=shapes, crs=options.crs)
        table.to_file(options.output, layer=f"layer_{options.layer}", driver="GPKG")


if __name__ == "__main__":
    main()
