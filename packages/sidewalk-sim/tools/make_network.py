"""Makes data/network.json: the blocks, sidewalks, homes and destinations of Five Points and the Mill District.

    python3 make_network.py INPUT_DIRECTORY ISLANDS.webp SHOPS.webp > ../data/network.json

README.md, "The map data", says how to get the input. The sidewalks are read from two posters of dementstreet.com, which were
drawn from the city's 2019 map. This is a stand-in until the sidewalk layer of the city can be used. Needs numpy and Pillow.
"""

import json
import math
import sys
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np
from PIL import Image

# A flat map in feet around Dement Street.
ORIGIN = (-86.5775, 34.743)
FEET_Y = 364_320  # per degree of latitude
FEET_X = FEET_Y * math.cos(math.radians(34.743))

# The posters: feet per pixel, the pixel of ORIGIN, and a small rotation. Found by matching the streets of OpenStreetMap to the drawn ones.
SCALE, ROTATION = 1.93, 0.0052
# Name -> (x, y of ORIGIN; first and last row of the map; boxes with text that hide the map)
MAPS = {
    "islands": (1227.7, 1262.3, 474, 2280, [(48, 520, 850, 825), (930, 525, 1245, 652), (1390, 930, 1930, 1165), (1205, 1335, 1758, 2012)]),
    "shops": (1227.7, 1230.3, 536, 2210, [(48, 584, 835, 1075), (1580, 1277, 2355, 1812)]),
}
YELLOW, WHITE = (255, 210, 59), (255, 255, 255)
STREETS = ("residential", "tertiary", "secondary", "unclassified")

# Sidewalks built after the map of 2019: street, west and east end (longitude). Contract 71-23-SW01, built around January 2024.
BUILT_LATER = [("Stevens Avenue Northeast", -86.5755, -86.5640)]

DAILY = {
    "restaurant", "casual_eatery", "coffee_shop", "cafe", "bar", "brewery", "fast_food_restaurant", "food_and_beverage_store",
    "convenience_store", "discount_store", "pharmacy_and_drug_store", "smoothie_juice_bar", "non_alcoholic_beverage_venue",
}  # fmt: skip


# The city's score gives points for these within a quarter of a mile.
NEAR = {
    "school": {"elementary_school", "middle_school", "high_school", "preschool"},
    "health": {"health_care", "medical_service", "primary_care_or_general_clinic", "urgent_care_clinic", "specialized_medical_facility"},
    "park": {"park"},
}  # fmt: skip
QUARTER_MILE = 1320


def feet(lon, lat):
    return ((lon - ORIGIN[0]) * FEET_X, (lat - ORIGIN[1]) * FEET_Y)


def degrees(x, y):
    return [round(x / FEET_X + ORIGIN[0], 6), round(y / FEET_Y + ORIGIN[1], 6)]


def length(line):
    return sum(math.dist(a, b) for a, b in zip(line, line[1:]))


def along(line, at):
    """The point at this distance, and the direction there."""
    for a, b in zip(line, line[1:]):
        step = math.dist(a, b)
        if at <= step and step > 0:
            ux, uy = (b[0] - a[0]) / step, (b[1] - a[1]) / step
            return (a[0] + ux * at, a[1] + uy * at), (ux, uy)
        at -= step
    return line[-1], (0.0, 0.0)


def nearest(line, p):
    """Distance from p to the line, and the side: +1 is left of the direction of the line."""
    best = (math.inf, 0)
    for a, b in zip(line, line[1:]):
        dx, dy = b[0] - a[0], b[1] - a[1]
        t = max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / ((dx * dx + dy * dy) or 1)))
        d = math.dist(p, (a[0] + t * dx, a[1] + t * dy))
        best = min(best, (d, 1 if dx * (p[1] - a[1]) - dy * (p[0] - a[0]) > 0 else -1))
    return best


def blocks(osm):
    """The streets, cut at each intersection."""
    nodes = {e["id"]: e for e in osm["elements"] if e["type"] == "node"}
    ways = [e for e in osm["elements"] if e["type"] == "way" and e.get("tags", {}).get("highway") in STREETS and "name" in e["tags"]]
    uses = Counter(n for way in ways for n in way["nodes"]) + Counter(n for way in ways for n in (way["nodes"][0], way["nodes"][-1]))
    parts = []
    for way in ways:
        part = [way["nodes"][0]]
        for n in way["nodes"][1:]:
            part.append(n)
            if uses[n] > 1:
                parts.append((way["tags"]["name"], part))
                part = [n]
    # A way can end between two intersections: join the parts on both sides.
    while True:
        ends = defaultdict(list)
        for i, (_, part) in enumerate(parts):
            ends[part[0]].append(i)
            ends[part[-1]].append(i)
        joint = next((n for n, at in ends.items() if len(at) == 2 and at[0] != at[1] and parts[at[0]][0] == parts[at[1]][0]), None)
        if joint is None:
            break
        i, j = ends[joint]
        first = parts[i][1] if parts[i][1][-1] == joint else parts[i][1][::-1]
        second = parts[j][1] if parts[j][1][0] == joint else parts[j][1][::-1]
        parts = [p for k, p in enumerate(parts) if k not in (i, j)] + [(parts[i][0], first + second[1:])]
    return [(name, part[0], part[-1], [feet(nodes[n]["lon"], nodes[n]["lat"]) for n in part]) for name, part in parts]


class Poster:
    def __init__(self, path, x0, y0, top, bottom, boxes):
        picture = np.asarray(Image.open(path).convert("RGB")).astype(int)
        self.yellow = np.abs(picture - YELLOW).max(2) < 60
        self.hidden = np.abs(picture - WHITE).max(2) < 12
        for left, up, right, down in boxes:
            self.hidden[up:down, left:right] = True
            self.yellow[up:down, left:right] = False
        self.x0, self.y0, self.top, self.bottom = x0, y0, top, bottom

    def sidewalk(self, point, normal):
        """True or False, or None where the map is hidden. The sidewalk is drawn 25 to 60 feet from the middle of the street."""
        c, s = math.cos(ROTATION), math.sin(ROTATION)
        hidden = seen = 0
        for offset in range(24, 62, 2):
            x, y = point[0] + normal[0] * offset, point[1] + normal[1] * offset
            column, row = round(self.x0 + (x * c - y * s) / SCALE), round(self.y0 - (x * s + y * c) / SCALE)
            if not (0 <= column < self.yellow.shape[1] and self.top <= row < self.bottom):
                return None
            if self.yellow[row, column]:
                return True
            hidden += self.hidden[row, column]
            seen += 1
        return None if hidden > seen / 3 else False


def coverage(line, side, posters):
    """The share of the block with a sidewalk on this side, and the share that a map shows. The corners are left out."""
    total, found, known = length(line), 0, 0
    margin = min(45, total / 4)
    places = np.arange(margin, total - margin, 4)
    for at in places:
        point, (ux, uy) = along(line, at)
        answers = [poster.sidewalk(point, (-uy * side, ux * side)) for poster in posters]
        if any(a is not None for a in answers):
            known += 1
            found += any(answers)
    share = found / known if known else None
    # Less than a tenth is the end of a sidewalk on a cross street.
    return (0.0 if share is not None and share < 0.1 else share), known / max(1, len(places))


def polygon_area_and_middle(ring):
    area = cx = cy = 0
    for (x1, y1), (x2, y2) in zip(ring, ring[1:]):
        cross = x1 * y2 - x2 * y1
        area, cx, cy = area + cross, cx + (x1 + x2) * cross, cy + (y1 + y2) * cross
    return abs(area / 2), ((cx / (3 * area), cy / (3 * area)) if area else ring[0])


def main():
    source = Path(sys.argv[1])
    osm = json.loads((source / "osm.json").read_text())
    posters = [Poster(path, *MAPS[name]) for name, path in zip(MAPS, sys.argv[2:4])]
    west, east = (0 - 1227.7) * SCALE + 60, (2399 - 1227.7) * SCALE - 60
    south, north = (1262.3 - 2280) * SCALE + 60, (1262.3 - 474) * SCALE - 60

    kept = []
    for name, start, end, line in blocks(osm):
        (x, y), _ = along(line, length(line) / 2)
        if west < x < east and south < y < north and length(line) > 60:
            kept.append((name, start, end, line))
    numbers = {n: i + 1 for i, n in enumerate(sorted({n for _, a, b, _ in kept for n in (a, b)}))}

    out = []
    for name, start, end, line in kept:
        sides = {}
        for key, side in (("left", 1), ("right", -1)):
            share, known = coverage(line, side, posters)
            sides[key] = {"share": None if share is None else round(share, 2), "seen": round(known, 2)}
        (x, _), _ = along(line, length(line) / 2)
        for street, a, b in BUILT_LATER:
            if name == street and a <= degrees(x, 0)[0] <= b:
                sides = {key: {"share": 1.0, "seen": 1.0, "source": "contract 71-23-SW01"} for key in sides}
        out.append({"street": name, "from": numbers[start], "to": numbers[end], "length_ft": round(length(line)), **sides,
                    "homes_left": 0, "homes_right": 0, "destinations": 0, "line": [degrees(*p) for p in line]})  # fmt: skip

    def closest(p, limit):
        distance, side, i = min((*nearest(line, p), i) for i, (_, _, _, line) in enumerate(kept))
        return (i, side) if distance <= limit else (None, None)

    places = [p for p in json.loads((source / "plc.json").read_text()) if p["confidence"] > 0.6 and p["st"] != "permanently_closed"]
    for block, (_, _, _, line) in zip(out, kept):
        block["near"] = [
            kind for kind, categories in NEAR.items()
            if any(p["cat"] in categories and nearest(line, feet(p["lon"], p["lat"]))[0] < QUARTER_MILE for p in places)
        ]  # fmt: skip

    destinations = []
    for place in places:
        if place["cat"] in DAILY:
            p = feet(place["lon"], place["lat"])
            i, _ = closest(p, 250)
            if i is not None:
                out[i]["destinations"] += 1
                destinations.append((p, place["name"], place["cat"], i + 1))

    homes = []
    for building in json.loads((source / "bld.json").read_text()):
        shape = json.loads(building["g"]) if isinstance(building["g"], str) else building["g"]
        ring = shape["coordinates"][0] if shape["type"] == "Polygon" else shape["coordinates"][0][0]
        area, middle = polygon_area_and_middle([feet(*p[:2]) for p in ring])
        if not 650 <= area <= 4500 or building["subtype"] not in (None, "residential") or building["class"] in ("garage", "apartments"):
            continue
        if any(math.dist(middle, p) < 45 for p, *_ in destinations):
            continue
        i, side = closest(middle, 130)
        if i is not None:
            out[i]["homes_left" if side == 1 else "homes_right"] += 1
            homes.append([*degrees(*middle), i + 1])

    json.dump(
        {
            "about": "Blocks of Five Points and the Mill District, Huntsville, Alabama. Made by tools/make_network.py, see README.md.",
            "credit": "Streets © OpenStreetMap contributors (ODbL). Buildings and places: Overture Maps Foundation 2026-12-16. Sidewalks: City of Huntsville map of 2019, read from the posters of dementstreet.com, and contract 71-23-SW01.",
            "blocks": out,
            "homes": homes,
            "destinations": [[*degrees(*p), name, kind, block] for p, name, kind, block in destinations],
        },
        sys.stdout,
        ensure_ascii=False,
        separators=(",", ":"),
    )


if __name__ == "__main__":
    main()
