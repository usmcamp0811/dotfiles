"""Measure the width of the pavement on each transect of one segment. README.md explains the method in words.

Edge definition: the visible change from the continuous pavement at the centerline to something else. A gutter or a
paved shoulder that looks like the road belongs to it. The position is where the image is halfway between the
pavement and what lies outside. For a blurred edge that is the true edge, also between two pixels.
"""

from dataclasses import dataclass

import cv2
import numpy as np
from shapely import STRtree
from shapely.geometry import LineString, Point

from .imagery import Chip
from .plan import HALF_TRANSECT_M

ESTIMATOR_VERSION = "profile-edge-1+line-edge-1"

ALONG_M = 1.5  # each profile is the median of the image from 1.5 m before to 1.5 m after the station
MAX_SHIFT_M = 3.0  # how far the real road may be from the mapped centerline
CORE_M = 1.0  # half of the strip that shows what the pavement looks like
MIN_WIDTH_M = 2.5
MIN_STEP = 9.0  # smallest change of the image that counts as leaving the pavement, in 0..255 units
NOISE_FACTOR = 3.0
OUTSIDE_M = 1.5  # width of the strip next to the pavement that is compared with it
DARK_RATIO = 0.7  # shadow and tree canopy are darker than this part of the pavement's brightness
VEGETATION_SCALE = 255.0
VEGETATION_STEP = 0.08  # more vegetation index than the pavement by this much: plants
GAP_M = 3.0  # how far outside an edge to look for trees, shadow, or pavement that starts again behind a parked car
CONSISTENT_M = 1.0  # an edge this far from the edges of its neighbors is doubtful
PARALLEL_ROAD_M = 12.0  # with a second mapped road this close, it is not clear which pavement is whose
MIN_AGREEING = 3  # a segment with fewer good transects than this gives no width that anything confirms
MIN_OPEN_SHARE = 0.15  # of the road's middle that must be free of plants and shadow, to know the pavement

# Sharp images: see "From sharp imagery" below.
FINE_PIXEL_M = 0.3  # pixels up to this size show the edge of a road as a line
STRIP_M = 0.6  # the strips on both sides of a possible edge that are compared
SOIL_STEP = 16.0  # grass and soil are greener or yellower than pavement by this much, in 0..255 units
CONCRETE_STEP, MAX_CONCRETE_STEP = 1.2, 1.5  # a curb or sidewalk is brighter than asphalt by a factor in this range
LIGHT_STRIP = 1.15  # a strip along the edge that is brighter than the road by this factor may be a sidewalk or a parking strip
SHADOW_STEP = 1.35  # a border of light and shadow changes the brightness by at least this factor, and the color a little
SHADOW_COLOR = 45.0  # more change of color than this is not only a shadow
PAINT_M = 0.8  # wider than a double yellow line
MIN_HALF_M = 0.8  # an edge closer to the mapped centerline than this is paint or a joint
LINE_M = 0.3  # an edge this close to the line belongs to it
RAGGED_M = 0.5  # once the line is known: how far the broken edge of old asphalt may be from it
MIN_ON_LINE = 4  # transects that make a line (all of them, if the segment has fewer), and their share of the segment
MIN_LINE_SHARE = 0.4
MAX_SLOPE = 0.06  # between the edge and the mapped centerline
GUTTER_M = 0.9  # a concrete strip up to this width before the grass is a curb and gutter: it belongs to the road

# Reasons. A transect can have several, joined with ";".
NO_IMAGERY = "NO_IMAGERY"
CANOPY = "CANOPY"
SHADOW = "SHADOW"
CENTER_NOT_PAVEMENT = "CENTER_NOT_PAVEMENT"
NO_EDGE = "NO_EDGE"


@dataclass
class Result:
    status: str
    reasons: list
    width_m: float | None = None
    left: tuple | None = None  # (x, y) in the measurement CRS
    right: tuple | None = None
    shift_m: float | None = None  # middle of the pavement minus the mapped centerline, positive to the left
    contrast: float | None = None  # of the weaker edge, in units of the smallest accepted change


def excluded(reason: str) -> Result:
    return Result("EXCLUDED", [reason])


def _result(transect, left: float, right: float, reasons: list, contrast=None) -> Result:
    """`left` and `right` are offsets along the normal; left is the larger one."""
    (x, y), (nx, ny) = transect.center, transect.normal
    width = left - right
    if width < MIN_WIDTH_M:
        reasons.append("IMPLAUSIBLE_WIDTH")
    if any(right < offset < left for offset in transect.other_roads):
        reasons.append("OTHER_ROAD_IN_INTERVAL")
    return Result(
        status="LOW_CONFIDENCE" if reasons else "VALID",
        reasons=reasons,
        width_m=width,
        left=(x + left * nx, y + left * ny),
        right=(x + right * nx, y + right * ny),
        shift_m=(left + right) / 2,
        contrast=contrast,
    )


# --- From pavement geometry ----------------------------------------------------------------------------------------


class Pavement:
    """Polygons of pavement, or lines of its edges, in the measurement CRS."""

    def __init__(self, shapes):
        parts = [part for item in shapes for part in getattr(item, "geoms", [item])]
        self.polygons = [part for part in parts if part.geom_type == "Polygon"]
        self.lines = [part for part in parts if part.geom_type == "LineString"]
        self.polygon_tree, self.line_tree = STRtree(self.polygons), STRtree(self.lines)

    def measure(self, transect) -> Result:
        (x, y), (nx, ny) = transect.center, transect.normal
        r = HALF_TRANSECT_M
        section = LineString([(x - r * nx, y - r * ny), (x + r * nx, y + r * ny)])
        offset = lambda point: (point[0] - x) * nx + (point[1] - y) * ny

        intervals = []
        for index in self.polygon_tree.query(section, predicate="intersects"):
            hit = section.intersection(self.polygons[index])
            for part in getattr(hit, "geoms", [hit]):
                if part.geom_type == "LineString":
                    intervals.append(sorted((offset(part.coords[0]), offset(part.coords[-1]))))
        if intervals:
            merged = []
            for low, high in sorted(intervals):  # neighboring polygons of one road touch
                if merged and low <= merged[-1][1] + 0.01:
                    merged[-1][1] = max(merged[-1][1], high)
                else:
                    merged.append([low, high])
            low, high = min(merged, key=lambda i: max(i[0], -i[1], 0))
            if max(low, -high, 0) > MAX_SHIFT_M:
                return Result("NOT_MEASURED", [CENTER_NOT_PAVEMENT])
            if min(high, -low) >= r - 0.01:
                return Result("NOT_MEASURED", [NO_EDGE])
            return _result(transect, high, low, ["EDGE_BEYOND_TRANSECT"] if max(high, -low) >= r - 0.01 else [])

        crossings = []
        for index in self.line_tree.query(section, predicate="intersects"):
            hit = section.intersection(self.lines[index])
            crossings += [offset(p.coords[0]) for p in getattr(hit, "geoms", [hit]) if isinstance(p, Point)]
        left, right = [c for c in crossings if c > 0], [c for c in crossings if c <= 0]
        if left and right:
            return _result(transect, min(left), max(right), [])
        return Result("NOT_MEASURED", [NO_EDGE if crossings else "NO_PAVEMENT_DATA"])


# --- From imagery --------------------------------------------------------------------------------------------------


def features(chip: Chip) -> np.ndarray:
    """Colors plus a vegetation index, as (rows, columns, features)."""
    red, green, blue = chip.bands[:3]
    if len(chip.bands) == 4:
        near_infrared = chip.bands[3]
        index = (near_infrared - red) / np.maximum(near_infrared + red, 1)
    else:
        index = (2 * green - red - blue) / np.maximum(red + green + blue, 1)
    return np.dstack([*chip.bands, VEGETATION_SCALE * index]).astype(np.float32)


@dataclass
class OpenPavement:
    """What pavement in the open looks like in the whole area. It tells pavement from a street full of trees."""

    vegetation: float
    brightness: float

    def shows(self, samples) -> np.ndarray:
        """Which samples are neither plants nor shadow."""
        plants = samples[..., -1] > self.vegetation + VEGETATION_SCALE * VEGETATION_STEP
        return ~plants & (samples[..., :3].mean(axis=-1) >= DARK_RATIO * self.brightness)


def core_samples(chip: Chip, to_raster, transects, gsd_m) -> np.ndarray:
    """The middle of the road at each transect, one row of features for each."""
    offsets = np.linspace(-CORE_M, CORE_M, 9)
    values, real = sample_profiles(chip, to_raster, transects, offsets, gsd_m)
    return np.median(values, axis=1)[real.all(axis=1)]


def describe_open_pavement(cores: np.ndarray) -> OpenPavement:
    """The most common vegetation index of the road centers. Pavement is a narrow peak; plants are spread out."""
    index = np.sort(cores[:, -1])
    width = VEGETATION_SCALE * VEGETATION_STEP
    counts = np.searchsorted(index, index + width, side="right") - np.arange(len(index))
    start = index[int(np.argmax(counts))]
    peak = cores[(cores[:, -1] >= start) & (cores[:, -1] <= start + width)]
    return OpenPavement(float(np.median(peak[:, -1])), float(np.median(peak[:, :3].mean(axis=1))))


def sample_profiles(chip: Chip, to_raster, transects, offsets, gsd_m) -> tuple[np.ndarray, np.ndarray]:
    """The image along each transect: (transects, offsets, features), and which offsets have real pixels."""
    centers = np.array([t.center for t in transects])
    normals = np.array([t.normal for t in transects])
    tangents = np.column_stack([normals[:, 1], -normals[:, 0]])
    # Over 25 m a change of coordinate system is linear, so three points per transect are enough.
    project = lambda points: np.column_stack(to_raster.transform(points[:, 0], points[:, 1]))
    origin = project(centers)
    across = (project(centers + normals * HALF_TRANSECT_M) - origin) / HALF_TRANSECT_M
    forward = (project(centers + tangents * HALF_TRANSECT_M) - origin) / HALF_TRANSECT_M

    rows = max(3, 2 * round(ALONG_M / gsd_m) + 1)
    along = np.linspace(-ALONG_M, ALONG_M, rows)
    points = (
        origin[:, None, None, :]
        + along[None, :, None, None] * forward[:, None, None, :]
        + offsets[None, None, :, None] * across[:, None, None, :]
    )
    inverse = ~chip.transform
    x, y = points[..., 0], points[..., 1]
    columns = (inverse.a * x + inverse.b * y + inverse.c - 0.5).astype(np.float32)
    lines = (inverse.d * x + inverse.e * y + inverse.f - 0.5).astype(np.float32)
    count, _, width = columns.shape
    flat = (count * rows, width)
    layers = features(chip)
    # OpenCV's remap takes at most four channels at a time.
    parts = [
        cv2.remap(layers[..., i : i + 4], columns.reshape(flat), lines.reshape(flat), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
        for i in range(0, layers.shape[2], 4)
    ]
    image = np.concatenate([p.reshape(*flat, -1) for p in parts], axis=-1).reshape(count, rows, width, -1)
    real = cv2.remap(chip.valid.astype(np.float32), columns.reshape(flat), lines.reshape(flat), cv2.INTER_LINEAR, borderValue=0)
    return np.median(image, axis=1), (real.reshape(count, rows, width) > 0.99).all(axis=1)


def _rms(difference) -> np.ndarray:
    return np.sqrt(np.mean(np.square(difference), axis=-1))


def _brightness(sample) -> float:
    return float(np.mean(sample[..., :3]))


class _Profile:
    """One cross section. Index 0 is the right end; the step between indexes is constant."""

    def __init__(self, values, offsets, step, gsd_m):
        self.values, self.offsets, self.step = values, offsets, step
        self.margin = max(0.75 * gsd_m, 0.2)  # an edge is blurred over about one pixel

    def between(self, low, high):
        chosen = (self.offsets >= low - 1e-9) & (self.offsets <= high + 1e-9)
        return self.values[chosen]

    def cells(self, meters) -> int:
        return max(1, round(meters / self.step))


def _find_center(profile, reference, limit, area) -> tuple[float | None, str]:
    """The place closest to the mapped centerline that looks like the pavement of this segment."""
    unlike = _rms(profile.values - reference) > limit
    size = profile.cells(CORE_M)
    for shift in sorted(np.arange(-MAX_SHIFT_M, MAX_SHIFT_M + 1e-6, 0.25), key=abs):
        index = int(np.argmin(np.abs(profile.offsets - shift)))
        if not unlike[index - size : index + size + 1].any():
            return float(shift), ""
    core = np.median(profile.between(-CORE_M, CORE_M), axis=0)
    return None, _what_hides(core, area)


def _what_hides(core, area) -> str:
    if core[-1] > area.vegetation + VEGETATION_SCALE * VEGETATION_STEP:
        return CANOPY
    return SHADOW if _brightness(core) < DARK_RATIO * area.brightness else CENTER_NOT_PAVEMENT


def _find_edge(profile, center, side, noise) -> tuple[float | None, float, list]:
    """Walk outward from the center. Returns the offset of the edge, its contrast, and doubts about it."""
    inside = np.median(profile.between(center - CORE_M, center + CORE_M), axis=0)
    limit = max(MIN_STEP, NOISE_FACTOR * noise)
    start = int(np.argmin(np.abs(profile.offsets - center)))
    order = np.arange(start, len(profile.offsets) if side > 0 else -1, side)
    values, offsets = profile.values[order], profile.offsets[order]
    left_pavement = _rms(values - inside) > limit

    sustained = profile.cells(0.6)
    runs = np.convolve(left_pavement, np.ones(sustained), "full")[sustained - 1 :] >= sustained
    if not runs.any():
        return None, 0.0, [NO_EDGE]
    first = int(np.argmax(runs))

    # Compare the strips just inside and just outside, and find the halfway point between them.
    margin, strip = profile.cells(profile.margin), profile.cells(OUTSIDE_M)
    change = _rms(np.gradient(values, axis=0))
    near = slice(max(0, first - margin), min(len(values), first + 2 * margin + 1))
    steepest = near.start + int(np.argmax(change[near]))
    before = values[max(0, steepest - margin - strip) : max(1, steepest - margin)]
    after = values[steepest + margin : steepest + margin + strip]
    if len(after) < strip // 2:
        return None, 0.0, [NO_EDGE]
    before, after = np.median(before, axis=0), np.median(after, axis=0)
    direction = after - before
    contrast = float(_rms(direction)) / limit
    if contrast < 1:
        return None, contrast, [NO_EDGE]
    progress = (values - before) @ direction / (direction @ direction)
    window = np.arange(max(1, steepest - 2 * margin), min(len(values), steepest + 2 * margin + 1))
    crossing = [i for i in window if progress[i - 1] < 0.5 <= progress[i]]
    if not crossing:
        return None, contrast, [NO_EDGE]
    index = min(crossing, key=lambda i: abs(i - steepest))
    part = (0.5 - progress[index - 1]) / (progress[index] - progress[index - 1])
    edge = float(offsets[index - 1] + part * (offsets[index] - offsets[index - 1]))

    doubts = []
    plants = after[-1] > before[-1] + VEGETATION_SCALE * VEGETATION_STEP
    # Trees and shadow just outside can cover the real edge, and they tint the pavement next to them.
    outside = values[index + margin : index + profile.cells(GAP_M)]
    dark = outside[:, :3].mean(axis=1) < DARK_RATIO * _brightness(before)
    if dark.mean() > 0.2:
        shade = np.median(outside[dark], axis=0)
        doubts.append(CANOPY if shade[-1] > before[-1] + VEGETATION_SCALE * VEGETATION_STEP else SHADOW)
    elif not plants:
        # A car, a stain or a patch: the pavement goes on behind it.
        behind = ~left_pavement[index + margin : index + profile.cells(GAP_M) + sustained]
        if (np.convolve(behind, np.ones(sustained), "valid") >= sustained).any():
            doubts.append("PAVEMENT_CONTINUES")
        # A light strip of less than about 1 m before the grass: a gutter, or a sidewalk at the curb.
        outer = values[index + profile.cells(1.0) + margin : index + profile.cells(1.0) + margin + strip]
        if len(outer) and np.median(outer[:, -1]) > after[-1] + VEGETATION_SCALE * VEGETATION_STEP:
            doubts.append("CURB_AMBIGUOUS")
    return edge, contrast, doubts


def measure_image(chip: Chip | None, to_raster, transects, gsd_m, area: OpenPavement) -> list[Result]:
    """Measure the transects of one segment. They share one description of what the pavement looks like."""
    if chip is None:
        return [Result("NOT_MEASURED", [NO_IMAGERY]) for _ in transects]
    if gsd_m <= FINE_PIXEL_M:
        return _measure_sharp(chip, to_raster, transects, gsd_m, area)
    step = min(0.15, gsd_m / 2)
    count = round(HALF_TRANSECT_M / step)
    offsets = np.arange(-count, count + 1) * step
    values, real = sample_profiles(chip, to_raster, transects, offsets, gsd_m)
    near = np.abs(offsets) <= HALF_TRANSECT_M / 2
    has_image = real[:, near].all(axis=1)

    # Pavement: the common color near the centerline, without the plants and shadows above it.
    in_core = np.abs(offsets) <= CORE_M
    core = values[has_image][:, in_core].reshape(-1, values.shape[-1])
    results: list = [None] * len(transects)
    plain = core[area.shows(core)]
    known = len(plain) > MIN_OPEN_SHARE * len(core)
    if known:
        reference = np.median(plain, axis=0)
        noise = float(_rms(1.4826 * np.median(np.abs(plain - reference), axis=0)))

    found = {}
    for index, transect in enumerate(transects):
        if not has_image[index]:
            results[index] = Result("NOT_MEASURED", [NO_IMAGERY])
            continue
        profile = _Profile(values[index], offsets, step, gsd_m)
        if not known:
            results[index] = Result("NOT_MEASURED", [_what_hides(np.median(values[index][in_core], axis=0), area)])
            continue
        center, problem = _find_center(profile, reference, 2 * max(MIN_STEP, NOISE_FACTOR * noise), area)
        if center is None:
            results[index] = Result("NOT_MEASURED", [problem])
            continue
        left, left_contrast, left_doubts = _find_edge(profile, center, 1, noise)
        right, right_contrast, right_doubts = _find_edge(profile, center, -1, noise)
        doubts = sorted(set(left_doubts + right_doubts))
        if any(abs(offset) < PARALLEL_ROAD_M for offset in transect.other_roads):
            doubts.append("PARALLEL_ROAD")
        if left is None or right is None:
            results[index] = Result("NOT_MEASURED", doubts, contrast=min(left_contrast, right_contrast))
            continue
        results[index] = _result(transect, left, right, doubts, min(left_contrast, right_contrast))
        found[index] = (left, right)

    _check_neighbors(results, found)
    return results


def _check_neighbors(results, found) -> None:
    """Doubt an edge that the other edges of the segment do not confirm: a driveway or a hidden edge."""
    trusted = [index for index in found if results[index].status == "VALID"]
    if len(trusted) < min(MIN_AGREEING, len(results)):
        _doubt(results, trusted, "NOT_CONFIRMED")
        return
    middle = np.median([found[index] for index in trusted], axis=0)
    for index, edges in found.items():
        if np.abs(np.array(edges) - middle).max() > CONSISTENT_M:
            _doubt(results, [index], "EDGE_NOT_IN_LINE")
    trusted = [index for index in found if results[index].status == "VALID"]
    if len(trusted) < min(MIN_AGREEING, len(results)):
        _doubt(results, trusted, "NOT_CONFIRMED")


def _doubt(results, indexes, reason) -> None:
    for index in indexes:
        results[index].reasons.append(reason)
        results[index].status = "LOW_CONFIDENCE"


# --- From sharp imagery --------------------------------------------------------------------------------------------
#
# Sharp images also show cracks, patches, and the shadows of bare branches. One profile cannot tell them from an edge,
# but the edge of a road is a line along the segment. First collect all possible edges of all transects, then find the
# line of each side. A transect has an edge only where its own pixels show one on that line.


def _soil(values) -> np.ndarray:
    """How green or yellow the ground is. Grass, dry grass and soil are high; asphalt and concrete are low."""
    red, green, blue = values[..., 0], values[..., 1], values[..., 2]
    return values[..., -1] + VEGETATION_SCALE * (red - blue) / np.maximum(red + green + blue, 1)


def _possible_edges(values, offsets, step, side) -> tuple[np.ndarray, np.ndarray]:
    """Offsets where the ground changes from pavement to something else, walking outward: to soil, and to concrete."""
    order = slice(None) if side > 0 else slice(None, None, -1)
    soil, bright, places = _soil(values)[order], values[order][:, :3].mean(axis=1), offsets[order]
    size, gap = max(1, round(STRIP_M / step)), max(1, round(0.1 / step))
    mean = lambda line: np.convolve(line, np.ones(size) / size, "valid")
    # Index i compares the strip that starts at i with the one behind it.
    inner = slice(0, len(places) - 2 * size - gap + 1)
    outer = slice(size + gap, None)
    middle = places[inner] + side * step * (size + (gap - 1) / 2)
    change = mean(soil)[outer] - mean(soil)[inner]
    ratio = mean(bright)[outer] / np.maximum(mean(bright)[inner], 1)
    light = (np.maximum(ratio, 1 / np.maximum(ratio, 0.01)) > SHADOW_STEP) & (np.abs(change) < SHADOW_COLOR)
    # Painted lines are yellow or bright too, but behind them the pavement goes on.
    far = np.minimum(np.arange(len(change)) + size + gap + max(1, round(PAINT_M / step)), len(places) - size)
    lasting = mean(soil)[far] - mean(soil)[inner] >= SOIL_STEP / 2
    still_bright = mean(bright)[far] >= CONCRETE_STEP * mean(bright)[inner]
    # From shadow to light, asphalt also looks yellower.
    is_soil = (change >= SOIL_STEP) & lasting & ~(light & (ratio > 1))
    is_concrete = (ratio >= CONCRETE_STEP) & (ratio <= MAX_CONCRETE_STEP) & (np.abs(change) < SOIL_STEP / 2) & still_bright

    def peaks(line, accepted):
        # The highest place first, then the conditions: the slope of a shadow must not pass as a smaller step.
        reach = size // 2
        padded = np.pad(line, reach, constant_values=-np.inf)
        highest = np.lib.stride_tricks.sliding_window_view(padded, 2 * reach + 1).max(axis=1)
        return middle[(line == highest) & accepted & (side * middle >= MIN_HALF_M)]

    return peaks(change, is_soil), peaks(ratio, is_concrete)


def _innermost_line(chainages, edges, side, count) -> np.ndarray | None:
    """The offset at each transect of the line closest to the road's middle that enough transects show."""
    along = np.concatenate([np.full(len(found), chainages[i]) for i, found in enumerate(edges)])
    places = np.concatenate(edges)
    needed = max(min(MIN_ON_LINE, count), MIN_LINE_SHARE * count, 1)
    lines = []
    for i in range(len(places)):
        others = np.flatnonzero(along > along[i] + 6)
        for slope in [0.0, *((places[others] - places[i]) / (along[others] - along[i]))]:
            if abs(slope) <= MAX_SLOPE:
                near = np.abs(places - places[i] - slope * (along - along[i])) <= LINE_M
                support = len(np.unique(along[near]))
                if support >= needed:
                    slope, level = np.polyfit(along[near], places[near], 1) if support > 2 else (0.0, places[near].mean())
                    lines.append((support, slope * chainages + level))
    if not lines:
        return None
    first = min(side * np.median(line) for _, line in lines)
    return max((item for item in lines if side * np.median(item[1]) < first + 2 * LINE_M), key=lambda item: item[0])[1]


def _on_line(edges, line, index) -> float | None:
    if line is None or not len(edges[index]):
        return None
    nearest = min(edges[index], key=lambda place: abs(place - line[index]))
    return float(nearest) if abs(nearest - line[index]) <= RAGGED_M else None


def _ground_between(values, offsets, left, right) -> list:
    """Doubts about what lies between the center and the two edges."""
    core = np.median(values[np.abs(offsets) <= CORE_M], axis=0)
    inside = (offsets > right + 0.3) & (offsets < left - 0.3)
    doubts = []
    if (_soil(values[inside]) > _soil(core) + SOIL_STEP).mean() > 0.1:
        doubts.append("SOIL_IN_INTERVAL")
    for strip in ((offsets > left - 1.3) & (offsets < left - 0.3), (offsets > right + 0.3) & (offsets < right + 1.3)):
        ratio = _brightness(np.median(values[strip], axis=0)) / max(_brightness(core), 1)
        if ratio > LIGHT_STRIP:
            doubts.append("CURB_AMBIGUOUS")
        elif ratio < DARK_RATIO:
            doubts.append(SHADOW)
    return sorted(set(doubts))


def _measure_sharp(chip, to_raster, transects, gsd_m, area) -> list[Result]:
    step = min(0.05, gsd_m / 2)
    count = round(HALF_TRANSECT_M / step)
    offsets = np.arange(-count, count + 1) * step
    values, real = sample_profiles(chip, to_raster, transects, offsets, gsd_m)
    has_image = real[:, np.abs(offsets) <= HALF_TRANSECT_M / 2].all(axis=1)
    chainages = np.array([t.chainage_m for t in transects])
    cores = np.median(values[:, np.abs(offsets) <= CORE_M], axis=1)

    sides = []  # for each side: the edge at each transect
    for side in (1, -1):
        both = [_possible_edges(v, offsets, step, side) if ok else (np.empty(0), np.empty(0)) for v, ok in zip(values, has_image)]
        soil, concrete = [pair[0] for pair in both], [pair[1] for pair in both]
        soil_line = _innermost_line(chainages, soil, side, has_image.sum())
        concrete_line = _innermost_line(chainages, concrete, side, has_image.sum())
        strip = np.inf
        if soil_line is not None and concrete_line is not None:
            strip = side * np.median(soil_line - concrete_line)
        use_concrete = concrete_line is not None and (soil_line is None or strip > GUTTER_M)
        edges, line = (concrete, concrete_line) if use_concrete else (soil, soil_line)
        sides.append([_on_line(edges, line, index) for index in range(len(transects))])

    results, found = [], {}
    for index, transect in enumerate(transects):
        left, right = sides[0][index], sides[1][index]
        if not has_image[index]:
            results.append(Result("NOT_MEASURED", [NO_IMAGERY]))
        elif cores[index][-1] > area.vegetation + VEGETATION_SCALE * VEGETATION_STEP:
            results.append(Result("NOT_MEASURED", [CANOPY]))
        elif left is None or right is None:
            results.append(Result("NOT_MEASURED", [NO_EDGE]))
        else:
            doubts = _ground_between(values[index], offsets, left, right) if left - right > MIN_WIDTH_M else []
            if any(abs(offset) < PARALLEL_ROAD_M for offset in transect.other_roads):
                doubts.append("PARALLEL_ROAD")
            results.append(_result(transect, left, right, doubts))
            found[index] = (left, right)
    _check_neighbors(results, found)
    return results
