#!/usr/bin/env python3
"""Make a map to plan painted walkways: the road as it is, and a walkway for each side of each block to turn on or off.

Input: the blocks of the sidewalk simulation (network.json), the widths that roadwidth measured (transects.csv), and the lines of the
pavement and the sidewalks from the drawings of the city. README.md explains the layers.
"""

import argparse
import json
import sqlite3
from pathlib import Path

import geopandas
import numpy as np
import pandas
from shapely.geometry import LineString, Polygon

# Feet
WALKWAY = 6  # 5 to walk, and a row of posts: https://dementstreet.com, "Barriers"
TWO_LANES = 18  # two lanes of 9: https://dementstreet.com, "One-way"
UNCERTAINTY = 2  # the city's drawing and photo differ by more than this at about half of the places
NEAR_BLOCK = 25  # a measurement belongs to a block of the same street when it is this close
NEAR_STREET = 45  # lines of the city are copied up to this distance from the middle of a street
MINIMUM_MEASUREMENTS = 3
OUTLIER = 1.5  # a place this many times wider than the block is a parking lot or a corner, and is not drawn
SIDEWALK_COMPLETE = 0.9  # the same share as in the sidewalk simulation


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


def road_class(width, walkway) -> str:
    """Is there room for a walkway and two lanes? The two clear answers stay true when the width is a little wrong."""
    needed = walkway + TWO_LANES
    if width >= needed + UNCERTAINTY:
        return "wide_enough"
    return "needs_one_way" if width < needed - UNCERTAINTY else "could_go_either_way"


def draw(block, measured, side, width=None) -> Polygon:
    """A band of this width along the edge of the pavement, on this side of the street. Without a width: the whole road."""
    order = np.argsort([block.project(point) for point in measured.center])
    left, right = (np.array([(p.x, p.y) for p in measured[name]])[order] for name in ("left", "right"))
    use_left = ((left - right) @ side > 0)[:, None]
    edge, opposite = np.where(use_left, left, right), np.where(use_left, right, left)
    across = (opposite - edge) / np.linalg.norm(opposite - edge, axis=1)[:, None]
    inner = opposite if width is None else edge + across * width
    return Polygon(np.vstack([edge, inner[::-1]])).buffer(0)


def plan(blocks, widths, walkway=WALKWAY) -> tuple:
    """The middle of each block with its facts, the walkways of both sides, and the road of each block without a sidewalk."""
    blocks = blocks.assign(walk_left=blocks.left * blocks.length_ft, walk_right=blocks.right * blocks.length_ft)
    middles, walkways, roads = [], [], []
    for street, group in blocks.groupby("street", sort=False):
        first_side = choose_side(group)
        on_street = widths[widths.street == street]
        for number, block in group.iterrows():
            measured = on_street[on_street.distance(block.geometry) < NEAR_BLOCK]
            enough = len(measured) >= MINIMUM_MEASUREMENTS
            along = np.subtract(block.geometry.coords[-1], block.geometry.coords[0])
            first_is_left = along[0] * first_side[1] - along[1] * first_side[0] > 0
            today = {"left": block.left, "right": block.right}
            # The narrow parts decide how much is left. One narrow measurement does not.
            narrow = round(measured.width_ft.quantile(0.1), 1) if enough else None
            facts = {
                "block": number,
                "street": street,
                "length_ft": block.length_ft,
                "street_width_ft": round(measured.width_ft.median(), 1) if enough else None,
                "narrow_width_ft": narrow,
            }
            sides = {compass(first_side): first_is_left, compass(-first_side): not first_is_left}
            share = {f"sidewalk_{name}": round(today["left" if left else "right"], 2) for name, left in sides.items()}
            middles.append(facts | {f"sidewalk_{name}": share.get(f"sidewalk_{name}") for name in ("north", "south", "east", "west")}
                           | {"homes": block.homes_left + block.homes_right, "geometry": block.geometry})  # fmt: skip
            if not enough:
                continue
            drawn = measured[measured.width_ft <= OUTLIER * measured.width_ft.median()]
            if max(today.values()) < SIDEWALK_COMPLETE:
                roads.append(facts | {
                    "class": road_class(narrow, walkway),
                    "left_for_cars_ft": round(narrow - walkway, 1),
                    "homes": block.homes_left + block.homes_right,
                    "geometry": draw(block.geometry, drawn, first_side),
                })  # fmt: skip
            for direction in (first_side, -first_side):
                name = compass(direction)
                walkways.append(facts | {
                    "side": name,
                    # At the start: one side of each block that has no complete sidewalk. After that, a person decides.
                    "show": bool(direction is first_side and max(today.values()) < SIDEWALK_COMPLETE),
                    "walkway_ft": walkway,
                    "left_for_cars_ft": round(narrow - walkway, 1),
                    "sidewalk_today": share[f"sidewalk_{name}"],
                    "geometry": draw(block.geometry, drawn, direction, walkway),
                })  # fmt: skip
    roads = geopandas.GeoDataFrame(roads, columns=[*facts, "class", "left_for_cars_ft", "homes", "geometry"], crs=blocks.crs)
    return *(geopandas.GeoDataFrame(rows, geometry="geometry", crs=blocks.crs) for rows in (middles, walkways)), roads


def keep_choices(walkways, map_file):
    """Use the choices that a person made in the map of an earlier run."""
    if not map_file.exists() or "walkways" not in set(geopandas.list_layers(map_file).name):
        return walkways, 0
    earlier = geopandas.read_file(map_file, layer="walkways")
    choice = {(row.block, row.street, row.side): bool(row.show) for row in earlier.itertuples()}
    show = [choice.get((row.block, row.street, row.side), row.show) for row in walkways.itertuples()]
    return walkways.assign(show=show), len(choice)


def near_streets(path, blocks):
    """The lines of a drawing that are close to a street."""
    lines = geopandas.read_file(path).to_crs(blocks.crs)
    zone = blocks.buffer(NEAR_STREET).union_all()
    return lines[["geometry"]].clip(zone).explode(ignore_index=True)


def line(color, width, more="") -> str:
    return f'''<layer class="SimpleLine"><Option type="Map"><Option name="line_color" type="QString" value="{color}"/>
<Option name="line_width" type="QString" value="{width}"/>{more}</Option></layer>'''


DASHED = '<Option name="line_style" type="QString" value="dash"/>'
QGIS = '''<!DOCTYPE qgis><qgis styleCategories="Symbology|Labeling" labelsEnabled="{labels}">{content}</qgis>'''
SINGLE = '''<renderer-v2 type="singleSymbol"><symbols><symbol type="line" name="0">{}</symbol></symbols></renderer-v2>'''
WALKWAYS = f'''<renderer-v2 type="RuleRenderer"><rules key="all">
<rule key="on" symbol="0" filter="&quot;show&quot;" label="walkway: on"/>
<rule key="off" symbol="1" filter="NOT &quot;show&quot;" label="walkway: off" scalemaxdenom="2500"/></rules><symbols>
<symbol type="fill" name="0"><layer class="SimpleFill"><Option type="Map"><Option name="color" type="QString" value="0,170,140,170"/>
<Option name="outline_color" type="QString" value="0,120,100,255"/><Option name="outline_width" type="QString" value="0.4"/></Option>
</layer></symbol><symbol type="fill" name="1">{line("255,255,255,150", 0.25, DASHED)}</symbol></symbols></renderer-v2>
<labeling type="simple"><settings calloutType="simple"><text-style isExpression="1" fontFamily="Open Sans" fontSizeUnit="Point" fontSize="10" fontWeight="75" textOpacity="1"
fieldName="if(&quot;show&quot;, format_number(&quot;left_for_cars_ft&quot;, 0) || ' ft left for cars', NULL)" textColor="0,60,50,255">
<text-buffer bufferDraw="1" bufferSize="0.8" bufferSizeUnits="MM" bufferNoFill="1" bufferOpacity="1" bufferColor="255,255,255,255"/></text-style><placement placement="1" quadOffset="4" priority="5"/>
<rendering obstacle="0" scaleVisibility="1" scaleMin="1" scaleMax="2500"/></settings></labeling>'''
ROAD = '''<renderer-v2 type="singleSymbol"><symbols><symbol type="fill" name="0"><layer class="SimpleFill"><Option type="Map">
<Option name="color" type="QString" value="{0},150"/><Option name="outline_color" type="QString" value="{0},255"/>
<Option name="outline_width" type="QString" value="0.5"/></Option></layer></symbol></symbols></renderer-v2>'''
CLASSES = {"wide_enough": "0,170,70", "could_go_either_way": "255,190,0", "needs_one_way": "220,40,40"}
STYLES = {  # QGIS reads the colors from the file
    "centerlines": QGIS.format(labels=0, content=SINGLE.format(line("255,225,0,255", 0.4, DASHED))),
    "road_edges": QGIS.format(labels=0, content=SINGLE.format(line("230,30,30,255", 0.4))),
    "sidewalks_today": QGIS.format(labels=0, content=SINGLE.format(line("60,120,255,255", 0.4))),
    "walkways": QGIS.format(labels=1, content=WALKWAYS),
    **{name: QGIS.format(labels=0, content=ROAD.format(color)) for name, color in CLASSES.items()},
}


def write(directory, layers):
    """walking-paths.gpkg for QGIS, and a GeoJSON file of each layer for a web page."""
    directory.mkdir(parents=True, exist_ok=True)
    path, new = directory / "walking-paths.gpkg", directory / "new.gpkg"
    new.unlink(missing_ok=True)
    for name, table in layers.items():
        table.to_file(new, layer=name, driver="GPKG")
        table.to_crs(4326).to_file(directory / f"{name}.geojson", driver="GeoJSON", COORDINATE_PRECISION=7)
    with sqlite3.connect(new) as file:
        file.execute(
            "CREATE TABLE layer_styles (id INTEGER PRIMARY KEY AUTOINCREMENT, f_table_catalog TEXT, f_table_schema TEXT,"
            " f_table_name TEXT, f_geometry_column TEXT, styleName TEXT, styleQML TEXT, styleSLD TEXT, useAsDefault BOOLEAN,"
            " description TEXT, owner TEXT, ui TEXT, update_time DATETIME DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')))"
        )
        for layer in layers:
            file.execute(
                "INSERT INTO layer_styles (f_table_catalog, f_table_schema, f_table_name, f_geometry_column, styleName, styleQML,"
                " styleSLD, useAsDefault, description, owner) VALUES ('', '', ?, 'geom', 'default', ?, '', 1, '', '')",
                (layer, STYLES[layer]),
            )
        file.execute("INSERT INTO gpkg_contents (table_name, data_type, identifier) VALUES ('layer_styles', 'attributes', 'layer_styles')")
    new.replace(path)  # last, so that a failure keeps the choices in the earlier map


def main():
    parser = argparse.ArgumentParser(description="Make a map to plan painted walkways, one block at a time.")
    parser.add_argument("--widths", required=True, type=Path, metavar="DIR", help="results of roadwidth collect")
    parser.add_argument("--pavement", required=True, type=Path, metavar="FILE", help="edges of the pavement, from dgn8-to-gpkg")
    parser.add_argument("--sidewalks", required=True, type=Path, metavar="FILE", help="sidewalks of today, from dgn8-to-gpkg")
    parser.add_argument("--streets", required=True, type=Path, metavar="FILE", help="network.json of the sidewalk simulation")
    parser.add_argument("--walkway", type=float, default=WALKWAY, metavar="FEET", help=f"width of a walkway (default: {WALKWAY})")
    parser.add_argument("--crs", default="ESRI:102629", help="projection in feet for the drawing (default: Alabama East)")
    parser.add_argument("--output", required=True, type=Path, metavar="DIR", help="directory for the results")
    options = parser.parse_args()

    blocks, credit = read_blocks(options.streets, options.crs)
    centerlines, walkways, roads = plan(blocks, read_widths(options.widths, options.crs), options.walkway)
    walkways, kept = keep_choices(walkways, options.output / "walking-paths.gpkg")
    write(options.output, {
        **{name: roads[roads["class"] == name] for name in CLASSES},
        "road_edges": near_streets(options.pavement, blocks),
        "sidewalks_today": near_streets(options.sidewalks, blocks),
        "centerlines": centerlines,
        "walkways": walkways,
    })  # fmt: skip

    on = walkways[walkways.show]
    print(f"{len(centerlines)} blocks. {len(walkways)} walkways, two for each measured block. {len(on)} are on.")
    for name in CLASSES:
        found = roads[roads["class"] == name]
        print(f"  {name:20} {len(found):4} blocks {found.length_ft.sum() / 5280:5.1f} miles {found.homes.sum():5} homes")
    print(f"Kept {kept} choices of the earlier map." if kept else "This is a new map: a side was chosen where there is no sidewalk.")
    print(credit)


if __name__ == "__main__":
    main()
