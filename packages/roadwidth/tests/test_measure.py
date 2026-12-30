"""Known widths. A place without evidence must be flagged, never measured wrong."""

import numpy as np
import pytest
import scene
from shapely.geometry import LineString, Polygon

from roadwidth import FOOT_M, YARD_M, imagery, measure, plan, roads


def measure_scene(tmp_path, width=8.0, angle=0.0, gsd=0.6, shift=0.0, extra=(), area=None, **image):
    """A straight road through the middle of a 200 m scene. Returns (distance along the road, result)."""
    forward = np.array([np.cos(np.radians(angle)), np.sin(np.radians(angle))])
    middle = np.array([100, 100])
    start, end = middle - 70 * forward, middle + 70 * forward
    road_file = scene.write_roads(tmp_path / "roads.gpkg", [[tuple(start), tuple(end)]])
    pavement = scene.strip(start - 70 * forward, end + 70 * forward, width, shift)
    image_file = scene.write_image(tmp_path / "image.tif", [(pavement, scene.ASPHALT), *extra], gsd=gsd, **image)
    bounds = scene.bbox(0, 0, 200, 200)
    planned = plan.make_plan(roads.load_local(road_file, bounds, False)[0], bounds, 50 * YARD_M, 10 * FOOT_M)
    (asset,) = imagery.local_assets([image_file], "test", None)
    reader = imagery.ImageReader([asset], planned.crs)
    chips = [reader.read(segment.line.buffer(28).bounds) for segment in planned.segments]
    cores = [measure.core_samples(chip, reader.to_raster[0], s.transects, asset.gsd_m) for chip, s in zip(chips, planned.segments)]
    area = area or measure.describe_open_pavement(np.concatenate(cores))
    found = []
    for chip, segment in zip(chips, planned.segments):
        results = measure.measure_image(chip, reader.to_raster[0], segment.transects, asset.gsd_m, area)
        found += [(t.chainage_m + 30, r) for t, r in zip(segment.transects, results)]
    return found


@pytest.mark.parametrize("angle", [0, 17, 45, 90, 133])
@pytest.mark.parametrize(("gsd", "tolerance"), [(0.15, 0.05), (0.6, 0.15)])
def test_known_width_at_any_angle(tmp_path, angle, gsd, tolerance):
    results = [r for _, r in measure_scene(tmp_path, 7.9, angle, gsd)]
    assert {r.status for r in results} == {"VALID"}
    assert max(abs(r.width_m - 7.9) for r in results) < tolerance


@pytest.mark.parametrize("scene_options", [{"width": 4.3}, {"width": 14}, {"bands": 3}, {"shift": 2.0}, {"noise": 8.0}])
def test_other_roads_and_images(tmp_path, scene_options):
    width = scene_options.setdefault("width", 7.0)
    widths = [r.width_m for _, r in measure_scene(tmp_path, angle=10, **scene_options) if r.status == "VALID"]
    assert len(widths) > 40
    assert np.median(widths) == pytest.approx(width, abs=0.1)


@pytest.mark.parametrize(
    ("polygon", "color", "reason", "width"),
    [
        ([(80, 101), (110, 101), (110, 112), (80, 112)], scene.CANOPY, "CANOPY", 8),  # hides one edge
        ([(80, 106), (110, 106), (110, 116), (80, 116)], scene.CANOPY, "CANOPY", 8),  # 2 m beside the edge
        ([(80, 85), (110, 85), (110, 112), (80, 112)], scene.CANOPY, "CANOPY", 8),  # hides the road
        ([(80, 103), (110, 103), (110, 130), (80, 130)], scene.ASPHALT, "NO_EDGE", 8),  # a parking lot, past the transect's end
        ([(80, 102), (110, 102), (110, 104), (80, 104)], scene.CAR, "PAVEMENT_CONTINUES", 12),  # parked cars
    ],
)
def test_missing_evidence_is_flagged(tmp_path, polygon, color, reason, width):
    results = measure_scene(tmp_path, width, extra=[(polygon, color)])
    inside = [r for position, r in results if 83 < position < 107]
    assert inside and all(r.status != "VALID" for r in inside)
    assert any(reason in r.reasons for r in inside)
    outside = [r for position, r in results if not 76 < position < 114]
    assert all(r.status == "VALID" and abs(r.width_m - width) < 0.2 for r in outside)


def test_a_street_full_of_trees_is_not_pavement(tmp_path):
    """The trees look the same everywhere, and end at sharp edges. Without the look of the area they pass as a road."""
    trees = [(0, 82), (200, 82), (200, 118), (0, 118)]
    brightness = float(np.mean(scene.ASPHALT[:3]))
    area = measure.OpenPavement(vegetation=-5.0, brightness=brightness)
    results = measure_scene(tmp_path, extra=[(trees, scene.CANOPY)], area=area)
    assert {(r.status, *r.reasons) for _, r in results} == {("NOT_MEASURED", "CANOPY")}


def test_a_driveway_does_not_widen_the_road(tmp_path):
    results = measure_scene(tmp_path, extra=[([(80, 100), (84, 100), (84, 120), (80, 120)], scene.ASPHALT)])
    assert max(r.width_m for _, r in results if r.status == "VALID") < 8.5


def test_the_median_separates_two_carriageways(tmp_path):
    other = scene.strip((0, 112), (200, 112), 8)
    results = [r for _, r in measure_scene(tmp_path, extra=[(other, scene.ASPHALT)])]
    assert np.median([r.width_m for r in results if r.width_m]) == pytest.approx(8, abs=0.1)


def test_two_mapped_roads_side_by_side_are_doubtful(tmp_path):
    """One real road, mapped as two lines beside it: neither line tells which pavement it means."""
    lines = [[(30, 96), (170, 96)], [(30, 104), (170, 104)]]
    bounds = scene.bbox(0, 0, 200, 200)
    found, _ = roads.load_local(scene.write_roads(tmp_path / "roads.gpkg", lines), bounds, False)
    planned = plan.make_plan(found, bounds, 50 * YARD_M, 10 * FOOT_M)
    image_file = scene.write_image(tmp_path / "image.tif", [(scene.strip((0, 100), (200, 100), 12), scene.ASPHALT)])
    (asset,) = imagery.local_assets([image_file], "test", None)
    reader = imagery.ImageReader([asset], planned.crs)
    for segment in planned.segments:
        chip = reader.read(segment.line.buffer(28).bounds)
        area = measure.describe_open_pavement(measure.core_samples(chip, reader.to_raster[0], segment.transects, 0.6))
        results = measure.measure_image(chip, reader.to_raster[0], segment.transects, 0.6, area)
        assert all(r.status == "LOW_CONFIDENCE" and "PARALLEL_ROAD" in r.reasons for r in results)


def test_sharp_images_show_shadows_paint_and_sidewalks(tmp_path):
    """The border of a shadow and a yellow line are straight too, and so is a lane line. A sidewalk or a parking strip is not the road."""
    shadow, yellow, concrete = (62, 66, 74, 60), (200, 170, 70, 120), (165, 166, 160, 150)
    shade = ([(0, 100.5), (200, 100.5), (200, 102.5), (0, 102.5)], shadow)
    paint = ([(0, 98.6), (200, 98.6), (200, 99.0), (0, 99.0)], yellow)
    lane = ([(0, 102.8), (200, 102.8), (200, 103.0), (0, 103.0)], (215, 215, 212, 200))
    results = [r for _, r in measure_scene(tmp_path, extra=[shade, paint, lane], gsd=0.1)]
    assert results and all(abs(r.width_m - 8) < 0.1 for r in results if r.status == "VALID")
    assert {r.status for r in results} == {"VALID"}

    strip = ([(0, 104), (200, 104), (200, 106.5), (0, 106.5)], concrete)
    results = [r for _, r in measure_scene(tmp_path, extra=[strip], gsd=0.1)]
    assert all(abs(r.width_m - 8) < 0.1 for r in results if r.status == "VALID")


def test_white_paint_is_not_a_gap_in_the_image(tmp_path):
    """City photos often use white for "no data"."""
    white = (255, 255, 255, 255)
    paint = ([(0, 99.9), (200, 99.9), (200, 100.1), (0, 100.1)], white)
    gap = ([(80, 80), (110, 80), (110, 120), (80, 120)], white)
    results = measure_scene(tmp_path, extra=[paint, gap], gsd=0.1, noise=0, nodata=255)
    assert {(r.status, *r.reasons) for position, r in results if 83 < position < 107} == {("NOT_MEASURED", "NO_IMAGERY")}
    outside = [r for position, r in results if not 76 < position < 114]
    assert all(r.status == "VALID" and abs(r.width_m - 8) < 0.1 for r in outside)


def test_no_image(tmp_path):
    transects = [plan.Transect("t", 0, scene.at(100, 100), (0, 1), None, [])]
    (result,) = measure.measure_image(None, None, transects, 1, None)
    assert (result.status, result.reasons, result.width_m) == ("NOT_MEASURED", ["NO_IMAGERY"], None)


def test_pavement_geometry():
    transect = plan.Transect("t", 0, scene.at(100, 100), (0, 1), None, [])
    shape = lambda *args: Polygon([scene.at(*point) for point in scene.strip(*args)])
    road, other = shape((0, 100), (200, 100), 7.5, 1.0), shape((0, 112), (200, 112), 7)
    result = measure.Pavement([road, other]).measure(transect)
    assert result.status == "VALID"
    assert result.width_m == pytest.approx(7.5) and result.shift_m == pytest.approx(1.0)
    assert measure.Pavement([LineString(road.exterior.coords)]).measure(transect).width_m == pytest.approx(7.5)
    assert measure.Pavement([other]).measure(transect).status == "NOT_MEASURED"
