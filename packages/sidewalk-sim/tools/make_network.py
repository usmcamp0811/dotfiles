"""Makes data/network.json: the blocks, sidewalks, homes and destinations of Five Points and the Mill District.

    python3 make_network.py INPUT_DIRECTORY > ../data/network.json

README.md, "The map data", says what the input is. Needs only Python.
"""

import json
import math
import sys
from collections import Counter, defaultdict
from pathlib import Path

# A flat map in feet around Dement Street.
ORIGIN = (-86.5775, 34.743)
FEET_Y = 364_320  # per degree of latitude
FEET_X = FEET_Y * math.cos(math.radians(34.743))

# The area of the posters of dementstreet.com, in feet from ORIGIN: west, east, south, north.
AREA = (-2309, 2201, -1904, 1461)
STREETS = ("residential", "tertiary", "secondary", "unclassified")

DAILY = {
    "restaurant", "casual_eatery", "coffee_shop", "cafe", "bar", "brewery", "fast_food_restaurant", "food_and_beverage_store",
    "convenience_store", "discount_store", "pharmacy_and_drug_store", "smoothie_juice_bar", "non_alcoholic_beverage_venue",
}  # fmt: skip


# In the Overture data, but not open here in December 2026. The last line: open places that are in the data twice.
NOT_HERE = {
    "1892 East Restaurant & Tavern", "Sazio", "Chop House", "Starfish", "The Curry Modern Indian", "Po Boy Factory", "Galen's Restaurant",
    "Emma's Tea Room", "Clementine's Catering", "D'Licous Dining & Smokehouse Grill Inc.", "The Green Lady Dab Bar", "Family Dollar", "Sonic",
    "Big Cove BBQ", "Straight to Ale",  # at another address
    "Star Market, Inc.", "Teds Andrew Jackson, Llc", "Continental Coffee",  # Star Super Market, Ted's Bar-B-Q, Olde Towne Coffee
}  # fmt: skip

# The city's score gives points for these within a quarter of a mile.
NEAR = {
    "school": {"elementary_school", "middle_school", "high_school", "preschool"},
    "health": {"health_care", "medical_service", "primary_care_or_general_clinic", "urgent_care_clinic", "specialized_medical_facility"},
    "park": {"park"},
}  # fmt: skip
QUARTER_MILE = 1320
ONE_CROSSING = 60  # feet
NEXT_TO = 130  # feet from the middle of a building to the middle of a street
BUILDING = 650  # square feet. Smaller ones are sheds.
HOUSE = 4500  # square feet. Larger ones are homes only with several addresses and no listed business.
FROM_WALL = 82  # feet from the wall of an apartment building to the middle of a street

# Large apartment buildings, with their number of apartments from apartments.com, December 2026. They are on the map, but they are not in
# `homes`: one building would move every percentage, and it would decide which streets come first.
APARTMENTS = {("401", "Pratt Avenue"): ("Stella at Five Points", 352), ("415", "Halsey Avenue"): ("The Lofts at Dallas Mill", 148)}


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


def nearest_point(line, p):
    best = (math.inf, None)
    for a, b in zip(line, line[1:]):
        dx, dy = b[0] - a[0], b[1] - a[1]
        t = max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / ((dx * dx + dy * dy) or 1)))
        point = (a[0] + t * dx, a[1] + t * dy)
        best = min(best, (math.dist(p, point), point))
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


def street_name(name):
    """ "Dement Street Northeast" and "Dement Street" are the same street."""
    return name.removesuffix(" Northeast").removesuffix(" Southeast").removesuffix(" Northwest").removesuffix(" North")


def position(line, p):
    """Distance from p to the line, how far along the line that is, and the side: +1 is left of its direction."""
    best, before = (math.inf, 0, 0), 0
    for a, b in zip(line, line[1:]):
        step = math.dist(a, b)
        if step == 0:
            continue
        dx, dy = b[0] - a[0], b[1] - a[1]
        t = max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / step**2))
        side = 1 if dx * (p[1] - a[1]) - dy * (p[0] - a[0]) > 0 else -1
        best = min(best, (math.dist(p, (a[0] + t * dx, a[1] + t * dy)), before + t * step, side))
        before += step
    return best


def sidewalks(streets, drawn):
    """For each block: the share of its left and its right side that has a sidewalk. The corners are left out."""
    cell = 5  # feet
    found = [{1: set(), -1: set()} for _ in streets]
    for feature in drawn["features"]:
        if "not drawn" in feature["properties"]["status"]:
            continue
        own = [i for i, (name, *_) in enumerate(streets) if street_name(name) == feature["properties"]["street"]]
        path = [feet(*p[:2]) for p in feature["geometry"]["coordinates"]]
        for at in range(0, int(length(path)), 2):
            p, _ = along(path, at)
            distance, where, side, i = min(((*position(streets[i][3], p), i) for i in own), default=(math.inf, 0, 0, 0))
            if distance < 70:
                found[i][side].add(int(where / cell))
    shares = []
    for (_, _, _, line), cells in zip(streets, found):
        total = length(line)
        margin = min(45, total / 4)
        needed = range(int(margin / cell) + 1, int((total - margin) / cell))
        shares.append([round(sum(c in cells[side] for c in needed) / max(1, len(needed)), 2) for side in (1, -1)])
    return shares


def polygon_area_and_middle(ring):
    area = cx = cy = 0
    for (x1, y1), (x2, y2) in zip(ring, ring[1:]):
        cross = x1 * y2 - x2 * y1
        area, cx, cy = area + cross, cx + (x1 + x2) * cross, cy + (y1 + y2) * cross
    return abs(area / 2), ((cx / (3 * area), cy / (3 * area)) if area else ring[0])


def inside(p, ring):
    x, y = p
    crossed = (x < x1 + (y - y1) / (y2 - y1) * (x2 - x1) for (x1, y1), (x2, y2) in zip(ring, ring[1:]) if (y1 > y) != (y2 > y))
    return sum(crossed) % 2 == 1


def crosses(a, b, box, ring):
    """Does the straight way from a to b touch this building?"""
    west, east, south, north = box
    if max(a[0], b[0]) < west or min(a[0], b[0]) > east or max(a[1], b[1]) < south or min(a[1], b[1]) > north:
        return False

    def left(p, q, r):
        return (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0]) > 0

    return any(left(a, p, q) != left(b, p, q) and left(a, b, p) != left(a, b, q) for p, q in zip(ring, ring[1:]))


def streets_around(points, own, streets, buildings, limit=NEXT_TO):
    """The blocks where a person who leaves this building can start to walk, the nearest first.

    1. Each street that runs past the lot: at most `limit` feet from one of the `points`, with no other building in between. The point is
       the middle of the building. A large apartment building has points along its walls.
       A home in the middle of a block has one. A home on a corner has two.
    2. When two of these streets meet, the building is on that corner. Then all blocks that meet there count: at most one street to cross.
    """
    next_to = []
    for i, (_, _, _, line) in enumerate(streets):
        (distance, point), start = min((nearest_point(line, p), p) for p in points)
        past = point not in (line[0], line[-1])  # else the street begins or ends before it gets here
        if distance <= limit and past and not any(crosses(start, point, box, ring) for box, ring in buildings if ring is not own):
            next_to.append((distance, i))
    found = [i for _, i in sorted(next_to)]
    names = defaultdict(set)
    for i in found:
        for corner in streets[i][1:3]:
            names[corner].add(streets[i][0])
    corners = {corner for corner, at in names.items() if len(at) > 1}
    return found + [i for i, (_, start, end, _) in enumerate(streets) if i not in found and (start in corners or end in corners)]


def main():
    source = Path(sys.argv[1])
    osm = json.loads((source / "osm.json").read_text())
    drawn = json.loads((source / "3-sidewalks-as-drawn-on-posters.geojson").read_text())
    west, east, south, north = AREA

    kept = []
    for name, start, end, line in blocks(osm):
        (x, y), _ = along(line, length(line) / 2)
        if west < x < east and south < y < north and length(line) > ONE_CROSSING:
            kept.append((name, start, end, line))
    # Ends of streets with less than one crossing between them are one corner: at a divided street, or at a traffic circle.
    corner = {n: at for _, start, end, line in kept for n, at in ((start, line[0]), (end, line[-1]))}
    same = {n: min(m for m in corner if math.dist(corner[n], corner[m]) < ONE_CROSSING) for n in corner}
    kept = [(name, same[start], same[end], line) for name, start, end, line in kept]
    numbers = {n: i + 1 for i, n in enumerate(sorted({n for _, a, b, _ in kept for n in (a, b)}))}

    out = []
    for (name, start, end, line), (left, right) in zip(kept, sidewalks(kept, drawn)):
        out.append({"street": name, "from": numbers[start], "to": numbers[end], "length_ft": round(length(line)), "left": left, "right": right,
                    "homes_left": 0, "homes_right": 0, "destinations": 0, "line": [degrees(*p) for p in line]})  # fmt: skip

    def closest(points, limit):
        distance, side, i = min((*nearest(line, p), i) for i, (_, _, _, line) in enumerate(kept) for p in points)
        return (i, side) if distance <= limit else (None, None)

    places = [p for p in json.loads((source / "plc.json").read_text()) if p["confidence"] > 0.6 and p["st"] != "permanently_closed"]
    for block, (_, _, _, line) in zip(out, kept):
        block["near"] = [
            kind for kind, categories in NEAR.items()
            if any(p["cat"] in categories and nearest(line, feet(p["lon"], p["lat"]))[0] < QUARTER_MILE for p in places)
        ]  # fmt: skip

    buildings, large = [], []
    for building in json.loads((source / "bld.json").read_text()):
        shape = json.loads(building["g"]) if isinstance(building["g"], str) else building["g"]
        ring = [feet(*p[:2]) for p in (shape["coordinates"][0] if shape["type"] == "Polygon" else shape["coordinates"][0][0])]
        area, middle = polygon_area_and_middle(ring)
        buildings.append((building, ring, area, middle))
        if area >= BUILDING:
            xs, ys = zip(*ring)
            large.append(((min(xs), max(xs), min(ys), max(ys)), ring))

    destinations, shops = [], []
    for place in places:
        if place["cat"] in DAILY:
            p = feet(place["lon"], place["lat"])
            i, _ = closest([p], 250)
            if i is not None:
                shops.append(p)
                if place["name"] in NOT_HERE:
                    continue
                own = min((ring for _, ring in large), key=lambda ring: 0 if inside(p, ring) else nearest(ring, p)[0])
                around = [i] + [k for k in streets_around([p], own, kept, large) if k != i]
                for k in around:
                    out[k]["destinations"] += 1
                destinations.append((p, place["name"], place["cat"], i + 1, [k + 1 for k in around]))

    addresses = [(feet(a["lon"], a["lat"]), (a["number"], street_name(a["street"]))) for a in json.loads((source / "addr.json").read_text())]
    homes, apartments = [], []
    for building, ring, area, middle in buildings:
        if area < BUILDING or building["subtype"] not in (None, "residential") or building["class"] == "garage":
            continue
        if building["class"] == "apartments":
            _, address = min((math.dist(middle, p), address) for p, address in addresses)
            walls = [along(ring, at)[0] for at in range(0, int(length(ring)), 10)]
            i, _ = closest(walls, FROM_WALL)
            if i is not None and address in APARTMENTS:
                name, count = APARTMENTS[address]
                around = [i] + [k for k in streets_around(walls, ring, kept, large, FROM_WALL) if k != i]
                apartments.append([*degrees(*middle), i + 1, [k + 1 for k in around], count, name])
            continue
        # Each address in a building is a home: row houses, townhomes and duplexes. In a building with a business, they can be shops.
        count = sum(inside(p, ring) for p, _ in addresses)
        if any(inside(feet(p["lon"], p["lat"]), ring) for p in places):
            count = 1
        if area > HOUSE and count < 2:
            continue
        if any(math.dist(middle, p) < 45 for p in shops):  # a shop, also when it is closed now
            continue
        count = max(1, count)
        i, side = closest([middle], NEXT_TO)
        if i is not None:
            out[i]["homes_left" if side == 1 else "homes_right"] += count
            around = [i] + [k for k in streets_around([middle], ring, kept, large) if k != i]
            homes.append([*degrees(*middle), i + 1, [k + 1 for k in around], count])

    json.dump(
        {
            "about": "Blocks of Five Points and the Mill District, Huntsville, Alabama. Made by tools/make_network.py, see README.md.",
            "credit": "Streets © OpenStreetMap contributors (ODbL). Buildings and places: Overture Maps Foundation 2026-12-16. Sidewalks: City of Huntsville map of July 2018 and OpenStreetMap, with corrections by a neighbor (December 2026).",
            "blocks": out,
            "homes": homes,
            "apartments": apartments,
            "destinations": [[*degrees(*p), name, kind, block, around] for p, name, kind, block, around in destinations],
        },
        sys.stdout,
        ensure_ascii=False,
        separators=(",", ":"),
    )


if __name__ == "__main__":
    main()
