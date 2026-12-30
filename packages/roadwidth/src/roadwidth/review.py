"""Draw a probability sample of blocks for human review, and save the pictures of the chosen places.

The frame has every block with at least one eligible transect. Eligible depends only on the plan (not at a junction,
and so on), never on the result: a place that could not be measured can be chosen, and then counts as a failure.
"""

import csv
import hashlib
import json
import math
import random
from pathlib import Path

import cv2
import numpy as np
import rasterio
from pyproj import Geod, Transformer
from shapely.geometry import LineString

from . import FOOT_M, RoadwidthError, store
from .imagery import ImageReader
from .validate import ALPHA, OBSERVATION_COLUMNS, TARGET, allowed_failures, minimum_sample

HALF_CROP_M = 20.0
PICTURE_PIXELS = 900
FOOTER = 70


def frame_of(transects, excluded_blocks=frozenset()) -> dict:
    """Eligible transect IDs by block."""
    frame: dict = {}
    for row in transects[transects["status"] != "EXCLUDED"].itertuples():
        if row.block_id not in excluded_blocks:
            frame.setdefault(row.block_id, []).append(row.transect_id)
    return {block: sorted(frame[block]) for block in sorted(frame)}


def choose(frame: dict, count: int, seed: int) -> list[tuple]:
    """A simple random sample of blocks, and one random transect in each: (block ID, transect ID)."""
    generator = random.Random(seed)
    blocks = generator.sample(list(frame), min(count, len(frame)))
    return [(block, generator.choice(frame[block])) for block in blocks]


def _prediction(row) -> dict:
    measured = not math.isnan(row.width_m)
    return {
        "status": row.status,
        "reasons": row.reasons or None,
        "width_m": row.width_m if measured else None,
        "width_ft": round(row.width_m / FOOT_M, 2) if measured else None,
        "left": [row.left_lon, row.left_lat] if measured else None,
        "right": [row.right_lon, row.right_lat] if measured else None,
    }


def _site(number, prefix, row) -> dict:
    return {
        "site_id": f"{prefix}-{number:03}", "transect_id": row.transect_id, "segment_id": row.segment_id,
        "link_id": row.link_id, "block_id": row.block_id, "street": row.street or "unnamed street",
        "center": [row.center_lon, row.center_lat], "azimuth_deg": row.azimuth_deg,
        "center_m": [row.center_x_m, row.center_y_m], "normal": [row.normal_x, row.normal_y],
        "capture_dates": row.capture_dates or None, "prediction": _prediction(row),
    }  # fmt: skip


def draw(run, count, seed, tolerance_ft, images, diagnostic=0, display=None, name="review", exclude=()) -> dict | None:
    if not run.finished:
        raise RoadwidthError("Finish the collection first: a sample needs a complete run. Use collect --resume.")
    folder = run.folder / name
    if folder.exists():
        raise RoadwidthError(f"{folder} exists. A sample is drawn only once; a new one after a failure is not a valid test.")
    transects = run.read("transects")
    transects["reasons"] = transects["reasons"].fillna("")
    transects["street"] = transects["street"].fillna("")
    transects["capture_dates"] = transects["capture_dates"].fillna("")
    rows = {row.transect_id: row for row in transects.itertuples()}
    earlier = [folder / "sample-manifest.json" for folder in run.sample_folders()] + [Path(path) for path in exclude]
    used_blocks = set()
    for path in earlier:
        if not path.is_file():
            raise RoadwidthError(f"{path} does not exist.")
        used_blocks |= {site["block_id"] for site in json.loads(path.read_text())["sites"]}

    frame = frame_of(transects, used_blocks)
    if not frame:
        raise RoadwidthError("No eligible blocks are left for a sample.")
    chosen = choose(frame, count, seed)
    sites = [_site(number, "site", rows[transect]) for number, (_, transect) in enumerate(chosen, 1)]
    notes = []
    if len(chosen) < count:
        notes.append(f"Only {len(chosen)} distinct eligible blocks exist; {count} were requested.")
    if count and len(chosen) < minimum_sample(TARGET, ALPHA):
        notes.append(f"{len(chosen)} sites cannot show {TARGET:.0%} success at alpha {ALPHA}: that needs {minimum_sample(TARGET, ALPHA)}.")

    extra = []
    if diagnostic:
        taken = {block for block, _ in chosen} | used_blocks
        doubtful = transects[transects["status"].isin(["LOW_CONFIDENCE", "NOT_MEASURED"]) & ~transects["block_id"].isin(taken)]
        extra = [
            _site(number, "diagnostic", rows[transect])
            for number, (_, transect) in enumerate(choose(frame_of(doubtful), diagnostic, seed), 1)
        ]

    (folder / "images").mkdir(parents=True) if images else folder.mkdir()
    if images:
        phase = display.phase("Review images", len(sites) + len(extra), "sites")
        reader = ImageReader(run.assets(), run.crs)
        for site in sites + extra:
            site["images"] = _save_pictures(site, reader, folder / "images")
            phase.advance(1, site["site_id"])
        phase.finish()
    if extra:
        store.write_json(folder / "diagnostic-sites.json", {"note": "Difficult places. Not part of the statistical sample.", "sites": extra})
    _write_sites(folder / "sites.geojson", sites)
    if not sites:
        return None
    _write_observations(folder / "observations.csv", sites)
    manifest = {
        "run_id": run.manifest["run_id"],
        "software": run.manifest["software"],
        "created": store.now(),
        "seed": seed,
        "design": "simple random sample of blocks without replacement, then one eligible transect per block at random",
        "frame_blocks": len(frame),
        "frame_transects": sum(map(len, frame.values())),
        "frame_sha256": hashlib.sha256(json.dumps(frame).encode()).hexdigest(),
        "blocks_excluded_because_of": [str(path) for path in earlier],
        "requested": count,
        "target": {
            "success_rate": TARGET, "alpha": ALPHA, "tolerance_ft": tolerance_ft,
            "allowed_failures": allowed_failures(len(sites), TARGET, ALPHA),
        },
        "notes": notes,
        "sites": sites,
    }  # fmt: skip
    # Last: the presence of this file means that the sample is complete and frozen.
    store.write_json(folder / "sample-manifest.json", manifest)
    if display:
        for note in notes:
            display.log(f"Warning: {note}")
    return manifest


def _write_sites(path, sites) -> None:
    """The places without the predictions, so that a field crew stays blind. Each line is 20 m along the transect."""
    geod = Geod(ellps="WGS84")
    features = []
    for site in sites:
        lon, lat = site["center"]
        ends = [geod.fwd(lon, lat, site["azimuth_deg"] + turn, 10)[:2] for turn in (0, 180)]
        properties = {key: site[key] for key in ("site_id", "street", "transect_id", "azimuth_deg")}
        properties |= {"center_lon": lon, "center_lat": lat}
        features.append({"type": "Feature", "properties": properties, "geometry": LineString(ends).__geo_interface__})
    store.write_json(path, {"type": "FeatureCollection", "features": features})


def _write_observations(path, sites) -> None:
    with path.open("w", newline="") as file:
        writer = csv.DictWriter(file, OBSERVATION_COLUMNS)
        writer.writeheader()
        for site in sites:
            lon, lat = site["center"]
            writer.writerow({"site_id": site["site_id"], "street": site["street"], "center_lat": round(lat, 7),
                             "center_lon": round(lon, 7), "azimuth_deg": site["azimuth_deg"]})  # fmt: skip


# --- Pictures ----------------------------------------------------------------------------------------------------------


def _text(image, text, position, scale=0.5, color=(20, 20, 20)) -> None:
    # OpenCV's font has only ASCII.
    cv2.putText(image, text.encode("ascii", "replace").decode(), position, cv2.FONT_HERSHEY_SIMPLEX, scale, color, 1, cv2.LINE_AA)


def _save_pictures(site, reader, folder) -> dict:
    x, y = site["center_m"]
    chip = reader.read((x - HALF_CROP_M, y - HALF_CROP_M, x + HALF_CROP_M, y + HALF_CROP_M)) if reader.assets else None
    if chip is None or not chip.valid.any():
        return {"note": "No imagery for this place."}
    asset = reader.assets[chip.assets[0]]
    enlarge = max(1, round(PICTURE_PIXELS / chip.bands.shape[2]))
    picture = np.clip(chip.bands[2::-1], 0, 255).astype(np.uint8).transpose(1, 2, 0)
    picture = cv2.resize(picture, None, fx=enlarge, fy=enlarge, interpolation=cv2.INTER_NEAREST)
    height, width = picture.shape[:2]
    pixel_to_map = chip.transform * rasterio.Affine.scale(1 / enlarge)
    to_raster = reader.to_raster[chip.assets[0]]

    def pixel(offset):
        point = to_raster.transform(x + offset * site["normal"][0], y + offset * site["normal"][1])
        return tuple(round(value) for value in ~pixel_to_map * point)

    # The guide does not touch the pavement edges of any normal street, and it says nothing about the prediction.
    for side in (-1, 1):
        cv2.line(picture, pixel(side * 0.75 * HALF_CROP_M), pixel(side * HALF_CROP_M), (0, 255, 255), 2)
    for offset in np.arange(-0.75 * HALF_CROP_M, 0.75 * HALF_CROP_M + 0.1, 1.0):
        cv2.circle(picture, pixel(offset), 1, (0, 255, 255), -1)

    footer = np.full((FOOTER, width, 3), 255, np.uint8)
    pixels_per_meter = enlarge / asset.gsd_m
    bar = round(30 * FOOT_M * pixels_per_meter)
    cv2.rectangle(footer, (10, 12), (10 + bar, 20), (20, 20, 20), -1)
    _text(footer, "30 ft", (18 + bar, 22))
    _text(footer, f"{site['site_id']}   north is up   image {', '.join(asset.capture_dates) or 'date unknown'}, {asset.gsd_m:g} m pixels", (10, 48))
    blind = np.vstack([picture, footer])

    prediction = site["prediction"]
    overlay = blind.copy()
    if prediction["width_m"] is not None:
        to_map = Transformer.from_crs(4326, chip.crs, always_xy=True)
        ends = [tuple(round(v) for v in ~pixel_to_map * to_map.transform(*prediction[side])) for side in ("left", "right")]
        cv2.line(overlay, *ends, (0, 0, 255), 2)
        for end in ends:
            cv2.circle(overlay, end, 6, (0, 0, 255), 2)
    cv2.drawMarker(overlay, pixel(0), (255, 0, 0), cv2.MARKER_CROSS, 14, 2)
    header = np.full((FOOTER, width, 3), 235, np.uint8)
    size = f"{prediction['width_ft']:.1f} ft" if prediction["width_ft"] is not None else "no width"
    _text(header, f"PREDICTION, NOT A REFERENCE   {site['street']}   {size}", (10, 24), 0.55, (0, 0, 180))
    _text(header, f"{prediction['status']} {prediction['reasons'] or ''}   blue: mapped centerline   {site['transect_id']}", (10, 50))
    overlay = np.vstack([header, overlay])

    names = {kind: f"{site['site_id']}-{kind}.png" for kind in ("blind", "overlay")}
    for kind, image in (("blind", blind), ("overlay", overlay)):
        if not cv2.imwrite(str(folder / names[kind]), image):
            raise RoadwidthError(f"Cannot write {folder / names[kind]}.")
    sidecar = {
        **{key: site[key] for key in ("site_id", "street", "block_id", "segment_id", "transect_id", "center", "azimuth_deg")},
        "blind_image": names["blind"], "overlay_image": names["overlay"],
        "crop_pixels": [width, height], "native_gsd_m": asset.gsd_m,
        "enlargement": f"{enlarge} times, nearest neighbor; no new information",
        "pixel_to_map": list(pixel_to_map)[:6], "map_crs": chip.crs,
        "pixel_note": "x to the right and y down from the top left corner of the blind image",
        "source": {"photos": asset.asset_ids, "license": asset.license, "capture_dates": asset.capture_dates, "sha256": asset.sha256},
        "prediction": prediction,
    }  # fmt: skip
    store.write_json(folder / f"{site['site_id']}.json", sidecar)
    return {**names, "metadata": f"{site['site_id']}.json"}
