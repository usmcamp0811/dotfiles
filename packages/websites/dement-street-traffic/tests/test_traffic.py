from datetime import UTC, datetime, timedelta
from zoneinfo import ZoneInfo

from dement_street_traffic.traffic import Event, summarize, today_so_far, without_riders

TZ = ZoneInfo("America/Chicago")
NOON = datetime(2026, 12, 1, 12, 0, tzinfo=TZ)


def event(event_id, label, start=0, seconds=5, direction="northbound", mph=None, base=NOON, side=None):
    # Add in UTC: local arithmetic loses which 1 AM is meant when the clock is set back.
    begin = base.astimezone(UTC) + timedelta(seconds=start)
    end = begin + timedelta(seconds=seconds)
    return Event(event_id, label, begin.astimezone(TZ), end.astimezone(TZ), direction, mph, side)


def test_counts_by_hour_and_speed_by_direction():
    data = summarize(
        [
            event("a", "car", mph=24.9),
            event("b", "car", 10, mph=31.2),
            event("c", "car", 20, direction="southbound", mph=31.9),
            event("d", "car", 3600),
            event("e", "dog"),
        ]
    )
    [day] = data["days"]
    assert day["date"] == "2026-12-01"
    assert (day["car"][12], day["car"][13], day["dog"]) == (3, 1, 1)
    assert day["speed"] == {"northbound": {"24": 1, "31": 1}, "southbound": {"31": 1}}
    # Only cars over the limit, fastest first.
    assert [c["event_id"] for c in data["fastest"]] == ["c", "b"]


def test_rider_counts_once_as_a_bicycle():
    kept = without_riders(
        [
            event("bike", "bicycle", 1),
            event("rider", "person", 0),
            event("walker-other-way", "person", 1, direction="southbound"),
            event("second-person", "person", 4),
        ]
    )
    assert {e.event_id for e in kept} == {"bike", "walker-other-way", "second-person"}


def test_groups_counted_by_hand_are_not_matched_to_riders():
    by_hand = [event(f"by-hand-{i}", label, direction=None) for i, label in enumerate(["bicycle", "bicycle", "person"])]
    [day] = summarize([*by_hand, event("walker", "person", 2)])["days"]
    assert (sum(day["bicycle"]), sum(day["person"])) == (2, 2)


def test_gap_groups_and_shared_moments():
    hour = 3600
    data = summarize(
        [
            event("p0", "person", 0, 10),
            event("c0", "car", 3, mph=40),
            event("p1", "person", hour, 10),
            event("c1", "car", hour + 18),  # 8 s after the person left
            event("p2", "person", 2 * hour, 10),
            event("c2", "car", 2 * hour - 35),  # left 30 s before the person came
            event("p3", "person", 3 * hour, 10),
            event("c3", "car", 3 * hour + 200),
            event("p4", "bicycle", 4 * hour, 10),
        ]
    )
    [day] = data["days"]
    assert day["gap"] == [1, 1, 1, 1, 1]
    assert day["together"][12] == 1 and sum(day["together"]) == 1
    assert data["shared"] == [{"date": "2026-12-01", "hour": 12, "who": "person", "mph": 40}]


def test_side_of_the_road_and_the_lane_of_the_car():
    hour = 3600
    data = summarize(
        [
            # Northbound cars use the far lane.
            event("p0", "person", 0, 10, side="far", direction="southbound"),
            event("c0", "car", 3),
            event("p1", "bicycle", hour, 10, side="near"),
            event("c1", "car", hour + 3),
            # Two cars: one of them is on the side of the person.
            event("p2", "person", 2 * hour, 10, side="near"),
            event("c2", "car", 2 * hour + 1),
            event("c3", "car", 2 * hour + 5, direction="southbound"),
            # No single side, no known side, or no car at the same moment: only the side counts.
            event("p3", "person", 3 * hour, 10, side="both"),
            event("c4", "car", 3 * hour + 3),
            event("p4", "person", 4 * hour, 10),
            event("c5", "car", 4 * hour + 3),
            event("p5", "person", 5 * hour, 10, side="far"),
            event("c6", "car", 5 * hour + 15),
            event("d", "dog", 6 * hour, side="far"),
        ]
    )
    [day] = data["days"]
    assert day["side"] == {"near": 2, "far": 2, "both": 1}
    assert day["lane"] == {"same": 2, "other": 1}
    assert sum(day["together"]) == 5


def test_parked_car_is_not_a_moving_car_near_a_person():
    data = summarize([event("parked", "car", 0, 7200), event("p", "person", 3600)])
    assert data["days"][0]["car"][12] == 1
    assert data["days"][0]["gap"] == [0, 0, 0, 0, 1]


def test_time_apart_is_real_time_across_a_clock_change():
    # 01:59:50 CDT and 01:00:10 CST on 2026-11-01 are 20 seconds apart.
    before = datetime(2026, 11, 1, 1, 59, 50, tzinfo=TZ)
    after = datetime(2026, 11, 1, 1, 0, 10, tzinfo=TZ, fold=1)
    data = summarize([event("p", "person", seconds=0, base=before), event("c", "car", seconds=0, base=after)])
    assert data["days"][0]["gap"] == [0, 0, 1, 0, 0]


def test_today():
    today = today_so_far([event("a", "car", mph=20), event("b", "car", 9, mph=30.04), event("c", "car", 20)], "d")
    assert (today["car"], today["timed"], today["speeding"]) == (3, 2, 1)
    assert today["latest"] == {"at": "2026-12-01T12:00", "direction": "northbound", "mph": 30.0}
    assert today_so_far([], "d")["latest"] is None
    assert summarize([])["days"] == []
