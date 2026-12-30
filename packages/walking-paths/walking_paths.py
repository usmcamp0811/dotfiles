#!/usr/bin/env python3
"""Draw painted walking paths on the streets that have no sidewalk. The measured width of the street decides the layout.

Input: the blocks of the sidewalk simulation (network.json) and the widths that roadwidth measured (transects.csv).
Output: a map with one layer for each option, and one with all blocks. README.md has the rules.
"""

import argparse
import json
import sqlite3
from pathlib import Path

import geopandas
import numpy as np
import pandas
from shapely.geometry import LineString, Polygon

# Feet. The layouts of https://dementstreet.com, "One-way" and "Barriers". README.md has the source of each number.
WALKWAY = 6  # 5 to walk, and a row of posts that bend
WALKWAY_SOLID = 10  # with a barrier that does not bend
PARKING = 7
TWO_LANES = 18  # two lanes of 9 feet
TAKE_TURNS = 12  # two directions share one lane, and one driver waits
ONE_LANE = 10
ONE_LANE_AT_PARKING = 15
FIRE_TRUCK = 20  # clear width that the city asks for on the routes of fire trucks

SIDEWALK_COMPLETE = 0.9  # the same share as in the sidewalk simulation
NEAR_BLOCK_FT = 25  # a measurement belongs to a block of the same street when it is this close
MINIMUM_MEASUREMENTS = 3
OUTLIER = 1.5  # a place this many times wider than the block is a parking lot or a corner, and is not drawn
UNCERTAINTY_FT = 2  # the city drawing and the city photo differ by more than this at about half of the places

SOLID, TWO_WAY, TURNS = "walkway with solid barrier, two lanes", "walkway, two lanes", "walkway, cars take turns"
ONE_WAY_PARKING, ONE_WAY, PARKED = "walkway, parking, one lane", "walkway, one lane", "parking"
SHARED = "slow street, shared"
HAS_SIDEWALK, UNKNOWN = "has a sidewalk", "not measured"

# Each option: the smallest width of the street, the layout, and the widths of the walkway and of the parking.
# The first line that fits counts. Below the last line, people and cars share the whole street.
OPTIONS = {
    "keep_two_way": [
        (WALKWAY_SOLID + FIRE_TRUCK, SOLID, WALKWAY_SOLID, 0),
        (WALKWAY + TWO_LANES, TWO_WAY, WALKWAY, 0),
        (WALKWAY + TAKE_TURNS, TURNS, WALKWAY, 0),
    ],
    "one_way": [
        (WALKWAY + PARKING + ONE_LANE_AT_PARKING, ONE_WAY_PARKING, WALKWAY, PARKING),
        (WALKWAY + ONE_LANE, ONE_WAY, WALKWAY, 0),
    ],
}
COLORS = {
    "keep_two_way": {SOLID: "0,95,75", TWO_WAY: "0,170,130", TURNS: "245,170,0", SHARED: "225,70,120"},
    "one_way": {ONE_WAY_PARKING: "0,80,170", ONE_WAY: "40,150,230", PARKED: "150,150,165", SHARED: "225,70,120"},
    "blocks": {HAS_SIDEWALK: "120,120,120", UNKNOWN: "150,60,170"},
}


def decide(option: str, width: float) -> tuple[str, float, float]:
    """The layout for a street of this width in feet, and the widths of the walkway and of the parking."""
    for smallest, layout, walkway, parking in OPTIONS[option]:
        if width >= smallest:
            return layout, walkway, parking
    return SHARED, 0, 0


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


def draw(block, measured, side, start=0.0, width=None) -> Polygon:
    """A band along the street, this far from the edge of the pavement. Without a width, it goes to the other edge."""
    order = np.argsort([block.project(point) for point in measured.center])
    left, right = (np.array([(p.x, p.y) for p in measured[name]])[order] for name in ("left", "right"))
    use_left = ((left - right) @ side > 0)[:, None]
    edge, opposite = np.where(use_left, left, right), np.where(use_left, right, left)
    across = (opposite - edge) / np.linalg.norm(opposite - edge, axis=1)[:, None]
    inner = opposite if width is None else edge + across * (start + width)
    return Polygon(np.vstack([edge + across * start, inner[::-1]])).buffer(0)


def plan(blocks, widths) -> dict:
    """The layers of the map: all blocks, and the shapes of each option."""
    blocks = blocks.assign(walk_left=blocks.left * blocks.length_ft, walk_right=blocks.right * blocks.length_ft)
    layers = {"blocks": [], **{option: [] for option in OPTIONS}}
    for street, group in blocks.groupby("street", sort=False):
        side = choose_side(group)
        on_street = widths[widths.street == street]
        for number, block in group.iterrows():
            measured = on_street[on_street.distance(block.geometry) < NEAR_BLOCK_FT]
            # The narrow parts decide. One narrow measurement does not.
            narrow = measured.width_ft.quantile(0.1) if len(measured) >= MINIMUM_MEASUREMENTS else np.nan
            row = {
                "block": number,
                "street": street,
                "length_ft": block.length_ft,
                "homes": block.homes_left + block.homes_right,
                "street_width_ft": round(measured.width_ft.median(), 1),
                "narrow_width_ft": round(narrow, 1),
            }
            summary = row | {"layout": None, "side": compass(side), **{option: None for option in OPTIONS}}
            layers["blocks"].append(summary | {"geometry": block.geometry})
            summary = layers["blocks"][-1]
            if max(block.left, block.right) >= SIDEWALK_COMPLETE:
                summary["layout"] = HAS_SIDEWALK
            elif np.isnan(narrow):
                summary["layout"] = UNKNOWN
            else:
                drawn = measured[measured.width_ft <= OUTLIER * measured.width_ft.median()]
                for option in OPTIONS:
                    layout, walkway, parking = decide(option, narrow)
                    summary[option] = layout
                    near = {decide(option, narrow + change)[0] for change in (-UNCERTAINTY_FT, 0, UNCERTAINTY_FT)}
                    left = narrow - walkway - parking
                    shape = row | {
                        "layout": layout,
                        "side": compass(side) if walkway else "both",
                        "part_width_ft": walkway or round(narrow, 1),
                        "left_for_cars_ft": round(left, 1),
                        "fire_truck_width": bool(left >= FIRE_TRUCK),
                        "measure_first": len(near) > 1,
                        "geometry": draw(block.geometry, drawn, side, 0, walkway or None),
                    }
                    layers[option].append(shape)
                    if parking:
                        band = draw(block.geometry, drawn, side, walkway, parking)
                        layers[option].append(shape | {"layout": PARKED, "part_width_ft": parking, "geometry": band})
    return {name: geopandas.GeoDataFrame(rows, geometry="geometry", crs=blocks.crs) for name, rows in layers.items() if rows}


def style(kind, colors) -> str:
    """Colors for QGIS, which reads them from the file."""
    symbols = {
        "line": '<layer class="SimpleLine"><Option type="Map"><Option name="line_color" type="QString" value="{0},255"/>'
        '<Option name="line_width" type="QString" value="0.7"/></Option></layer>',
        "fill": '<layer class="SimpleFill"><Option type="Map"><Option name="color" type="QString" value="{0},190"/>'
        '<Option name="outline_color" type="QString" value="{0},255"/>'
        '<Option name="outline_width" type="QString" value="0.5"/></Option></layer>',
    }
    categories = "".join(f'<category render="true" value="{r}" label="{r}" symbol="{i}"/>' for i, r in enumerate(colors))
    drawn = "".join(f'<symbol type="{kind}" name="{i}">{symbols[kind].format(c)}</symbol>' for i, c in enumerate(colors.values()))
    return (
        '<!DOCTYPE qgis><qgis styleCategories="Symbology"><renderer-v2 type="categorizedSymbol" attr="layout">'
        f"<categories>{categories}</categories><symbols>{drawn}</symbols></renderer-v2></qgis>"
    )


def write(directory, layers):
    """walking-paths.gpkg for QGIS, a GeoJSON file of each layer for a web page, and blocks.csv."""
    directory.mkdir(parents=True, exist_ok=True)
    path = directory / "walking-paths.gpkg"
    path.unlink(missing_ok=True)
    for name, table in layers.items():
        table.to_file(path, layer=name, driver="GPKG")
        table.to_crs(4326).to_file(directory / f"{name}.geojson", driver="GeoJSON", COORDINATE_PRECISION=7)
    layers["blocks"].drop(columns="geometry").to_csv(directory / "blocks.csv", index=False)
    with sqlite3.connect(path) as file:
        file.execute(
            "CREATE TABLE layer_styles (id INTEGER PRIMARY KEY AUTOINCREMENT, f_table_catalog TEXT, f_table_schema TEXT,"
            " f_table_name TEXT, f_geometry_column TEXT, styleName TEXT, styleQML TEXT, styleSLD TEXT, useAsDefault BOOLEAN,"
            " description TEXT, owner TEXT, ui TEXT, update_time DATETIME DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')))"
        )
        for layer in layers:
            file.execute(
                "INSERT INTO layer_styles (f_table_catalog, f_table_schema, f_table_name, f_geometry_column, styleName, styleQML,"
                " styleSLD, useAsDefault, description, owner) VALUES ('', '', ?, 'geom', 'layout', ?, '', 1, '', '')",
                (layer, style("line" if layer == "blocks" else "fill", COLORS[layer])),
            )
        file.execute("INSERT INTO gpkg_contents (table_name, data_type, identifier) VALUES ('layer_styles', 'attributes', 'layer_styles')")


def main():
    parser = argparse.ArgumentParser(description="Draw painted walking paths on streets that have no sidewalk.")
    parser.add_argument("--widths", required=True, type=Path, metavar="DIR", help="results of roadwidth collect")
    parser.add_argument("--streets", required=True, type=Path, metavar="FILE", help="network.json of the sidewalk simulation")
    parser.add_argument("--crs", default="ESRI:102629", help="projection in feet for the drawing (default: Alabama East)")
    parser.add_argument("--output", required=True, type=Path, metavar="DIR", help="directory for the results")
    options = parser.parse_args()

    blocks, credit = read_blocks(options.streets, options.crs)
    layers = plan(blocks, read_widths(options.widths, options.crs))
    write(options.output, layers)
    results = layers["blocks"]

    for option in ("layout", *OPTIONS):
        print("today" if option == "layout" else option)
        for layout, found in results.groupby(option):
            print(f"  {layout:38} {len(found):4} blocks {found.length_ft.sum() / 5280:5.1f} miles {found.homes.sum():5} homes")
    print(credit)


if __name__ == "__main__":
    main()
