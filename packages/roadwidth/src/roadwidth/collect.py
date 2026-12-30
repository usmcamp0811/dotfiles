"""`roadwidth collect`: discover the roads, plan the work, get the imagery, measure, and write the results."""

import platform
import secrets
import signal
from collections import Counter
from concurrent.futures import ProcessPoolExecutor
from dataclasses import asdict
from importlib.metadata import version
from pathlib import Path

import geopandas
import numpy as np
from pyproj import CRS
from shapely.geometry import box

from . import FOOT_M, YARD_M, RoadwidthError, __version__, imagery, measure, review, roads, store
from .plan import CONTEXT_BUFFER_M, HALF_TRANSECT_M, area_km2, buffered, check_bbox, make_plan
from .progress import Display

# What the measurement reads around a segment: the transects, and a little more for the blur of the edges.
CHIP_MARGIN_M = HALF_TRANSECT_M + 3
# A resumed run must have the same values. The other options do not change the measurements.
IDENTITY = ("bbox", "roads", "roads_file", "imagery", "imagery_file", "pavement_file", "segment_yards", "sample_feet",
            "sweep", "include_service_roads")  # fmt: skip
LIBRARIES = ("geopandas", "numpy", "opencv", "pyproj", "rasterio", "scipy", "shapely")


def software() -> dict:
    libraries = {name: version(name) for name in LIBRARIES}
    return {"roadwidth": __version__, "estimator": measure.ESTIMATOR_VERSION, "python": platform.python_version(), **libraries}


def _input_files(options) -> dict:
    names = [options.roads_file, *(options.imagery_file or []), *(options.pavement_file or [])]
    for name in filter(None, names):
        if not Path(name).is_file():
            raise RoadwidthError(f"{name} does not exist.")
    return {str(Path(name).resolve()): imagery.file_hash(Path(name)) for name in names if name}


def _imagery_mode(options) -> str:
    if options.imagery == "auto":
        if options.imagery_file:
            return "local"
        if options.pavement_file and not options.review_images:
            return "none"
        return "naip"
    return options.imagery


def check_options(options) -> None:
    check_bbox(options.bbox)
    if options.roads == "local" and not options.roads_file:
        raise RoadwidthError("--roads local needs --roads-file.")
    if options.roads_file and options.roads != "local":
        raise RoadwidthError("--roads-file needs --roads local.")
    if options.imagery == "local" and not options.imagery_file:
        raise RoadwidthError("--imagery local needs --imagery-file.")
    if options.imagery == "naip" and options.imagery_file:
        raise RoadwidthError("--imagery naip and --imagery-file exclude each other.")
    if options.review_images and options.review_sample < 1 and options.diagnostic_sample < 1:
        raise RoadwidthError("--review-images needs --review-sample or --diagnostic-sample.")
    for name in ("segment_yards", "sample_feet", "review_tolerance_ft", "max_download_mb", "workers"):
        if not getattr(options, name) > 0:
            raise RoadwidthError(f"--{name.replace('_', '-')} must be more than 0.")
    if min(options.review_sample, options.diagnostic_sample) < 0:
        raise RoadwidthError("A sample size cannot be negative.")


def _open_run(options, identity: dict, inputs: dict) -> store.Run:
    if not options.resume:
        run = store.Run.create(options.output)
        run.manifest = {"status": "PLANNING", "created": store.now(), "identity": identity, "input_files": inputs,
                        "software": software(), "warnings": []}  # fmt: skip
        run.save()
        return run
    run = store.Run.open(options.output)
    changed = [key for key in IDENTITY if run.manifest["identity"][key] != identity[key]]
    if changed:
        raise RoadwidthError(f"--resume: the first run had other values for {', '.join(changed)}. See {run.manifest_file}.")
    if run.manifest["input_files"] != inputs:
        raise RoadwidthError("--resume: the input files changed since the first run. Start a new run.")
    before, current = run.manifest["software"], software()
    if (before["roadwidth"], before["estimator"]) != (current["roadwidth"], current["estimator"]):
        raise RoadwidthError("--resume: this is another version of roadwidth than the first run had. Start a new run.")
    if run.sample_folders():
        raise RoadwidthError("--resume: this run has a review sample, so its measurements are frozen. Start a new run.")
    return run


# --- Workers: one process each, with its own open files ----------------------------------------------------------------

_reader = None
_pavement = None
_area = None


def _start_worker(assets, crs_epsg, pavement_shapes, area, ignore_interrupt=True) -> None:
    global _reader, _pavement, _area
    if ignore_interrupt:
        signal.signal(signal.SIGINT, signal.SIG_IGN)  # Ctrl-C is for the main process
    _pavement = measure.Pavement(pavement_shapes) if pavement_shapes is not None else None
    _reader = imagery.ImageReader(assets, CRS.from_epsg(crs_epsg))
    _area = area


def _read_around(reader, bounds):
    west, south, east, north = bounds
    return reader.read((west - CHIP_MARGIN_M, south - CHIP_MARGIN_M, east + CHIP_MARGIN_M, north + CHIP_MARGIN_M))


def _open_pavement(plan, assets, display) -> measure.OpenPavement:
    """Look at the road centers of up to 400 segments, spread over the whole area."""
    phase = display.phase("Pavement look")
    reader = imagery.ImageReader(assets, plan.crs)
    cores = []
    for segment in plan.segments[:: max(1, len(plan.segments) // 400)]:
        planned = [t for t in segment.transects if t.exclusion is None]
        chip = _read_around(reader, segment.line.bounds) if planned else None
        if chip:
            first = chip.assets[0]
            cores.append(measure.core_samples(chip, reader.to_raster[first], planned, assets[first].gsd_m))
    if not sum(map(len, cores)):
        raise RoadwidthError("The images show none of the roads. Compare the bounds in manifest.json with --bbox.")
    found = measure.describe_open_pavement(np.concatenate(cores))
    phase.finish()
    return found


def _measure_segment(task) -> tuple:
    """Returns the segment ID, one record per transect, the used assets, and the text of an error."""
    segment_id, bounds, transects = task
    planned = [t for t in transects if t.exclusion is None]
    used, error = [], ""
    try:
        if not planned:
            measured = []
        elif _pavement is not None:
            measured = [_pavement.measure(t) for t in planned]
        else:
            chip = _read_around(_reader, bounds)
            used = chip.assets if chip else []
            gsd = max((_reader.assets[i].gsd_m for i in used), default=1.0)
            measured = measure.measure_image(chip, _reader.to_raster[used[0]] if used else None, planned, gsd, _area)
    except Exception as problem:  # one bad place must not stop the run; the transects are FAILED with this text
        error = f"{type(problem).__name__}: {problem}"
        measured = [measure.Result("FAILED", ["ERROR"]) for _ in planned]
    remaining = iter(measured)
    results = [measure.excluded(t.exclusion) if t.exclusion else next(remaining) for t in transects]
    return segment_id, store.result_records(results), used, error


def _measure_all(run, plan, assets, pavement_shapes, area, workers, display) -> dict:
    done = run.read_checkpoint()
    segments = {segment.segment_id: segment for segment in plan.segments}
    if unknown := done.keys() - segments.keys():
        raise RoadwidthError(f"The checkpoint has segments that are not planned, for example {min(unknown)}. Start a new run.")
    waiting = [(s.segment_id, s.line.bounds, s.transects) for s in plan.segments if s.segment_id not in done]
    phase = display.phase("Measure", len(plan.segments), "segments")
    if done:
        display.log(f"Resume: {len(done)} of {len(plan.segments)} segments are already measured.")
    phase.resume_from(len(done))
    counts = Counter(result["status"] for record in done.values() for result in record["transects"])
    estimator = measure.ESTIMATOR_VERSION if pavement_shapes is None else "pavement-geometry-1"
    setup = (assets, plan.crs.to_epsg(), pavement_shapes, area)

    def keep(answers, checkpoint):
        for segment_id, results, used, error in answers:
            record = {"transects": results, "assets": used, "estimator": estimator}
            if error:
                display.log(f"Segment {segment_id} failed: {error}")
            else:  # a failed segment is not in the checkpoint, so --resume tries it again
                run.add_checkpoint(checkpoint, segment_id, record)
            done[segment_id] = record
            counts.update(result["status"] for result in results)
            doubtful = counts["LOW_CONFIDENCE"] + counts["NOT_MEASURED"]
            street = segments[segment_id].link.road.name or "unnamed street"
            phase.advance(1, f"{street} {segment_id} | {counts['VALID']} valid, {doubtful} uncertain or missing, {counts['FAILED']} failed")

    with run.checkpoint_file.open("a") as checkpoint:
        if workers == 1 or len(waiting) < 2:
            _start_worker(*setup, ignore_interrupt=False)
            keep(map(_measure_segment, waiting), checkpoint)
        else:
            with ProcessPoolExecutor(workers, initializer=_start_worker, initargs=setup) as pool:
                try:
                    # In planned order, with a bounded number of finished segments in memory.
                    keep(pool.map(_measure_segment, waiting, buffersize=workers * 4), checkpoint)
                except BaseException:
                    pool.shutdown(cancel_futures=True)
                    raise
    if done.keys() != segments.keys():
        raise AssertionError(f"{len(segments.keys() - done.keys())} planned segments have no result.")
    phase.finish(f"{counts['VALID']} valid transects")
    return done


# --- The command -------------------------------------------------------------------------------------------------------


def _read_pavement(paths, bbox, crs):
    if not paths:
        return None
    area = geopandas.GeoSeries([box(*buffered(bbox, HALF_TRANSECT_M))], crs=4326)
    shapes = []
    for path in paths:
        if geopandas.read_file(path, rows=1).crs is None:
            raise RoadwidthError(f"{path} has no coordinate reference system.")
        frame = geopandas.read_file(path, bbox=area).to_crs(crs)
        shapes += [shape for shape in frame.geometry if shape is not None and not shape.is_empty]
    if not shapes:
        raise RoadwidthError("The pavement files have no shapes in this rectangle.")
    return shapes


def _write_results(run, plan, found_roads, done, assets, display) -> dict:
    phase = display.phase("Export")
    layers = store.build_layers(plan, found_roads, done, assets, run.manifest["run_id"])
    run.write(layers)
    store.export(run)
    summary = store.write_summary(run, layers)
    phase.finish()
    return summary


def collect(options, display: Display) -> dict:
    check_options(options)
    identity = {key: getattr(options, key) for key in IDENTITY}
    for key in ("roads_file", "imagery_file", "pavement_file"):  # a relative path can mean another file next time
        value = identity[key]
        identity[key] = [str(Path(p).resolve()) for p in value] if isinstance(value, list) else value and str(Path(value).resolve())
    run = _open_run(options, identity, _input_files(options))
    first_seed = run.manifest.get("options", {}).get("seed")
    if options.seed is None:
        options.seed = first_seed if first_seed is not None else secrets.randbelow(2**31)

    phase = display.phase("Roads")
    around = buffered(options.bbox, CONTEXT_BUFFER_M)
    if options.roads == "osm":
        found_roads, source = roads.load_osm(around, run.cache / "roads-osm.json", options.include_service_roads)
    else:
        found_roads, source = roads.load_local(Path(options.roads_file), around, options.include_service_roads)
    phase.finish(f"{sum(1 for road in found_roads if road.exclusion is None)} eligible roads")

    phase = display.phase("Plan")
    plan = make_plan(found_roads, options.bbox, options.segment_yards * YARD_M, options.sample_feet * FOOT_M, options.sweep)
    digest = plan.digest()
    if run.manifest.get("plan", {}).get("digest", digest) != digest:
        raise RoadwidthError("--resume: the planned segments are not those of the first run. Start a new run.")
    transect_count = sum(len(segment.transects) for segment in plan.segments)
    facts = {
        "digest": digest,
        "measurement_epsg": plan.crs.to_epsg(),
        "measurement_crs": plan.crs.name,
        "sweep_axis_deg": round(plan.sweep_axis_deg, 1),
        "area_km2": round(area_km2(options.bbox), 3),
        "links": len(plan.links),
        "road_length_km": round(sum(link.line.length for link in plan.links) / 1000, 3),
        "segments": len(plan.segments),
        "transects": transect_count,
    }
    phase.finish(f"{facts['links']} links, {facts['road_length_km']} km, {facts['segments']} segments, {transect_count} transects")
    warnings = list(plan.warnings)

    mode = _imagery_mode(options)
    tiles, assets, needed = [], [], {"mode": mode, "assets": []}
    if mode == "naip":
        phase = display.phase("Imagery index")
        areas = [segment.line.buffer(CHIP_MARGIN_M) for segment in plan.segments]
        tiles, missing = imagery.plan_naip(areas, plan.crs, buffered(options.bbox, 2 * CHIP_MARGIN_M))
        needed |= {
            "tiles": len(tiles),
            "tiles_without_imagery": missing,
            "estimated_mb": round(sum(map(imagery.tile_bytes, tiles)) / 1e6),
            "photos": sorted({item["name"] for tile in tiles for item in tile.items}),
        }
        phase.finish(f"{len(tiles)} tiles, about {needed['estimated_mb']} MB")
        if missing:
            warnings.append(f"{missing} image tiles have no complete NAIP coverage. Roads there are NOT_MEASURED.")
    elif mode == "local":
        assets = imagery.local_assets(options.imagery_file, options.imagery_license, options.imagery_date)
        if not options.imagery_license:
            warnings.append("The license of the local imagery is not stated. Use --imagery-license to record it.")
    for warning in warnings:
        display.log(f"Warning: {warning}")

    saved_options = {key: value for key, value in vars(options).items() if key not in ("command", "run")}
    run_id = run.manifest.get("run_id") or f"{run.manifest['created'].replace(':', '').replace('-', '')[:15]}Z-{digest[:8]}"
    run.save(status="PLANNED", run_id=run_id, options=saved_options, roads=source, plan=facts, imagery=needed, warnings=warnings)
    if options.dry_run:
        return _write_results(run, plan, found_roads, {}, [], display)

    if mode == "naip":
        phase = display.phase("Imagery", round(sum(map(imagery.tile_bytes, tiles))), "MB", 1e-6)
        assets = imagery.download_naip(tiles, run.cache, options.max_download_mb, phase.advance)
        phase.finish()
    needed["assets"] = run.set_assets(assets)
    pavement_shapes = _read_pavement(options.pavement_file, options.bbox, plan.crs)
    area = None
    if pavement_shapes is None:
        area = _open_pavement(plan, assets, display)
        needed["open_pavement"] = asdict(area)
    run.save(status="MEASURING", imagery=needed)

    done = _measure_all(run, plan, assets, pavement_shapes, area, options.workers, display)
    failed = any(result["status"] == "FAILED" for record in done.values() for result in record["transects"])
    # The status in the summary is the final one. A crash before the end of the export leaves the checkpoint for --resume.
    run.manifest["status"] = "COMPLETE_WITH_FAILURES" if failed else "COMPLETE"
    summary = _write_results(run, plan, found_roads, done, assets, display)
    run.save(finished=store.now())

    if options.review_sample or options.diagnostic_sample:
        review.draw(run, count=options.review_sample, seed=options.seed, tolerance_ft=options.review_tolerance_ft,
                    images=options.review_images, diagnostic=options.diagnostic_sample, display=display)  # fmt: skip
    return summary
