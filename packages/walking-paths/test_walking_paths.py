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
    results, paths = wp.plan(blocks, geopandas.GeoDataFrame(widths, geometry="center", crs=CRS))
    return results.iloc[0], paths


@pytest.mark.parametrize(
    "width, result, path",
    [(16.9, wp.NARROW, 0), (17, wp.YIELD, 5), (22.9, wp.YIELD, 5), (23, wp.TWO_WAY, 5), (25, wp.TWO_WAY, 7), (40, wp.TWO_WAY, 8)],
)
def test_width_decides(width, result, path):
    assert wp.decide(width) == (result, path)


def test_path_is_inside_the_pavement_on_the_side_with_more_homes():
    row, paths = street(30)
    assert row.side == "south" and not row.measure_first
    assert paths.geometry[0].bounds == pytest.approx((5, -15, 195, -7))


def test_sidewalk_of_today_decides_the_side_before_homes():
    assert street(30, left=0.5)[0].side == "north"


def test_no_path_where_it_is_not_needed_or_not_known():
    for row, paths in (street(30, left=1.0), street(30, count=2), street(14)):
        assert paths.empty and row.path_width_ft == 0
    assert street(30, count=2)[0].result == wp.UNKNOWN


def test_close_to_a_limit_must_be_measured():
    assert street(22)[0].measure_first


def test_file_has_both_layers_with_colors(tmp_path):
    blocks, paths = street(30)
    table = geopandas.GeoDataFrame([blocks], geometry="geometry", crs=CRS)
    wp.write(tmp_path / "x.gpkg", table, paths)
    assert {"blocks", "walking_paths", "layer_styles"} <= set(geopandas.list_layers(tmp_path / "x.gpkg").name)
