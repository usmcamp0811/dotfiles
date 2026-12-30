"""The back-and-forth order of the segments. It is an order for image processing, not a driving route."""

import math
from collections import defaultdict

BAND_M = 120.0  # about one city block
ALIGNED_DEG = 30.0
STRAIGHT_ON_DEG = 45.0


def dominant_axis(links) -> float:
    """Length-weighted main direction of the roads, in degrees from the x axis, 0 to 180.

    Angles count four times, so that the two directions of a grid support each other. The longer of the two wins.
    """
    pieces = [
        (math.atan2(y1 - y0, x1 - x0), math.hypot(x1 - x0, y1 - y0))
        for link in links
        for (x0, y0), (x1, y1) in zip(link.line.coords, link.line.coords[1:])
    ]
    s = sum(length * math.sin(4 * angle) for angle, length in pieces)
    c = sum(length * math.cos(4 * angle) for angle, length in pieces)
    grid = math.atan2(s, c) / 4
    balance = sum(length * math.cos(2 * (angle - grid)) for angle, length in pieces)
    return math.degrees(grid if balance >= 0 else grid + math.pi / 2) % 180


def _heading(link, at_start: bool) -> float:
    """Direction in which the link leaves the node at one of its ends."""
    coords = link.line.coords if at_start else link.line.coords[::-1]
    return math.atan2(coords[1][1] - coords[0][1], coords[1][0] - coords[0][0])


def make_chains(links) -> list[list]:
    """Join links of one street that continue almost straight. Each chain is a list of (link, direction)."""
    ends = defaultdict(list)
    for index, link in enumerate(links):
        street = link.road.name or link.road.source_id
        for node, at_start in ((link.start_node, True), (link.end_node, False)):
            if node is not None:
                ends[node, street].append((index, at_start))
    partner = {}
    for members in ends.values():
        if len(members) != 2 or members[0][0] == members[1][0]:
            continue  # a branch, a dead end or a loop
        a, b = members
        turn = abs(math.remainder(_heading(links[a[0]], a[1]) - _heading(links[b[0]], b[1]) + math.pi, 2 * math.pi))
        if math.degrees(turn) < STRAIGHT_ON_DEG:
            partner[a], partner[b] = b, a

    chains, done = [], set()
    # Start at the open ends; what is left after that are closed rings.
    starts = [(i, True) for i in range(len(links)) if (i, True) not in partner]
    starts += [(i, False) for i in range(len(links)) if (i, False) not in partner]
    starts += [(i, True) for i in range(len(links))]
    for entry in starts:
        chain = []
        while entry is not None and entry[0] not in done:
            index, at_start = entry
            done.add(index)
            chain.append((links[index], 1 if at_start else -1))
            entry = partner.get((index, not at_start))
        if chain:
            chains.append(chain)
    return chains


def order_segments(links, segments, sweep: str) -> tuple[list, float]:
    axis = {"ew": 0.0, "ns": 90.0}.get(sweep)
    if axis is None:
        axis = dominant_axis(links)
    ux, uy = math.cos(math.radians(axis)), math.sin(math.radians(axis))

    of_link = defaultdict(list)
    for segment in segments:
        of_link[segment.link.link_id].append(segment)

    passes = ([], [], [])  # along the axis, across it, everything else
    for chain in make_chains(links):
        first, first_direction = chain[0]
        last, last_direction = chain[-1]
        x0, y0 = first.line.coords[0 if first_direction == 1 else -1]
        x1, y1 = last.line.coords[-1 if last_direction == 1 else 0]
        u0, u1 = x0 * ux + y0 * uy, x1 * ux + y1 * uy
        v0, v1 = -x0 * uy + y0 * ux, -x1 * uy + y1 * ux
        angle = math.degrees(math.atan2(abs(v1 - v0), abs(u1 - u0))) if (x0, y0) != (x1, y1) else 45.0
        number = 0 if angle <= ALIGNED_DEG else 1 if angle >= 90 - ALIGNED_DEG else 2
        # `along` is the direction of travel of this pass, `across` selects the band.
        along, across = ((v0, v1), (u0, u1)) if number == 1 else ((u0, u1), (v0, v1))
        passes[number].append((sum(across) / 2, along, min(link.link_id for link, _ in chain), chain))

    ordered = []
    for chains in passes:
        if not chains:
            continue
        origin = min(position for position, *_ in chains)
        bands = defaultdict(list)
        for position, *rest in chains:
            bands[int((position - origin) // BAND_M)].append(rest)
        for turn, band in enumerate(sorted(bands)):
            forward = 1 if turn % 2 == 0 else -1
            for along, _, chain in sorted(bands[band], key=lambda c: (forward * sum(c[0]), c[1])):
                if (along[1] - along[0]) * forward < 0:
                    chain = [(link, -direction) for link, direction in reversed(chain)]
                for link, direction in chain:
                    for segment in of_link[link.link_id][::direction]:
                        segment.sweep_rank, segment.sweep_direction = len(ordered), direction
                        ordered.append(segment)

    if len(ordered) != len(segments) or len({s.segment_id for s in ordered}) != len(segments):
        raise AssertionError(f"The sweep has {len(ordered)} segments, but {len(segments)} are planned.")
    return ordered, axis
