"""A made-up street that runs east, in feet."""

import geopandas
import pandas
import pytest
from shapely.geometry import LineString, Point, box

import walking_paths as wp

CRS = "ESRI:102629"


def street(width=20, count=20, **block):
    row = {"street": "Main", "length_ft": 200, "left": 0.0, "right": 0.0, "homes_left": 1, "homes_right": 4} | block
    blocks = geopandas.GeoDataFrame([row], geometry=[LineString([(0, 0), (200, 0)])], crs=CRS)
    along = range(5, 5 + 10 * count, 10)
    widths = pandas.DataFrame({"street": "Main", "width_ft": float(width)}, index=range(count))
    for name, y in (("center", 0), ("left", width / 2), ("right", -width / 2)):
        widths[name] = geopandas.GeoSeries([Point(x, y) for x in along], crs=CRS)
    return blocks, geopandas.GeoDataFrame(widths, geometry="center", crs=CRS)


def shown(walkways):
    return set(walkways[walkways.show].side)


def test_a_walkway_inside_the_pavement_on_each_side():
    _, walkways, _ = wp.plan(*street())
    shapes = walkways.set_index("side").geometry
    assert shapes["south"].bounds == pytest.approx((5, -10, 195, -4))
    assert shapes["north"].bounds == pytest.approx((5, 4, 195, 10))
    assert set(walkways.left_for_cars_ft) == {14}


def test_the_first_map_shows_one_side_where_there_is_no_sidewalk():
    assert shown(wp.plan(*street())[1]) == {"south"}  # more homes
    assert shown(wp.plan(*street(left=0.5))[1]) == {"north"}  # a part of a sidewalk
    assert shown(wp.plan(*street(left=1.0))[1]) == set()


def test_sidewalks_of_today_are_on_the_correct_side():
    blocks, widths = street(left=0.5, right=0.2)
    backwards = blocks.assign(left=0.2, right=0.5, geometry=blocks.reverse())
    for table in (blocks, backwards):
        middles, walkways, _ = wp.plan(table, widths)
        assert (middles.sidewalk_north[0], middles.sidewalk_south[0]) == (0.5, 0.2)
        assert dict(zip(walkways.side, walkways.sidewalk_today)) == {"north": 0.5, "south": 0.2}


def test_a_block_without_widths_is_a_line_only():
    middles, _, _ = wp.plan(*street())
    assert middles.street_width_ft[0] == 20
    blocks, widths = street()
    both = pandas.concat([blocks, blocks.assign(street="Other")], ignore_index=True)
    middles, walkways, _ = wp.plan(both, widths)
    assert len(middles) == 2 and set(walkways.street) == {"Main"}


def test_choices_stay_when_the_map_is_made_again(tmp_path):
    middles, walkways, _ = wp.plan(*street())
    wp.write(tmp_path, {"centerlines": middles, "walkways": walkways.assign(show=walkways.side == "north")})
    again, kept = wp.keep_choices(walkways, tmp_path / "walking-paths.gpkg")
    assert shown(again) == {"north"} and kept == 2
    page = geopandas.read_file(tmp_path / "walkways.geojson")
    assert page.crs == 4326 and shown(page) == {"north"}


def test_only_lines_near_a_street_are_copied(tmp_path):
    lines = [LineString([(0, 10), (200, 10)]), LineString([(0, 90), (200, 90)])]
    geopandas.GeoDataFrame(geometry=lines, crs=CRS).to_file(tmp_path / "x.gpkg")
    (found,) = wp.near_streets(tmp_path / "x.gpkg", street()[0]).geometry
    assert found.within(box(-1, 9, 201, 11))


@pytest.mark.parametrize(
    "width, result",
    [(26, "wide_enough"), (25.9, "could_go_either_way"), (22, "could_go_either_way"), (21.9, "needs_one_way")],
)
def test_each_road_without_a_sidewalk_has_a_class(width, result):
    _, _, roads = wp.plan(*street(width))
    assert roads["class"].tolist() == [result]
    assert roads.geometry[0].bounds == pytest.approx((5, -width / 2, 195, width / 2))


def test_a_road_with_a_sidewalk_has_no_class(tmp_path):
    _, _, roads = wp.plan(*street(left=1.0))
    assert roads.empty
    wp.write(tmp_path, {"wide_enough": roads})  # an empty layer is a file too
