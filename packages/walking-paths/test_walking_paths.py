"""A made-up street that runs east, in feet."""

import geopandas
import pandas
import pytest
from shapely.geometry import LineString, Point

import walking_paths as wp

CRS = "ESRI:102629"


def street(width, count=20, **block):
    row = {"street": "Main", "length_ft": 200, "left": 0.0, "right": 0.0, "homes_left": 1, "homes_right": 4} | block
    blocks = geopandas.GeoDataFrame([row], geometry=[LineString([(0, 0), (200, 0)])], crs=CRS)
    along = range(5, 5 + 10 * count, 10)
    widths = pandas.DataFrame({"street": "Main", "width_ft": float(width)}, index=range(count))
    for name, y in (("center", 0), ("left", width / 2), ("right", -width / 2)):
        widths[name] = geopandas.GeoSeries([Point(x, y) for x in along], crs=CRS)
    return wp.plan(blocks, geopandas.GeoDataFrame(widths, geometry="center", crs=CRS))


@pytest.mark.parametrize(
    "option, width, result",
    [
        ("keep_two_way", 30, (wp.SOLID, 10, 0)),
        ("keep_two_way", 29.9, (wp.TWO_WAY, 6, 0)),
        ("keep_two_way", 23.9, (wp.TURNS, 6, 0)),
        ("keep_two_way", 17.9, (wp.SHARED, 0, 0)),
        ("one_way", 28, (wp.ONE_WAY_PARKING, 6, 7)),
        ("one_way", 27.9, (wp.ONE_WAY, 6, 0)),
        ("one_way", 15.9, (wp.SHARED, 0, 0)),
    ],
)
def test_width_decides(option, width, result):
    assert wp.decide(option, width) == result


def test_walkway_and_parking_are_side_by_side_where_more_homes_are():
    walkway, parking = street(28)["one_way"].itertuples()
    assert walkway.side == "south" and walkway.left_for_cars_ft == 15 and not walkway.fire_truck_width
    assert walkway.geometry.bounds == pytest.approx((5, -14, 195, -8))
    assert parking.geometry.bounds == pytest.approx((5, -8, 195, -1))


def test_a_narrow_street_is_shared_from_edge_to_edge():
    for option in wp.OPTIONS:
        (shape,) = street(14)[option].itertuples()
        assert shape.layout == wp.SHARED and shape.geometry.bounds == pytest.approx((5, -7, 195, 7))


def test_sidewalk_of_today_decides_the_side_before_homes():
    assert street(30, left=0.5)["blocks"].side[0] == "north"


@pytest.mark.parametrize("change, layout", [({"left": 1.0}, wp.HAS_SIDEWALK), ({"count": 2}, wp.UNKNOWN)])
def test_nothing_is_drawn_with_a_sidewalk_or_without_a_width(change, layout):
    layers = street(30, **change)
    assert list(layers) == ["blocks"] and layers["blocks"].layout[0] == layout


def test_close_to_a_limit_must_be_measured():
    assert street(23)["keep_two_way"].measure_first[0] and not street(23)["one_way"].measure_first[0]


def test_file_has_all_layers_and_colors(tmp_path):
    wp.write(tmp_path, street(30))
    assert {"blocks", "layer_styles", *wp.OPTIONS} <= set(geopandas.list_layers(tmp_path / "walking-paths.gpkg").name)
    page = geopandas.read_file(tmp_path / "one_way.geojson")
    assert page.crs == 4326 and set(page.layout) == {wp.ONE_WAY_PARKING, wp.PARKED}
