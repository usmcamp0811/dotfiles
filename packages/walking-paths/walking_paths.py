#!/usr/bin/env python3
"""Draw painted walking paths on the streets that have no sidewalk, where the measured width leaves room for cars.

Input: the blocks of the sidewalk simulation (network.json) and the widths that roadwidth measured (transects.csv).
Output: a GeoPackage with one shape for each path, and one line for each block with the result. README.md has the rules.
"""

import argparse
import json
import sqlite3
from pathlib import Path

import geopandas
import numpy as np
import pandas
from shapely.geometry import LineString, Polygon

# Feet. From the FHWA guide "Small Town and Rural Multimodal Networks" (2016), pages 2-4, 2-20 and 5-7.
PATH_MINIMUM, PATH_PREFERRED = 5, 8
TWO_LANES = 18  # two lanes of 9 feet
ONE_SHARED_LANE = 12  # two directions share it, and one driver waits

SIDEWALK_COMPLETE = 0.9  # the same share as in the sidewalk simulation
NEAR_BLOCK_FT = 25  # a measurement belongs to a block of the same street when it is this close
MINIMUM_MEASUREMENTS = 3
UNCERTAINTY_FT = 2  # the city drawing and the city photo differ by more than this at about half of the places

HAS_SIDEWALK, TWO_WAY, YIELD, NARROW, UNKNOWN = (
    "has a sidewalk", "path and two lanes", "path and one shared lane", "too narrow", "not measured",
)  # fmt: skip
COLORS = {HAS_SIDEWALK: "120,120,120", TWO_WAY: "0,158,115", YIELD: "240,170,0", NARROW: "213,60,40", UNKNOWN: "150,60,170"}


def decide(width: float) -> tuple[str, float]:
    """The result for a street of this width in feet, and the width of the path."""
    if width >= PATH_MINIMUM + TWO_LANES:
        return TWO_WAY, min(PATH_PREFERRED, width - TWO_LANES)
    if width >= PATH_MINIMUM + ONE_SHARED_LANE:
        return YIELD, PATH_MINIMUM
    return NARROW, 0


def read_blocks(path, crs):
    network = json.loads(Path(path).read_text())
    table = pandas.DataFrame(network["blocks"])
    lines = [LineString(line) for line in table.pop("line")]
    return geopandas.GeoDataFrame(table, geometry=lines, crs=4326).to_crs(crs), network["credit"]


def read_widths(directory, crs):
    table = pandas.read_csv(Path(directory) / "transects.csv")
    table = table[table.status == "VALID"].reset_index(drop=True)
    for name in ("center", "left", "right"):
        table[name] = geopandas.GeoSeries.from_xy(table[f"{name}_lon"], table[f"{name}_lat"], crs=4326).to_crs(crs)
    return geopandas.GeoDataFrame(table, geometry="center", crs=crs)


def choose_side(blocks) -> np.ndarray:
    """One side for the whole street, as a direction: the side with more sidewalk today, or else with more homes."""
    ends = np.array([np.subtract(line.coords[-1], line.coords[0]) for line in blocks.geometry])
    along = ends[np.argmax(np.hypot(*ends.T))]
    left = np.array([-along[1], along[0]]) / np.hypot(*along)
    same_way = ends @ along > 0
    first = {name: np.where(same_way, blocks[f"{name}_left"], blocks[f"{name}_right"]).sum() for name in ("walk", "homes")}
    second = {name: np.where(same_way, blocks[f"{name}_right"], blocks[f"{name}_left"]).sum() for name in ("walk", "homes")}
    return left if (first["walk"], first["homes"]) >= (second["walk"], second["homes"]) else -left


def compass(direction) -> str:
    return ["east", "north", "west", "south"][round(np.degrees(np.arctan2(direction[1], direction[0])) / 90) % 4]


def draw(block, measured, side, width) -> Polygon:
    """A band of this width along the edge of the pavement, from the first to the last measurement of the block."""
    order = np.argsort([block.project(point) for point in measured.center])
    left, right = (np.array([(p.x, p.y) for p in measured[name]])[order] for name in ("left", "right"))
    use_left = ((left - right) @ side > 0)[:, None]
    edge, opposite = np.where(use_left, left, right), np.where(use_left, right, left)
    inner = edge + (opposite - edge) / np.linalg.norm(opposite - edge, axis=1)[:, None] * width
    return Polygon(np.vstack([edge, inner[::-1]])).buffer(0)


def plan(blocks, widths):
    blocks = blocks.assign(
        walk_left=blocks.left * blocks.length_ft, walk_right=blocks.right * blocks.length_ft
    )
    results, paths = [], []
    for street, group in blocks.groupby("street", sort=False):
        side = choose_side(group)
        on_street = widths[widths.street == street]
        for number, block in group.iterrows():
            measured = on_street[on_street.distance(block.geometry) < NEAR_BLOCK_FT]
            # The narrow parts decide. One narrow measurement does not.
            narrow = measured.width_ft.quantile(0.1) if len(measured) >= MINIMUM_MEASUREMENTS else np.nan
            result, path = UNKNOWN, 0
            if max(block.left, block.right) >= SIDEWALK_COMPLETE:
                result = HAS_SIDEWALK
            elif not np.isnan(narrow):
                result, path = decide(narrow)
            row = {
                "block": number,
                "street": street,
                "result": result,
                "length_ft": block.length_ft,
                "street_width_ft": round(measured.width_ft.median(), 1),
                "narrow_width_ft": round(narrow, 1),
                "path_width_ft": round(path, 1),
                "left_for_cars_ft": round(narrow - path, 1),
                "side": compass(side) if path else None,
                "homes": block.homes_left + block.homes_right,
                "measure_first": result in (TWO_WAY, YIELD, NARROW)
                and len({decide(narrow + change)[0] for change in (-UNCERTAINTY_FT, 0, UNCERTAINTY_FT)}) > 1,
            }
            results.append(row | {"geometry": block.geometry})
            if path:
                paths.append(row | {"geometry": draw(block.geometry, measured, side, path)})
    return [geopandas.GeoDataFrame(rows, columns=list(results[0]), geometry="geometry", crs=blocks.crs) for rows in (results, paths)]


def style(kind) -> str:
    """Colors for QGIS, which reads them from the file."""
    symbols = {
        "line": '<layer class="SimpleLine"><Option type="Map"><Option name="line_color" type="QString" value="{},255"/>'
        '<Option name="line_width" type="QString" value="0.7"/></Option></layer>',
        "fill": '<layer class="SimpleFill"><Option type="Map"><Option name="color" type="QString" value="{},190"/>'
        '<Option name="outline_color" type="QString" value="255,255,255,255"/>'
        '<Option name="outline_width" type="QString" value="0.3"/></Option></layer>',
    }
    categories = "".join(f'<category render="true" value="{r}" label="{r}" symbol="{i}"/>' for i, r in enumerate(COLORS))
    drawn = "".join(f'<symbol type="{kind}" name="{i}">{symbols[kind].format(c)}</symbol>' for i, c in enumerate(COLORS.values()))
    return (
        '<!DOCTYPE qgis><qgis styleCategories="Symbology"><renderer-v2 type="categorizedSymbol" attr="result">'
        f"<categories>{categories}</categories><symbols>{drawn}</symbols></renderer-v2></qgis>"
    )


def write(path, results, paths):
    path.unlink(missing_ok=True)
    results.to_file(path, layer="blocks", driver="GPKG")
    paths.to_file(path, layer="walking_paths", driver="GPKG")
    with sqlite3.connect(path) as file:
        file.execute(
            "CREATE TABLE layer_styles (id INTEGER PRIMARY KEY AUTOINCREMENT, f_table_catalog TEXT, f_table_schema TEXT,"
            " f_table_name TEXT, f_geometry_column TEXT, styleName TEXT, styleQML TEXT, styleSLD TEXT, useAsDefault BOOLEAN,"
            " description TEXT, owner TEXT, ui TEXT, update_time DATETIME DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')))"
        )
        for layer, kind in (("blocks", "line"), ("walking_paths", "fill")):
            file.execute(
                "INSERT INTO layer_styles (f_table_catalog, f_table_schema, f_table_name, f_geometry_column, styleName, styleQML,"
                " styleSLD, useAsDefault, description, owner) VALUES ('', '', ?, 'geom', 'result', ?, '', 1, '', '')",
                (layer, style(kind)),
            )
        file.execute("INSERT INTO gpkg_contents (table_name, data_type, identifier) VALUES ('layer_styles', 'attributes', 'layer_styles')")


def main():
    parser = argparse.ArgumentParser(description="Draw painted walking paths where a street has no sidewalk and is wide enough.")
    parser.add_argument("--widths", required=True, type=Path, metavar="DIR", help="results of roadwidth collect")
    parser.add_argument("--streets", required=True, type=Path, metavar="FILE", help="network.json of the sidewalk simulation")
    parser.add_argument("--crs", default="ESRI:102629", help="projection in feet for the drawing (default: Alabama East)")
    parser.add_argument("--output", required=True, type=Path, metavar="FILE.gpkg")
    options = parser.parse_args()

    blocks, credit = read_blocks(options.streets, options.crs)
    results, paths = plan(blocks, read_widths(options.widths, options.crs))
    write(options.output, results, paths)
    results.drop(columns="geometry").to_csv(options.output.with_suffix(".csv"), index=False)

    for result in COLORS:
        found = results[results.result == result]
        print(f"{result:26} {len(found):4} blocks {found.length_ft.sum() / 5280:6.1f} miles {found.homes.sum():5} homes")
    print(f"{results.measure_first.sum()} blocks are within {UNCERTAINTY_FT} ft of another result: measure these on the ground.")
    print(credit)


if __name__ == "__main__":
    main()
