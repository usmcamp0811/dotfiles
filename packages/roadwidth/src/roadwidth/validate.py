"""Compare the predictions of a frozen sample with independent reference widths.

The test: H0, at most 90 percent of the places are measured within the tolerance, against H1, more than 90 percent.
It is the exact one-sided binomial test, for a sample size that was fixed before the review.
"""

import csv
import json
import math
from collections import Counter

import numpy as np
from pyproj import Transformer
from scipy.stats import beta, binom

from . import FOOT_M, RoadwidthError, store

TARGET, ALPHA = 0.90, 0.05
MAX_ALONG_ROAD_M = 1.5
FIELD_UNCERTAINTY_FT = 0.25
OBSERVATION_COLUMNS = (
    "site_id", "street", "center_lat", "center_lon", "azimuth_deg",  # filled in; the rest is for the reviewer
    "reference_type", "reference_width_ft", "coordinate_type", "edge1_x", "edge1_y", "edge2_x", "edge2_y",
    "reference_uncertainty_ft", "observer", "date", "readable", "reason", "notes",
)  # fmt: skip
REFERENCE_TYPES = {
    "blind_image": "independent marks on the blind image: agreement with the image, not with the ground",
    "field": "measurement on the ground",
    "survey": "surveyed geometry",
}


def p_value(successes: int, count: int, target=TARGET) -> float:
    return float(binom.sf(successes - 1, count, target))


def lower_limit(successes: int, count: int, alpha=ALPHA) -> float:
    """Clopper-Pearson, one-sided."""
    return float(beta.ppf(alpha, successes, count - successes + 1)) if successes else 0.0


def allowed_failures(count: int, target=TARGET, alpha=ALPHA) -> int | None:
    """The most failures with which a sample of this size still passes. None if it cannot pass at all."""
    passing = [failures for failures in range(count + 1) if p_value(count - failures, count, target) < alpha]
    return max(passing, default=None)


def minimum_sample(target=TARGET, alpha=ALPHA, failures=0) -> int:
    count = failures + 1
    while p_value(count - failures, count, target) >= alpha:
        count += 1
    return count


def _number(row, column, site_id) -> float:
    try:
        value = float(row[column])
    except ValueError:
        value = math.nan
    if not math.isfinite(value):
        raise RoadwidthError(f"{site_id}: {column} must be a number, not {row[column]!r}.")
    return value


def _marked_width_ft(row, site, folder) -> float:
    """Distance between two marked edges, along the transect."""
    points = [(_number(row, f"edge{i}_x", site["site_id"]), _number(row, f"edge{i}_y", site["site_id"])) for i in (1, 2)]
    if row["coordinate_type"] == "pixel":
        sidecar_file = folder / "images" / f"{site['site_id']}.json"
        if not sidecar_file.exists():
            raise RoadwidthError(f"{site['site_id']}: pixel coordinates need {sidecar_file}.")
        sidecar = json.loads(sidecar_file.read_text())
        a, b, c, d, e, f = sidecar["pixel_to_map"]
        points = [(a * x + b * y + c, d * x + e * y + f) for x, y in points]
        source = sidecar["map_crs"]
    elif row["coordinate_type"] == "lonlat":
        source = 4326
    else:
        raise RoadwidthError(f"{site['site_id']}: coordinate_type must be pixel or lonlat.")
    to_metric = Transformer.from_crs(source, site["epsg"], always_xy=True)
    (cx, cy), (nx, ny) = site["center_m"], site["normal"]
    across = []
    for point in points:
        x, y = to_metric.transform(*point)
        along = abs((x - cx) * ny - (y - cy) * nx)
        if along > MAX_ALONG_ROAD_M:
            raise RoadwidthError(f"{site['site_id']}: a marked edge is {along:.1f} m away from the transect. Mark the edges on its line.")
        across.append((x - cx) * nx + (y - cy) * ny)
    return abs(across[0] - across[1]) / FOOT_M


def _evaluate(site, row, folder, tolerance) -> dict:
    """One site: PASS, FAIL or PENDING, with the error in feet where both widths exist."""
    prediction = site["prediction"]
    result = {"site_id": site["site_id"], "street": site["street"], "predicted_ft": prediction["width_ft"], "status": prediction["status"],
              "reference_ft": None, "error_ft": None, "outcome": "PENDING", "why": "no observation", "reference_type": None}  # fmt: skip
    row = {key: (value or "").strip() for key, value in row.items() if key}
    readable = row["readable"].lower()
    if readable not in ("", "yes", "no"):
        raise RoadwidthError(f"{site['site_id']}: readable must be yes or no.")
    if readable == "no":
        return result | {"outcome": "FAIL", "why": f"no reference: {row['reason'] or 'unreadable'}"}
    has_width, has_edges = bool(row["reference_width_ft"]), any(row[f"edge{i}_{axis}"] for i in (1, 2) for axis in "xy")
    if not has_width and not has_edges:
        return result
    if has_width and has_edges:
        raise RoadwidthError(f"{site['site_id']}: give reference_width_ft or the two edges, not both.")
    if row["reference_type"] not in REFERENCE_TYPES:
        raise RoadwidthError(f"{site['site_id']}: reference_type must be one of {', '.join(REFERENCE_TYPES)}.")
    reference = _number(row, "reference_width_ft", site["site_id"]) if has_width else _marked_width_ft(row, site, folder)
    if reference <= 0:
        raise RoadwidthError(f"{site['site_id']}: the reference width must be more than 0.")
    result |= {"reference_ft": round(reference, 2), "reference_type": row["reference_type"]}
    if row["reference_uncertainty_ft"]:
        result["reference_uncertainty_ft"] = _number(row, "reference_uncertainty_ft", site["site_id"])
    if prediction["width_m"] is not None:
        error = prediction["width_m"] / FOOT_M - reference
        result["error_ft"] = round(error, 3)
    if prediction["status"] != "VALID":
        return result | {"outcome": "FAIL", "why": f"no valid prediction: {prediction['status']} {prediction['reasons'] or ''}".strip()}
    passed = abs(error) <= tolerance
    return result | {"outcome": "PASS" if passed else "FAIL", "why": "" if passed else f"error of more than {tolerance:g} ft"}


def error_statistics(errors) -> dict | None:
    if not errors:
        return None
    values = np.array(errors)
    size = np.abs(values)
    return {key: round(float(value), 3) for key, value in {
        "mean_signed_error_ft": values.mean(), "mean_absolute_error_ft": size.mean(), "rmse_ft": np.sqrt((values**2).mean()),
        "median_absolute_error_ft": np.median(size), "p90_absolute_error_ft": np.percentile(size, 90), "max_absolute_error_ft": size.max(),
    }.items()} | {"count": len(values)}  # fmt: skip


def validate(run, observations, name="review") -> dict:
    folder = run.folder / name
    manifest_file = folder / "sample-manifest.json"
    if not manifest_file.exists():
        raise RoadwidthError(f"{folder} has no sample. Draw one with roadwidth sample.")
    sample = json.loads(manifest_file.read_text())
    if sample["run_id"] != run.manifest["run_id"]:
        raise RoadwidthError("The sample belongs to another run.")
    target = sample["target"]
    sites = {site["site_id"]: site | {"epsg": run.manifest["plan"]["measurement_epsg"]} for site in sample["sites"]}

    with open(observations, newline="", encoding="utf-8-sig") as file:
        reader = csv.DictReader(file)
        if missing := set(OBSERVATION_COLUMNS) - set(reader.fieldnames or []):
            raise RoadwidthError(f"{observations} has no column {', '.join(sorted(missing))}.")
        rows = list(reader)
    listed = Counter(row["site_id"] for row in rows)
    if listed != Counter(sites.keys()):
        raise RoadwidthError(f"{observations} must have each site of the sample exactly once, and no others.")
    by_site = {row["site_id"]: row for row in rows}
    results = [_evaluate(site, by_site[site_id], folder, target["tolerance_ft"]) for site_id, site in sites.items()]

    outcomes = Counter(result["outcome"] for result in results)
    types = sorted({result["reference_type"] for result in results if result["reference_type"]})
    count, successes, reasons = len(results), outcomes["PASS"], []
    p = p_value(successes, count, target["success_rate"])
    if outcomes["PENDING"]:
        reasons.append(f"{outcomes['PENDING']} sites have no observation yet.")
    if len(types) > 1:
        reasons.append(f"The observations mix reference types ({', '.join(types)}). Use one type for the test.")
    if target["allowed_failures"] is None:
        reasons.append(f"{count} sites are too few for this test, also without any failure.")
    outcome = "INSUFFICIENT_EVIDENCE" if reasons else "PASS" if p < target["alpha"] else "FAIL"

    errors = [r["error_ft"] for r in results if r["error_ft"] is not None and r["status"] == "VALID"]
    groups: dict = {}
    for result, site in zip(results, sites.values()):
        for group in (f"status {site['prediction']['status']}", f"imagery {site['capture_dates'] or 'none'}"):
            groups.setdefault(group, []).append(result)
    uncertain = [r["site_id"] for r in results if r["reference_type"] in ("field", "survey")
                 and r.get("reference_uncertainty_ft", math.inf) > FIELD_UNCERTAINTY_FT]  # fmt: skip
    report = {
        "run_id": sample["run_id"], "sample": name, "software": sample["software"], "seed": sample["seed"],
        "frame_blocks": sample["frame_blocks"], "frame_sha256": sample["frame_sha256"], "design": sample["design"],
        "outcome": outcome, "why_insufficient": reasons, "target": target,
        "planned": count, "passed": successes, "failed": outcomes["FAIL"], "pending": outcomes["PENDING"],
        "valid_predictions": sum(1 for r in results if r["status"] == "VALID"),
        # Before all observations are in, a p-value would invite an early stop.
        "success_rate": round(successes / count, 4) if not reasons else None,
        "p_value": round(p, 5) if not reasons else None,
        "lower_confidence_limit": round(lower_limit(successes, count, target["alpha"]), 4) if not reasons else None,
        "method": "exact one-sided binomial test and Clopper-Pearson limit; blocks count as independent, no finite population correction",
        "reference": {name: REFERENCE_TYPES[name] for name in types},
        "sites_with_reference_uncertainty_over_0.25_ft_or_unknown": uncertain,
        "errors_of_valid_predictions": error_statistics(errors),
        "by_group": {
            group: {"sites": len(members), "passed": sum(1 for m in members if m["outcome"] == "PASS")}
            | {"errors": error_statistics([m["error_ft"] for m in members if m["error_ft"] is not None])}
            for group, members in sorted(groups.items())
        },
        "failure_reasons": dict(Counter(r["why"] for r in results if r["outcome"] == "FAIL").most_common()),
        "limitations": [
            "One place per block: this says nothing about the narrowest place of a segment.",
            "Each block counts the same, however long it is.",
            "Groups are descriptive only.",
            *(["An image review shows agreement with the image. It does not prove the width on the ground."] if "blind_image" in types else []),
            *sample["notes"],
        ],
        "sites": results,
    }  # fmt: skip
    store.write_json(folder / "validation-report.json", report)
    store.write_text(folder / "validation-report.md", _markdown(report))

    layers = run.read_all()
    reviewed = {sites[r["site_id"]]["transect_id"] for r in results if r["outcome"] != "PENDING"}
    transects = layers["transects"]
    transects["review_state"] = transects["review_state"].astype(object)
    transects.loc[transects["transect_id"].isin(reviewed), "review_state"] = "REVIEWED"
    run.write(layers)
    store.export(run, ("csv",))
    return report


def _markdown(report) -> str:
    target, errors = report["target"], report["errors_of_valid_predictions"]
    show = lambda value: "not calculated" if value is None else value
    lines = [
        f"# Validation of run {report['run_id']}, sample {report['sample']}",
        "",
        f"**{report['outcome']}**. Target: more than {target['success_rate']:.0%} of the blocks within {target['tolerance_ft']:g} ft, alpha {target['alpha']}.",
        "",
        *(f"- {reason}" for reason in report["why_insufficient"]),
        f"- Sites: {report['planned']} planned, {report['passed']} passed, {report['failed']} failed, {report['pending']} pending",
        f"- Valid predictions: {report['valid_predictions']} of {report['planned']}",
        f"- p-value: {show(report['p_value'])}",
        f"- Lower {1 - target['alpha']:.0%} confidence limit of the success rate: {show(report['lower_confidence_limit'])}",
        *(f"- Reference: {name}, {meaning}" for name, meaning in report["reference"].items()),
        f"- Method: {report['method']}",
        "",
        "The p-value is not the probability that the measurements are correct.",
        "",
    ]
    if errors:
        lines += ["## Errors of the valid predictions", "", "| Statistic | Value |", "| --- | --- |"]
        lines += [f"| {key.replace('_', ' ')} | {value} |" for key, value in errors.items()] + [""]
    if report["failure_reasons"]:
        lines += ["## Failures", ""] + [f"- {count} times: {why}" for why, count in report["failure_reasons"].items()] + [""]
    lines += ["## Limitations", ""] + [f"- {text}" for text in report["limitations"]] + [""]
    lines += ["## Sites", "", "| Site | Street | Predicted ft | Reference ft | Error ft | Outcome | Why |", "| --- | --- | --- | --- | --- | --- | --- |"]
    for site in report["sites"]:
        cells = [site[key] for key in ("site_id", "street", "predicted_ft", "reference_ft", "error_ft", "outcome", "why")]
        lines.append("| " + " | ".join("" if cell is None else str(cell) for cell in cells) + " |")
    return "\n".join(lines) + "\n"
