"""Read road centerlines from OpenStreetMap or a local vector file, and decide which ones are eligible."""

import json
import re
from collections import Counter
from dataclasses import dataclass
from pathlib import Path

import geopandas
from shapely import STRtree
from shapely.geometry import LineString, Point, box

from . import RoadwidthError, web

OVERPASS_URL = "https://overpass-api.de/api/interpreter"
OSM_LICENSE = "© OpenStreetMap contributors, Open Database License (ODbL) 1.0"

PUBLIC_CLASSES = {
    "motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential", "living_street", "road",
    "motorway_link", "trunk_link", "primary_link", "secondary_link", "tertiary_link",
    "unknown",  # a local file without a road class
}  # fmt: skip
NOT_BUILT = {"construction", "proposed", "planned", "abandoned", "razed", "disused"}
KEPT_TAGS = ("access", "motor_vehicle", "oneway", "surface", "bridge", "tunnel", "layer", "service", "lanes", "width")
UNPAVED = {"unpaved", "gravel", "fine_gravel", "dirt", "ground", "earth", "grass", "sand", "compacted", "pebblestone", "mud"}


@dataclass
class Road:
    """One source feature. `nodes` has one key per coordinate; roads meet at grade only where they share a key."""

    source_id: str
    name: str | None
    road_class: str
    tags: dict
    coords: list  # (longitude, latitude)
    nodes: list
    exclusion: str | None

    @property
    def surface_kind(self) -> str:
        surface = self.tags.get("surface")
        if not surface:
            return "unknown"
        return "unpaved" if surface in UNPAVED else "paved"


def exclusion_reason(road_class: str, tags: dict, include_service: bool) -> str | None:
    if road_class in NOT_BUILT:
        return "NOT_BUILT"
    if tags.get("area") == "yes":
        return "AREA_FEATURE"
    if road_class == "service":
        if not include_service:
            return "SERVICE_ROAD"
    elif road_class not in PUBLIC_CLASSES:
        return "NOT_A_MOTOR_ROAD"
    # The most specific tag wins: motor_vehicle=yes on access=no is open to cars.
    if tags.get("motor_vehicle", tags.get("access")) in {"private", "no"}:
        return "PRIVATE_OR_CLOSED"
    return None


def _road(source_id, tags: dict, road_class: str, coords, nodes, include_service: bool) -> Road:
    return Road(
        source_id=source_id,
        name=tags.get("name") or None,
        road_class=road_class,
        tags={key: tags[key] for key in KEPT_TAGS if tags.get(key)},
        coords=coords,
        nodes=nodes,
        exclusion=exclusion_reason(road_class, tags, include_service),
    )


def parse_overpass(document: dict, include_service: bool) -> list[Road]:
    roads = []
    for way in sorted((e for e in document["elements"] if e["type"] == "way"), key=lambda e: e["id"]):
        coords = [(point["lon"], point["lat"]) for point in way["geometry"]]
        tags = way.get("tags", {})
        if len(coords) >= 2:
            roads.append(_road(f"w{way['id']}", tags, tags["highway"], coords, way["nodes"], include_service))
    return roads


def load_osm(bounds, cache_file: Path, include_service: bool) -> tuple[list[Road], dict]:
    """`bounds` is west, south, east, north. The answer is cached, so a resumed run has the same network."""
    if not cache_file.exists():
        west, south, east, north = bounds
        query = f'[out:json][timeout:120];way["highway"]({south},{west},{north},{east});out body geom;'
        body = web.request("POST", OVERPASS_URL, data={"data": query}).json()
        # Overpass reports a timeout or a memory limit as a remark next to an incomplete answer.
        if "remark" in body:
            raise RoadwidthError(f"Overpass gave an incomplete answer: {body['remark']}")
        partial = cache_file.with_suffix(".partial")
        partial.write_text(json.dumps(body))
        partial.replace(cache_file)
    document = json.loads(cache_file.read_text())
    source = {
        "provider": "OpenStreetMap",
        "service": OVERPASS_URL,
        "snapshot": document.get("osm3s", {}).get("timestamp_osm_base"),
        "license": OSM_LICENSE,
    }
    return parse_overpass(document, include_service), source


def load_local(path: Path, bounds, include_service: bool) -> tuple[list[Road], dict]:
    """Any vector file GDAL can read. Optional fields use OSM names: highway, name, access, surface, bridge, ...

    Lines meet at grade where they share a vertex, or where one line ends on another. Other crossings stay
    unsplit, because the file does not say if one road goes over the other.
    """
    layer = {"layer": "lines"} if path.name.endswith((".osm", ".osm.pbf")) else {}
    header = geopandas.read_file(path, rows=1, **layer)
    if header.crs is None:
        raise RoadwidthError(f"{path} has no coordinate reference system.")
    area = geopandas.GeoSeries([box(*bounds)], crs=4326)
    frame = geopandas.read_file(path, bbox=area, **layer)
    id_field = next((name for name in ("osm_id", "source_id", "id") if name in frame.columns), None)
    frame = frame.to_crs(4326)

    records = []
    for index, row in frame.iterrows():
        tags = {key: str(value) for key, value in row.items() if key != "geometry" and isinstance(value, (str, int, float))}
        # GDAL's OSM driver packs the less common tags into one text field.
        tags |= dict(re.findall(r'"([^"]+)"=>"([^"]*)"', tags.get("other_tags", "")))
        if "highway" in frame.columns and not isinstance(row["highway"], str):
            continue  # an OSM line that is not a road
        if row.geometry is None or row.geometry.is_empty:
            continue
        parts = [part for part in getattr(row.geometry, "geoms", [row.geometry]) if part.geom_type == "LineString"]
        for number, part in enumerate(parts):
            source_id = f"f{tags[id_field]}" if id_field else f"f{index}"
            source_id += f".{number}" if len(parts) > 1 else ""
            records.append((source_id, tags, [point[:2] for point in part.coords]))
    if any(count > 1 for count in Counter(source_id for source_id, _, _ in records).values()):
        records = [(f"{source_id}.r{number}", tags, coords) for number, (source_id, tags, coords) in enumerate(records)]

    _insert_line_ends(records)
    roads = [
        _road(source_id, tags, tags.get("highway", "unknown"), coords, [_vertex_key(p) for p in coords], include_service)
        for source_id, tags, coords in records
    ]
    return roads, {"provider": "local file", "path": str(path), "license": "as supplied by the user"}


def _vertex_key(point) -> tuple:
    """1e-7 degrees is about 1 cm: the same vertex after a change of coordinate system."""
    return round(point[0] * 1e7), round(point[1] * 1e7)


def _insert_line_ends(records) -> None:
    """Give a line a vertex where another line ends on it, so that a T-junction shares a vertex."""
    tolerance = 5e-7  # degrees, about 5 cm
    shapes = [LineString(coords) for _, _, coords in records]
    tree = STRtree(shapes)
    ends = sorted({coords[i] for _, _, coords in records for i in (0, -1)})
    additions: dict[int, list] = {}
    for end in ends:
        for index in tree.query(Point(end).buffer(tolerance)):
            coords = records[index][2]
            if shapes[index].distance(Point(end)) <= tolerance and end not in coords:
                additions.setdefault(int(index), []).append((shapes[index].project(Point(end)), end))
    for index, points in additions.items():
        source_id, tags, coords = records[index]
        measured = [(shapes[index].project(Point(point)), point) for point in coords]
        if coords[0] == coords[-1]:
            measured[-1] = (shapes[index].length, coords[-1])
        merged = [point for _, point in sorted(measured + points, key=lambda item: item[0])]
        records[index] = (source_id, tags, merged)
