"""The rectangle, distances, junctions, segments and the sweep."""

import math
from collections import Counter

import pytest
import scene
from pyproj import Geod

from roadwidth import FOOT_M, YARD_M, RoadwidthError, plan, roads

SEGMENT_M, SPACING_M = 50 * YARD_M, 10 * FOOT_M


def make_plan(tmp_path, lines, box=(0, 0, 1000, 1000), sweep="auto", **fields):
    path = scene.write_roads(tmp_path / "roads.gpkg", lines, **fields)
    bounds = scene.bbox(*box)
    found, _ = roads.load_local(path, plan.buffered(bounds, 100), False)
    return plan.make_plan(found, bounds, SEGMENT_M, SPACING_M, sweep)


@pytest.mark.parametrize(
    "box",
    [(-86.56, 34.7, -86.59, 34.8), (-86.59, 34.8, -86.56, 34.7), (34.7, -86.59, 34.8, -86.56), (170, 0, -170, 1), (-90, 30, -80, 40),
     (math.nan, 0, 1, 1)],
)  # fmt: skip
def test_bad_rectangles_are_rejected(box):
    with pytest.raises(RoadwidthError):
        plan.check_bbox(box)


def test_a_full_segment_has_15_transects_and_the_rest_is_kept(tmp_path):
    result = make_plan(tmp_path, [[(100, 100), (200, 100)]])  # 100 m = 45.72 + 45.72 + 8.56
    assert [round(s.end_m - s.start_m, 2) for s in sorted(result.segments, key=lambda s: s.start_m)] == [45.72, 45.72, 8.56]
    first = min(result.segments, key=lambda s: s.start_m)
    assert [round(t.chainage_m / FOOT_M) for t in first.transects] == list(range(5, 150, 10))
    assert plan.stations(1.0, SPACING_M) == [0.5]


def test_distances_are_ground_meters(tmp_path):
    (link,) = make_plan(tmp_path, [[(100, 100), (400, 500)]]).links
    (x0, y0), (x1, y1) = scene.degrees([scene.at(100, 100), scene.at(400, 500)])
    assert link.line.length == pytest.approx(Geod(ellps="WGS84").inv(x0, y0, x1, y1)[2], rel=0.001)


def test_junctions_split_and_bridges_do_not(tmp_path):
    crossing = [[(100, 200), (200, 200), (300, 200)], [(200, 100), (200, 200), (200, 300)]]
    assert len(make_plan(tmp_path, crossing).links) == 4
    bridge = [[(100, 200), (300, 200)], [(200, 100), (200, 300)]]
    result = make_plan(tmp_path, bridge)
    assert len(result.links) == 2 and "bridges" in result.warnings[0]
    reasons = Counter(t.exclusion for s in result.segments for t in s.transects)
    assert reasons["CROSSING_ROAD"] > 0 and reasons["JUNCTION"] == 0


def test_a_line_that_ends_on_another_makes_a_junction(tmp_path):
    assert len(make_plan(tmp_path, [[(100, 200), (300, 200)], [(200, 200), (200, 300)]]).links) == 3


def test_a_way_that_ends_mid_block_does_not_end_the_block(tmp_path):
    result = make_plan(tmp_path, [[(100, 200), (200, 200)], [(200, 200), (300, 200)]])
    assert len(result.links) == 2 and len({link.block_id for link in result.links}) == 1
    assert not [t for s in result.segments for t in s.transects if t.exclusion]


def test_a_road_that_leaves_the_rectangle_and_returns_keeps_its_direction():
    parts = plan.clip_line([(1, 1), (5, 1), (5, 3), (1, 3)], (0, 0, 4, 4))
    assert parts == [([(1, 1), (4, 1)], True, False), ([(4, 3), (1, 3)], False, True)]


def test_closed_and_private_roads_have_a_reason():
    assert roads.exclusion_reason("residential", {}, False) is None
    assert roads.exclusion_reason("residential", {"access": "private"}, False) == "PRIVATE_OR_CLOSED"
    assert roads.exclusion_reason("service", {}, False) == "SERVICE_ROAD"
    assert roads.exclusion_reason("service", {}, True) is None
    assert roads.exclusion_reason("footway", {}, True) == "NOT_A_MOTOR_ROAD"


ODD_PLACE = [
    [(0, y) if x == 0 else (x, y) for x in (0, 200, 400, 600)] for y in (100, 300, 500)
] + [
    [(200, 100), (200, 300), (200, 500)],
    [(400, 100), (400, 300), (400, 500), (400, 700)],  # with a dead end
    [(600, 500), (700, 600), (800, 650)],  # diagonal
    [(800, 100), (900, 100), (900, 200), (800, 200), (800, 100)],  # a loop that touches nothing
    [(0, 520), (200, 520), (600, 520)],  # the other carriageway of a street
]  # fmt: skip


@pytest.mark.parametrize("sweep", ["auto", "ns", "ew"])
def test_the_sweep_visits_each_segment_once(tmp_path, sweep):
    result = make_plan(tmp_path, ODD_PLACE, sweep=sweep)
    assert [s.sweep_rank for s in result.segments] == list(range(len(result.segments)))
    assert len({s.segment_id for s in result.segments}) == len(result.segments)
    assert {s.link.link_id for s in result.segments} == {link.link_id for link in result.links}
    assert sum(s.end_m - s.start_m for s in result.segments) == pytest.approx(sum(link.line.length for link in result.links))
    assert result.digest() == make_plan(tmp_path, ODD_PLACE, sweep=sweep).digest()


def test_neighboring_bands_go_in_opposite_directions(tmp_path):
    streets = [[(0, y), (300, y)] for y in (100, 300, 500)]
    result = make_plan(tmp_path, streets, sweep="ew")
    order = [(s.link.line.coords[0][1], s.sweep_direction) for s in result.segments if s.start_m == 0]
    assert [direction for _, direction in sorted(order)] == [1, -1, 1]
