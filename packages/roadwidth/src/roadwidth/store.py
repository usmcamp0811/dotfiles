"""The files of one run. roadwidth.gpkg is the inventory; the CSV and GeoJSON files are exports of it.

The GeoPackage is written completely each time, to a new file that then replaces the old one. While the measurement
runs, finished segments go to checkpoint.jsonl, one line each.
"""

import json
import os
from collections import Counter
from dataclasses import asdict
from datetime import UTC, datetime
from pathlib import Path

import geopandas
import numpy as np
import pandas
from pyproj import CRS, Geod, Transformer
from shapely.geometry import LineString, Point

from . import FOOT_M, RoadwidthError
from .imagery import Asset
from .measure import Result, excluded

LAYERS = ("links", "segments", "transects", "cross_sections", "excluded_roads")
STATUSES = ("VALID", "LOW_CONFIDENCE", "NOT_MEASURED", "FAILED", "EXCLUDED")
MIN_VALID_FRACTION = 0.7
MIN_SAMPLES = 3
MIN_SAMPLES_P10 = 5


def now() -> str:
    return datetime.now(UTC).isoformat(timespec="seconds")


def write_text(path: Path, text: str) -> None:
    partial = path.with_name(path.name + ".partial")
    partial.write_text(text)
    partial.replace(path)


def write_json(path: Path, value) -> None:
    write_text(path, json.dumps(value, indent=2, ensure_ascii=False) + "\n")


class Run:
    def __init__(self, folder):
        self.folder = Path(folder)
        self.cache = self.folder / "cache"
        self.geopackage = self.folder / "roadwidth.gpkg"
        self.manifest_file = self.folder / "manifest.json"
        self.checkpoint_file = self.folder / "checkpoint.jsonl"
        self.manifest: dict = {}

    @classmethod
    def open(cls, folder) -> "Run":
        run = cls(folder)
        if not run.manifest_file.exists():
            raise RoadwidthError(f"{folder} is not a roadwidth run: it has no manifest.json.")
        run.manifest = json.loads(run.manifest_file.read_text())
        return run

    @classmethod
    def create(cls, folder) -> "Run":
        run = cls(folder)
        if run.folder.exists() and (not run.folder.is_dir() or any(run.folder.iterdir())):
            raise RoadwidthError(f"{folder} is not empty. Choose a new --output, or continue a run with --resume.")
        run.cache.mkdir(parents=True)
        return run

    def save(self, **changes) -> None:
        self.manifest |= changes | {"updated": now()}
        write_json(self.manifest_file, self.manifest)

    @property
    def finished(self) -> bool:
        return self.manifest["status"] in ("COMPLETE", "COMPLETE_WITH_FAILURES")

    @property
    def crs(self) -> CRS:
        return CRS.from_epsg(self.manifest["plan"]["measurement_epsg"])

    def sample_folders(self) -> list[Path]:
        return sorted(path.parent for path in self.folder.glob("*/sample-manifest.json"))

    # The cache moves with the run, so its paths are relative.
    def set_assets(self, assets) -> list[dict]:
        root = self.folder.resolve()
        records = [asset.record() for asset in assets]
        for record in records:
            if Path(record["path"]).is_relative_to(root):
                record["path"] = str(Path(record["path"]).relative_to(root))
        return records

    def assets(self) -> list[Asset]:
        root = self.folder.resolve()
        found = [Asset(**record) for record in self.manifest["imagery"]["assets"]]
        for asset in found:
            asset.path = str(root / asset.path)
        return found

    # --- Checkpoints

    def add_checkpoint(self, file, segment_id: str, results) -> None:
        file.write(json.dumps({"segment_id": segment_id, "results": results}) + "\n")
        file.flush()

    def read_checkpoint(self) -> dict:
        """Finished segments. A crash can leave half a line at the end; it is removed."""
        done: dict = {}
        if not self.checkpoint_file.exists():
            return done
        good = 0
        with self.checkpoint_file.open("rb") as file:
            for line in file:
                try:
                    record = json.loads(line)
                except ValueError:
                    break
                if not line.endswith(b"\n"):
                    break
                done[record["segment_id"]] = record["results"]
                good += len(line)
        os.truncate(self.checkpoint_file, good)
        return done

    # --- Tables

    def read(self, layer: str) -> geopandas.GeoDataFrame:
        if not self.geopackage.exists():
            raise RoadwidthError(f"{self.folder} has no roadwidth.gpkg. Finish the run with --resume.")
        return geopandas.read_file(self.geopackage, layer=layer)

    def write(self, layers: dict) -> None:
        partial = self.folder / "partial.gpkg"
        partial.unlink(missing_ok=True)
        for name in LAYERS:
            layers[name].to_file(partial, layer=name, driver="GPKG", geometry_type=layers[name].attrs["geometry_type"])
        partial.replace(self.geopackage)

    def read_all(self) -> dict:
        layers = {name: self.read(name) for name in LAYERS}
        for name, frame in layers.items():
            frame.attrs["geometry_type"] = "Point" if name == "transects" else "LineString"
        return layers


# --- Records ---------------------------------------------------------------------------------------------------------


def result_records(results) -> list[dict]:
    return [asdict(result) for result in results]


def _frame(rows, columns, geometry, geometry_type) -> geopandas.GeoDataFrame:
    table = pandas.DataFrame(rows, columns=columns)
    # Without this, a column that is empty in all rows becomes a text field.
    numbers = [name for name in table.columns if name.endswith(("_m", "_lon", "_lat", "_contrast", "_fraction"))]
    frame = geopandas.GeoDataFrame(table.astype(dict.fromkeys(numbers, float)), geometry=geometry, crs=4326)
    frame.attrs["geometry_type"] = geometry_type
    return frame


def _round(value, digits=3):
    return None if value is None else round(float(value), digits)


def summarize(widths) -> dict:
    """Statistics of the valid samples of one segment. A value that few samples cannot support stays empty."""
    count = len(widths)
    return {
        "median_width_m": _round(np.median(widths)) if count else None,
        "mean_width_m": _round(np.mean(widths)) if count else None,
        "min_sampled_width_m": _round(np.min(widths)) if count else None,
        "max_sampled_width_m": _round(np.max(widths)) if count else None,
        "p10_width_m": _round(np.percentile(widths, 10)) if count >= MIN_SAMPLES_P10 else None,
        "sd_width_m": _round(np.std(widths, ddof=1)) if count >= MIN_SAMPLES else None,
    }


def quality(valid: int, eligible: int) -> str:
    if eligible == 0:
        return "NO_ELIGIBLE_SAMPLES"
    if eligible < MIN_SAMPLES:
        return "TOO_FEW_SAMPLES"
    return "SUFFICIENT" if valid >= MIN_SAMPLES and valid / eligible >= MIN_VALID_FRACTION else "INSUFFICIENT"


def longest_gap(length: float, positions) -> float:
    """The longest part of the segment without a valid sample, in meters."""
    edges = [0.0, *positions, length]
    return max(b - a for a, b in zip(edges, edges[1:]))


def build_layers(plan, roads, done: dict, assets, run_id: str) -> dict:
    """All tables of the run. `done` has the results by segment ID; other segments count as not started."""
    to_degrees = Transformer.from_crs(plan.crs, 4326, always_xy=True)
    lonlat = lambda points: list(zip(*to_degrees.transform(*zip(*points)))) if points else []
    geod = Geod(ellps="WGS84")

    link_rows, link_shapes = [], []
    for link in sorted(plan.links, key=lambda item: item.link_id):
        road = link.road
        link_rows.append(
            {
                "link_id": link.link_id, "block_id": link.block_id, "source_id": road.source_id, "street": road.name,
                "road_class": road.road_class, "surface": road.tags.get("surface"), "surface_kind": road.surface_kind,
                "access": road.tags.get("access"), "oneway": road.tags.get("oneway"), "bridge": road.tags.get("bridge"),
                "tunnel": road.tags.get("tunnel"), "layer": road.tags.get("layer"), "length_m": _round(link.line.length),
            }
        )  # fmt: skip
        link_shapes.append(LineString(lonlat(link.line.coords)))
    by_link = {row["link_id"]: row for row in link_rows}

    segment_rows, segment_shapes, transect_rows, centers, sections = [], [], [], [], []
    for segment in plan.segments:
        link = segment.link
        record = done.get(segment.segment_id)
        if record is None:
            results = [excluded(t.exclusion) if t.exclusion else Result("NOT_MEASURED", ["NOT_STARTED"]) for t in segment.transects]
            used = []
        else:
            results, used = [Result(**item) for item in record["transects"]], record["assets"]
        source = "; ".join(Path(assets[i].path).name for i in used) or None
        common = {
            "segment_id": segment.segment_id, "link_id": link.link_id, "block_id": link.block_id, "street": link.road.name,
        }  # fmt: skip
        for transect, result in zip(segment.transects, results, strict=True):
            (x, y), (nx, ny) = transect.center, transect.normal
            (lon, lat), (ahead_lon, ahead_lat) = lonlat([(x, y), (x + 10 * nx, y + 10 * ny)])
            left, right = (lonlat([result.left, result.right])) if result.width_m is not None else ((None, None),) * 2
            transect_rows.append(
                {
                    "transect_id": transect.transect_id, **common, "chainage_m": _round(transect.chainage_m),
                    "status": result.status, "reasons": ";".join(result.reasons) or None, "width_m": _round(result.width_m),
                    "azimuth_deg": round(geod.inv(lon, lat, ahead_lon, ahead_lat)[0] % 180, 2),
                    "center_lon": lon, "center_lat": lat, "left_lon": left[0], "left_lat": left[1],
                    "right_lon": right[0], "right_lat": right[1],
                    "centerline_shift_m": _round(result.shift_m), "edge_contrast": _round(result.contrast, 2),
                    "source_asset": source, "native_gsd_m": max((assets[i].gsd_m for i in used), default=None),
                    "capture_dates": "; ".join(sorted({d for i in used for d in assets[i].capture_dates})) or None,
                    "estimator": record["estimator"] if record else None, "review_state": None,
                    "center_x_m": x, "center_y_m": y, "normal_x": nx, "normal_y": ny,
                }
            )  # fmt: skip
            centers.append(Point(lon, lat))
            sections.append(LineString([left, right]) if result.width_m is not None else None)
        counts = Counter(result.status for result in results)
        valid = [(t.chainage_m - segment.start_m, r.width_m) for t, r in zip(segment.transects, results) if r.status == "VALID"]
        eligible = len(results) - counts["EXCLUDED"]
        length = segment.end_m - segment.start_m
        segment_rows.append(
            {
                **common, **{key: by_link[link.link_id][key] for key in ("source_id", "road_class", "surface_kind", "oneway", "bridge", "layer")},
                "start_m": _round(segment.start_m), "end_m": _round(segment.end_m), "length_m": _round(length),
                "sweep_rank": segment.sweep_rank, "sweep_direction": segment.sweep_direction,
                "planned_count": len(results), "eligible_count": eligible,
                **{f"{status.lower()}_count": counts[status] for status in STATUSES},
                "valid_fraction": _round(len(valid) / eligible) if eligible else None,
                "quality": quality(len(valid), eligible) if record else "NOT_STARTED",
                **summarize([width for _, width in valid]),
                "longest_gap_m": _round(longest_gap(length, [position for position, _ in valid])),
                "unmeasured_stations": "; ".join(
                    f"{t.chainage_m - segment.start_m:.1f} m {'+'.join(r.reasons)}"
                    for t, r in zip(segment.transects, results) if r.status != "VALID"
                ) or None,
                "run_id": run_id,
            }
        )  # fmt: skip
        segment_shapes.append(LineString(lonlat(segment.line.coords)))

    measured = [i for i, shape in enumerate(sections) if shape is not None]
    section_columns = ("transect_id", "segment_id", "street", "status", "reasons", "width_m")
    left_out = [road for road in roads if road.exclusion]
    return {
        "links": _frame(link_rows, None, link_shapes, "LineString"),
        "segments": _frame(segment_rows, None, segment_shapes, "LineString"),
        "transects": _frame(transect_rows, None, centers, "Point"),
        "cross_sections": _frame(
            [{key: transect_rows[i][key] for key in section_columns} for i in measured],
            section_columns, [sections[i] for i in measured], "LineString",
        ),
        "excluded_roads": _frame(
            [{"source_id": r.source_id, "street": r.name, "road_class": r.road_class, "reason": r.exclusion} for r in left_out],
            ("source_id", "street", "road_class", "reason"), [LineString(r.coords) for r in left_out], "LineString",
        ),
    }  # fmt: skip


# --- Exports ---------------------------------------------------------------------------------------------------------


def with_feet(frame):
    """Add a column in feet after each width and length in meters."""
    frame = frame.copy()
    for name in [c for c in frame.columns if c.endswith("_m") and ("width" in c or c in ("length_m", "chainage_m"))]:
        feet = (pandas.to_numeric(frame[name]) / FOOT_M).round(2)
        frame.insert(frame.columns.get_loc(name) + 1, name.removesuffix("_m") + "_ft", feet)
    return frame


def export(run: Run, formats=("csv", "geojson")) -> list[Path]:
    segments = with_feet(run.read("segments"))
    written = []
    if "csv" in formats:
        for name, frame in (("segments", segments), ("transects", with_feet(run.read("transects")))):
            written.append(run.folder / f"{name}.csv")
            write_text(written[-1], frame.drop(columns="geometry").to_csv(index=False))
    if "geojson" in formats:
        written.append(run.folder / "segments.geojson")
        write_text(written[-1], segments.to_json(drop_id=True))
    return written


def write_summary(run: Run, layers: dict) -> dict:
    segments, transects = layers["segments"], layers["transects"]
    reasons = Counter(r for text in transects["reasons"].dropna() for r in text.split(";"))
    sufficient = segments[segments["quality"] == "SUFFICIENT"]
    summary = {
        "run_id": run.manifest["run_id"],
        "status": run.manifest["status"],
        "road_length_km": round(segments["length_m"].sum() / 1000, 3),
        "links": len(layers["links"]),
        "blocks": int(layers["links"]["block_id"].nunique()),
        "segments": len(segments),
        "segments_by_quality": dict(sorted(Counter(segments["quality"]).items())),
        "road_length_with_sufficient_samples_km": round(sufficient["length_m"].sum() / 1000, 3),
        "transects": len(transects),
        "transects_by_status": {status: int((transects["status"] == status).sum()) for status in STATUSES},
        "transect_reasons": dict(reasons.most_common()),
        "excluded_roads_by_reason": dict(sorted(Counter(layers["excluded_roads"]["reason"]).items())),
        "warnings": run.manifest["warnings"],
    }
    write_json(run.folder / "summary.json", summary)
    return summary
