"""Whole runs of the command line on the offline grid."""

import json

import geopandas
import pandas
import pytest
import scene

from roadwidth import RoadwidthError, cli, store
from roadwidth import collect as collect_module


def test_output(collect, tmp_path):
    assert collect(tmp_path / "run", "--seed", "5") == 0
    run = store.Run.open(tmp_path / "run")
    segments, transects = run.read("segments"), run.read("transects")
    assert run.manifest["status"] == "COMPLETE" and run.manifest["options"]["seed"] == 5
    assert transects["transect_id"].is_unique and set(transects["segment_id"]) == set(segments["segment_id"])
    assert (segments["planned_count"] == transects.groupby("segment_id").size()[segments["segment_id"]].values).all()
    counts = segments[[f"{status.lower()}_count" for status in store.STATUSES]].sum(axis=1)
    assert (counts == segments["planned_count"]).all()
    assert transects["width_m"].isna().equals(~transects["status"].isin(["VALID", "LOW_CONFIDENCE"]))
    for kind, width in (("Street", 8), ("Avenue", 6)):
        medians = segments[segments["street"].str.endswith(kind)]["median_width_m"].dropna()
        assert len(medians) and (medians - width).abs().max() < 0.15

    table = pandas.read_csv(tmp_path / "run/segments.csv")
    assert (table["median_width_ft"] - table["median_width_m"] / 0.3048).abs().max() < 0.01
    exported = geopandas.read_file(tmp_path / "run/segments.geojson")
    assert len(exported) == len(segments) and exported.crs.to_epsg() == 4326


def test_an_interrupted_run_continues_to_the_same_result(collect, tmp_path, monkeypatch):
    assert collect(tmp_path / "whole") == 0

    measure_segment, calls = collect_module._measure_segment, []

    def stop_after_ten(task):
        calls.append(task[0])
        if len(calls) > 10:
            raise KeyboardInterrupt
        return measure_segment(task)

    monkeypatch.setattr(collect_module, "_measure_segment", stop_after_ten)
    with pytest.raises(KeyboardInterrupt):
        collect(tmp_path / "parts")
    with (tmp_path / "parts/checkpoint.jsonl").open("a") as file:
        file.write('{"segment_id": "half a li')  # as after a power failure

    calls.clear()
    monkeypatch.setattr(collect_module, "_measure_segment", lambda task: calls.append(task[0]) or measure_segment(task))
    with pytest.raises(RoadwidthError, match="sample_feet"):
        collect(tmp_path / "parts", "--resume", "--sample-feet", "20")
    assert collect(tmp_path / "parts", "--resume") == 0
    tables = [pandas.read_csv(tmp_path / name / "transects.csv") for name in ("whole", "parts")]
    assert len(calls) == len(pandas.read_csv(tmp_path / "whole/segments.csv")) - 10
    pandas.testing.assert_frame_equal(*tables)


def test_workers_do_not_change_the_result(collect, tmp_path):
    collect(tmp_path / "one")
    collect(tmp_path / "two", "--workers", "2")
    one, two = ((tmp_path / name / "transects.csv").read_text() for name in ("one", "two"))
    assert one == two


def test_a_failed_segment_is_reported_and_tried_again(collect, tmp_path, monkeypatch):
    measure_image = collect_module.measure.measure_image
    monkeypatch.setattr(collect_module.measure, "measure_image", lambda *_: 1 / 0)
    assert collect(tmp_path / "run") == 1
    counts = json.loads((tmp_path / "run/summary.json").read_text())["transects_by_status"]
    assert counts["FAILED"] > 0 and counts["VALID"] == 0
    monkeypatch.setattr(collect_module.measure, "measure_image", measure_image)
    assert collect(tmp_path / "run", "--resume") == 0


def test_dry_run_then_real_run(collect, tmp_path):
    assert collect(tmp_path / "run", "--dry-run") == 0
    summary = json.loads((tmp_path / "run/summary.json").read_text())
    assert summary["status"] == "PLANNED" and summary["transects_by_status"]["VALID"] == 0
    with pytest.raises(RoadwidthError, match="not empty"):
        collect(tmp_path / "run")
    assert collect(tmp_path / "run", "--resume") == 0


def test_config_file(collect, tmp_path):
    (tmp_path / "options.yaml").write_text("segment-yards: 25\nsample_feet: 20\nreview-images: false\n")
    collect(tmp_path / "run", "--config", str(tmp_path / "options.yaml"), "--sample-feet", "5", "--dry-run")
    options = json.loads((tmp_path / "run/manifest.json").read_text())["options"]
    assert (options["segment_yards"], options["sample_feet"]) == (25, 5)


def test_saved_openstreetmap_answer_is_used_without_a_download(grid, tmp_path, monkeypatch):
    west, south, east, north = scene.bbox(5, 5, 395, 395)
    middle = (south + north) / 2
    way = {"type": "way", "id": 1, "nodes": [1, 2], "tags": {"highway": "residential", "name": "Saved Street"},
           "geometry": [{"lat": middle, "lon": west}, {"lat": middle, "lon": east}]}  # fmt: skip
    (tmp_path / "roads-osm.json").write_text(json.dumps({"elements": [way]}))
    monkeypatch.setattr("roadwidth.web.request", lambda *_, **__: pytest.fail("a download"))
    code = cli._run(["collect", "--bbox", *map(str, (west, south, east, north)), "--output", str(tmp_path / "run"), "--dry-run",
                     "--roads-file", str(tmp_path / "roads-osm.json"), "--imagery-file", str(grid / "image.tif"), "--no-progress"])  # fmt: skip
    assert code == 0
    assert json.loads((tmp_path / "run/manifest.json").read_text())["plan"]["links"] == 1
