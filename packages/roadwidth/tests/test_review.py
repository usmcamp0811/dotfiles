"""The sample, its files, and the statistics."""

import csv
import json

import cv2
import pytest

from roadwidth import RoadwidthError, cli, store
from roadwidth.review import choose
from roadwidth.validate import allowed_failures, lower_limit, minimum_sample, p_value, validate


def test_known_answers():
    assert p_value(29, 29) == pytest.approx(0.0471, abs=1e-4)
    assert lower_limit(29, 29) == pytest.approx(0.9019, abs=1e-4)
    assert p_value(28, 29) > 0.05
    assert [minimum_sample(0.8), minimum_sample(0.95)] == [14, 59]
    assert [minimum_sample(0.9, failures=k) for k in range(3)] == [29, 46, 61]
    assert [allowed_failures(n) for n in (28, 29, 45, 46, 61)] == [None, 0, 0, 1, 2]


def test_the_choice_depends_only_on_the_frame_and_the_seed():
    frame = {f"b{i}": [f"b{i}-t{k}" for k in range(5)] for i in range(100)}
    chosen = choose(frame, 29, 7)
    assert chosen == choose(frame, 29, 7) != choose(frame, 29, 8)
    assert len({block for block, _ in chosen}) == 29


@pytest.fixture
def reviewed(collect, tmp_path):
    assert collect(tmp_path / "run", "--review-sample", "5", "--review-images", "--seed", "3") == 0
    return store.Run.open(tmp_path / "run")


def fill(run, **columns):
    """Complete the observations. A value can be a function of the site."""
    folder = run.folder / "review"
    sites = {site["site_id"]: site for site in json.loads((folder / "sample-manifest.json").read_text())["sites"]}
    with (folder / "observations.csv").open(newline="") as file:
        rows = list(csv.DictReader(file))
    for row in rows:
        row |= {name: value(sites[row["site_id"]]) if callable(value) else value for name, value in columns.items()}
    path = run.folder / "filled.csv"
    with path.open("w", newline="") as file:
        writer = csv.DictWriter(file, rows[0])
        writer.writeheader()
        writer.writerows(rows)
    return path


def true_width_ft(site):
    return (8 if site["street"].endswith("Street") else 6) / 0.3048


def test_review_package(reviewed):
    folder = reviewed.folder / "review"
    manifest = json.loads((folder / "sample-manifest.json").read_text())
    assert len(manifest["sites"]) == 5 and "needs 29" in manifest["notes"][0]
    for site in manifest["sites"]:
        blind, overlay = (cv2.imread(str(folder / "images" / site["images"][kind])) for kind in ("blind", "overlay"))
        assert blind is not None and overlay is not None
        assert not ((blind[..., 2] > 240) & (blind[..., 1] < 15) & (blind[..., 0] < 15)).any()  # no red prediction
    assert "width" not in (folder / "sites.geojson").read_text()
    with pytest.raises(RoadwidthError, match="only once"):
        cli._run(["sample", "--run", str(reviewed.folder), "--count", "5", "--seed", "4"])


def test_another_sample_has_other_blocks(reviewed):
    cli._run(["sample", "--run", str(reviewed.folder), "--count", "5", "--seed", "3", "--name", "holdout"])
    blocks = [{site["block_id"] for site in json.loads((folder / "sample-manifest.json").read_text())["sites"]} for folder in reviewed.sample_folders()]
    assert len(blocks) == 2 and not blocks[0] & blocks[1]


def test_validation(reviewed):
    empty = validate(reviewed, reviewed.folder / "review/observations.csv")
    assert empty["outcome"] == "INSUFFICIENT_EVIDENCE" and empty["pending"] == 5 and empty["p_value"] is None

    good = validate(reviewed, fill(reviewed, reference_type="field", reference_width_ft=true_width_ft))
    assert good["passed"] == 5 and good["outcome"] == "INSUFFICIENT_EVIDENCE"  # five sites prove nothing
    assert (reviewed.read("transects")["review_state"] == "REVIEWED").sum() == 5

    unreadable = validate(reviewed, fill(reviewed, readable="no", reason="trees"))
    assert unreadable["failed"] == 5


def test_edges_marked_in_the_blind_image(reviewed):
    """Mark the predicted edges as pixels: the width must come back."""
    from pyproj import Transformer
    from rasterio import Affine

    def pixel(side, axis):
        def value(site):
            sidecar = json.loads((reviewed.folder / "review/images" / f"{site['site_id']}.json").read_text())
            point = Transformer.from_crs(4326, sidecar["map_crs"], always_xy=True).transform(*site["prediction"][side])
            return (~Affine(*sidecar["pixel_to_map"]) * point)[axis]

        return value

    marks = {f"edge{i}_{name}": pixel(side, axis) for i, side in ((1, "left"), (2, "right")) for axis, name in enumerate("xy")}
    report = validate(reviewed, fill(reviewed, reference_type="blind_image", coordinate_type="pixel", **marks))
    assert report["passed"] == 5
    assert report["errors_of_valid_predictions"]["max_absolute_error_ft"] < 0.01
