"""Turn roads into links, blocks, segments of at most 50 yards, and transects.

link      a road between two junctions, way ends or edges of the area
block     the links between two real junctions; the unit of the review sample
segment   a piece of one link, at most `segment_m` long
transect  one planned cross section of a segment

All geometry here is in the measurement CRS (UTM, meters). A distance in UTM differs from the ground distance by at
most 0.1 percent, less than 1 cm for a road width.
"""

import hashlib
import json
import math
from collections import defaultdict
from dataclasses import dataclass, field

import numpy as np
from pyproj import CRS, Geod, Transformer
from scipy.spatial import cKDTree
from shapely import STRtree
from shapely.geometry import LineString, Point
from shapely.ops import substring

from . import RoadwidthError
from .roads import Road
from .sweep import order_segments

MAX_AREA_KM2 = 500
CONTEXT_BUFFER_M = 100  # roads outside the rectangle, for junctions near its edge
HALF_TRANSECT_M = 25.0
TANGENT_REACH_M = 5.0  # the tangent is the chord from 5 m before to 5 m after the station
SIDE_ACCESS_RADIUS_M = 6.0
# A junction influences the pavement as far as half of the other road plus the corner. A bridge hides as much.
CORNER_M = 8.0
HALF_ROAD_M = {"motorway": 8, "trunk": 10, "primary": 10, "secondary": 8, "tertiary": 5}
DEFAULT_HALF_ROAD_M = 4


@dataclass
class Link:
    link_id: str
    road: Road
    line: LineString
    start_node: object  # None where the edge of the area cuts the road
    end_node: object
    parent: tuple  # the uncut link: (road index, number)
    block_id: str = ""


@dataclass
class Transect:
    transect_id: str
    chainage_m: float  # from the start of the link
    center: tuple
    normal: tuple  # unit vector to the left of the link's direction
    exclusion: str | None
    other_roads: list  # offsets where other roads cross this transect, positive to the left


@dataclass
class Segment:
    segment_id: str
    link: Link
    start_m: float
    end_m: float
    line: LineString
    transects: list = field(default_factory=list)
    sweep_rank: int = -1
    sweep_direction: int = 1  # -1: against the direction of the link


@dataclass
class Plan:
    crs: CRS
    links: list
    segments: list  # in the order of the sweep
    warnings: list
    sweep_axis_deg: float = 0.0

    def digest(self) -> str:
        """Identity of the planned work. A resumed run must have the same one."""
        items = [
            [s.segment_id, s.sweep_rank, [[t.transect_id, round(t.center[0], 2), round(t.center[1], 2), t.exclusion] for t in s.transects]]
            for s in self.segments
        ]
        return hashlib.sha256(json.dumps(items).encode()).hexdigest()


def check_bbox(bbox) -> None:
    west, south, east, north = bbox
    if not all(math.isfinite(value) for value in bbox):
        raise RoadwidthError("--bbox: all four values must be numbers.")
    if not (-180 <= west <= 180 and -180 <= east <= 180 and -80 <= south <= 84 and -80 <= north <= 84):
        raise RoadwidthError("--bbox: expected west south east north in degrees, latitude from -80 to 84.")
    if west >= east:
        raise RoadwidthError("--bbox: west must be less than east. A rectangle across the 180th meridian is not supported.")
    if south >= north:
        raise RoadwidthError("--bbox: south must be less than north. The order is west south east north.")
    area = area_km2(bbox)
    if area > MAX_AREA_KM2:
        raise RoadwidthError(f"--bbox: {area:.0f} km² is more than the limit of {MAX_AREA_KM2} km². Collect it in smaller rectangles.")


def area_km2(bbox) -> float:
    west, south, east, north = bbox
    square_meters, _ = Geod(ellps="WGS84").polygon_area_perimeter([west, east, east, west], [south, south, north, north])
    return abs(square_meters) / 1e6


def measurement_crs(bbox) -> CRS:
    """The WGS 84 / UTM zone of the middle of the rectangle."""
    west, south, east, north = bbox
    zone = min(60, int(((west + east) / 2 + 180) // 6) + 1)
    return CRS.from_epsg((32600 if south + north >= 0 else 32700) + zone)


def buffered(bbox, meters: float) -> tuple:
    west, south, east, north = bbox
    dy = meters / 110_500
    dx = meters / (111_300 * math.cos(math.radians(max(abs(south), abs(north)))))
    return west - dx, south - dy, east + dx, north + dy


def clip_line(coords, bbox) -> list:
    """The parts of a line inside a rectangle, in order: (coords, starts at the line's start, ends at its end).

    Shapely's intersection can reverse a line or split it where it crosses itself, so this clips edge by edge.
    """
    west, south, east, north = bbox
    parts, current = [], []
    for index, ((x0, y0), (x1, y1)) in enumerate(zip(coords, coords[1:])):
        low, high = 0.0, 1.0
        dx, dy = x1 - x0, y1 - y0
        for p, q in ((-dx, x0 - west), (dx, east - x0), (-dy, y0 - south), (dy, north - y0)):
            if p == 0:
                if q < 0:
                    low, high = 1.0, 0.0
            elif p < 0:
                low = max(low, q / p)
            else:
                high = min(high, q / p)
        if low >= high:
            continue
        first = (x0, y0) if low == 0 else (x0 + low * dx, y0 + low * dy)
        last = (x1, y1) if high == 1 else (x0 + high * dx, y0 + high * dy)
        if not current:
            current, from_start = [first], index == 0 and low == 0
        current.append(last)
        if high < 1:
            parts.append((current, from_start, False))
            current = []
    if current:
        parts.append((current, from_start, current[-1] == tuple(coords[-1])))
    return parts


def node_degrees(roads) -> dict:
    """How many road ends meet at each node. A road that passes through a node counts twice."""
    degree = defaultdict(int)
    for road in roads:
        for position, node in enumerate(road.nodes):
            degree[node] += 1 if position in (0, len(road.nodes) - 1) else 2
    return degree


def make_links(roads, bbox, transform) -> tuple[list[Link], dict]:
    degree = node_degrees(roads)
    links, used = [], set()
    for road_index, road in enumerate(roads):
        cuts = [0] + [i for i in range(1, len(road.nodes) - 1) if degree[road.nodes[i]] >= 3] + [len(road.nodes) - 1]
        xs, ys = transform.transform(*zip(*road.coords))
        along = np.concatenate([[0], np.cumsum(np.hypot(np.diff(xs), np.diff(ys)))])
        for number, (first, last) in enumerate(zip(cuts, cuts[1:])):
            coords = road.coords[first : last + 1]
            whole = LineString(zip(xs[first : last + 1], ys[first : last + 1]))
            for part, from_start, to_end in clip_line(coords, bbox):
                line = LineString(zip(*transform.transform(*zip(*part))))
                if line.length < 0.001:
                    continue
                start = along[first] + (0 if from_start else whole.project(Point(line.coords[0])))
                # The start along the source way, in decimeters: the ID does not depend on the other links.
                link_id = base = f"{road.source_id}-{round(start * 10)}"
                repeat = 1
                while link_id in used:
                    repeat += 1
                    link_id = f"{base}.{repeat}"
                used.add(link_id)
                nodes = (road.nodes[first] if from_start else None, road.nodes[last] if to_end else None)
                links.append(Link(link_id, road, line, *nodes, parent=(road_index, number)))
    return links, degree


def assign_blocks(links, degree) -> None:
    """Join links that meet where nothing else does: a way that ends mid-block is not a junction."""
    group = {link.link_id: link.link_id for link in links}

    def find(key):
        while group[key] != key:
            key = group[key]
        return key

    meeting = defaultdict(list)
    for link in links:
        meeting["parent", link.parent].append(link.link_id)
        for node in (link.start_node, link.end_node):
            if node is not None and degree[node] == 2:
                meeting["node", node].append(link.link_id)
    for members in meeting.values():
        for other in members[1:]:
            a, b = sorted((find(members[0]), find(other)))
            group[b] = a
    for link in links:
        link.block_id = find(link.link_id)


def stations(length: float, spacing: float) -> list[float]:
    """The middle of each full or partial spacing: 5, 15, 25 ... ft. A very short piece gets its midpoint."""
    found = []
    while (position := spacing * (len(found) + 0.5)) < length - 1e-6:
        found.append(position)
    return found or [length / 2]


def _normal(line: LineString, position: float) -> tuple:
    before = line.interpolate(max(0, position - TANGENT_REACH_M))
    after = line.interpolate(min(line.length, position + TANGENT_REACH_M))
    dx, dy = after.x - before.x, after.y - before.y
    if math.hypot(dx, dy) < 1e-6:  # a loop shorter than the reach
        (x0, y0), (x1, y1) = line.coords[0], line.coords[1]
        dx, dy = x1 - x0, y1 - y0
    size = math.hypot(dx, dy)
    return -dy / size, dx / size


def _half_road(road) -> int:
    return HALF_ROAD_M.get(road.road_class.removesuffix("_link"), DEFAULT_HALF_ROAD_M)


class Surroundings:
    """Junctions, driveways and other roads near a station."""

    def __init__(self, roads, links, degree, transform):
        eligible = [road for road in roads if road.exclusion is None]
        # Only roads for cars change the pavement: a footway across the road does not.
        motor = [road for road in roads if road.exclusion in (None, "SERVICE_ROAD", "PRIVATE_OR_CLOSED")]
        half_road, position = defaultdict(int), {}
        for road in eligible:
            half = _half_road(road)
            for node, coord in zip(road.nodes, road.coords):
                half_road[node], position[node] = max(half_road[node], half), coord
        junctions = sorted((position[n], half_road[n] + CORNER_M) for n in position if degree[n] >= 3)
        side_nodes = {node for road in motor if road.exclusion for node in road.nodes}
        sides = sorted(position[node] for node in position if node in side_nodes)
        self.junctions = self._tree([p for p, _ in junctions], transform)
        self.junction_radius = np.array([radius for _, radius in junctions])
        self.sides = self._tree(sides, transform)

        self.lines = [LineString(zip(*transform.transform(*zip(*road.coords)))) for road in motor]
        self.nodes = [set(road.nodes) for road in motor]
        self.ids = [road.source_id for road in motor]
        self.tree = STRtree(self.lines)

        # Where roads cross without a shared node, one is on a bridge.
        bridges = []
        for a, b in zip(*self.tree.query(self.lines, predicate="crosses")):
            if a >= b:
                continue
            shared = {position[node] for node in self.nodes[a] & self.nodes[b] if node in position}
            shared = [Point(transform.transform(*coord)) for coord in shared]
            hit = self.lines[a].intersection(self.lines[b])
            for part in getattr(hit, "geoms", [hit]):
                point = Point(part.coords[0])
                if all(point.distance(node) > 1 for node in shared):
                    bridges.append((point.x, point.y, max(_half_road(motor[a]), _half_road(motor[b])) + CORNER_M))
        self.bridges = cKDTree([(x, y) for x, y, _ in bridges]) if bridges else None
        self.bridge_radius = np.array([radius for *_, radius in bridges])

    @staticmethod
    def _tree(points, transform):
        return cKDTree(np.column_stack(transform.transform(*zip(*points)))) if points else None

    @staticmethod
    def _within(tree, radius, x, y) -> bool:
        if tree is None:
            return False
        near = tree.query_ball_point((x, y), radius.max())
        return any(math.dist((x, y), tree.data[i]) < radius[i] for i in near)

    def near_junction(self, x, y) -> bool:
        return self._within(self.junctions, self.junction_radius, x, y)

    def near_bridge(self, x, y) -> bool:
        return self._within(self.bridges, self.bridge_radius, x, y)

    def near_side_access(self, x, y) -> bool:
        return self.sides is not None and self.sides.query((x, y))[0] < SIDE_ACCESS_RADIUS_M

    def crossings(self, center, normal, own_ids) -> list[float]:
        """Offsets where roads of other blocks cross the transect."""
        (x, y), (nx, ny) = center, normal
        r = HALF_TRANSECT_M
        transect = LineString([(x - r * nx, y - r * ny), (x + r * nx, y + r * ny)])
        found = []
        for index in self.tree.query(transect, predicate="intersects"):
            if self.ids[index] in own_ids:
                continue
            hit = transect.intersection(self.lines[index])
            for part in getattr(hit, "geoms", [hit]):
                px, py = part.coords[0]
                found.append(round((px - x) * nx + (py - y) * ny, 2))
        return sorted(found)


def make_segments(links, surroundings, segment_m, spacing_m) -> list[Segment]:
    own_ids = defaultdict(set)
    for link in links:
        own_ids[link.block_id].add(link.road.source_id)
    segments = []
    for link in links:
        length = link.line.length
        count = max(1, math.ceil(length / segment_m - 1e-6))
        for number in range(count):
            start, end = number * segment_m, min(length, (number + 1) * segment_m)
            segment = Segment(f"{link.link_id}-S{number + 1:03}", link, start, end, substring(link.line, start, end))
            for k, offset in enumerate(stations(end - start, spacing_m)):
                position = start + offset
                point = link.line.interpolate(position)
                center, normal = (point.x, point.y), _normal(link.line, position)
                others = surroundings.crossings(center, normal, own_ids[link.block_id])
                if surroundings.near_junction(*center):
                    exclusion = "JUNCTION"
                elif link.road.tags.get("tunnel", "no") != "no":
                    exclusion = "TUNNEL"
                elif surroundings.near_bridge(*center):
                    exclusion = "CROSSING_ROAD"
                elif surroundings.near_side_access(*center):
                    exclusion = "SIDE_ACCESS"
                else:
                    exclusion = None
                segment.transects.append(Transect(f"{segment.segment_id}-T{k + 1:02}", position, center, normal, exclusion, others))
            segments.append(segment)
    return segments


def unsplit_crossings(links) -> int:
    """Crossings without a shared vertex: bridges, or a local file that is not split at its junctions."""
    lines = [link.line for link in links]
    tree = STRtree(lines)
    first, second = tree.query(lines, predicate="crosses") if lines else ([], [])
    return sum(1 for a, b in zip(first, second) if a < b)


def make_plan(roads, bbox, segment_m, spacing_m, sweep="auto") -> Plan:
    crs = measurement_crs(bbox)
    transform = Transformer.from_crs(4326, crs, always_xy=True)
    eligible = [road for road in roads if road.exclusion is None]
    links, degree = make_links(eligible, bbox, transform)
    if not links:
        raise RoadwidthError("No eligible roads in this rectangle. Check the order of --bbox: west south east north.")
    assign_blocks(links, degree)
    segments = make_segments(links, Surroundings(roads, links, degree, transform), segment_m, spacing_m)
    warnings = []
    if crossings := unsplit_crossings(links):
        warnings.append(
            f"{crossings} crossings of road links have no shared vertex. They are treated as bridges, and not as junctions."
        )
    ordered, axis = order_segments(links, segments, sweep)
    return Plan(crs, links, ordered, warnings, axis)
