import pytest

from dement_street_traffic.scene import TIMES, VIEWS, WEATHER, Scene, first_scene, scene_page


def test_the_choices_are_put_in_the_page():
    """Fails when index.html no longer has the places that scene.py changes. The build does not draw it: that needs Chromium."""
    page = scene_page(Scene("rain", "night", 7, "2026-12-21"))
    assert "TRY['rain']" in page and "time='night'" in page and "SEED=7;" in page and "2026-12-21T18:00Z" in page
    assert "getWeather();setInterval" not in page and "googleapis" not in page
    assert page.index("fetch=()=>") < page.index("fetch(")  # the network is off before the page can use it


def test_the_ideas_use_drawings_that_are_in_the_page():
    walkway, one_way = (scene_page(Scene("clear", "day", 1, "2026-12-21"), VIEWS[name]) for name in ("walkway", "one-way"))
    assert "function build(on)" in walkway and "build(true)" in walkway
    assert one_way.count('<svg class="cut"') == 2 and 'd="M-15-78' in one_way and 'd="M-70-50' in one_way


def test_all_weather_names_are_in_the_drawing():
    names = scene_page(Scene("clear", "day", 1, "2026-12-21")).split("const TRY={")[1].split("};")[0]
    assert all(f"{name}:[" in names for name in WEATHER)


@pytest.mark.parametrize("wrong", [("hail", "day", 1), ("rain", "noon", 1), ("rain", "day", 0)])
def test_other_choices_are_refused(wrong):
    with pytest.raises(ValueError):
        Scene(*wrong, "2026-12-21")


def test_posts_start_with_different_scenes():
    scenes = [first_scene("2026-12-21", name) for name in ("speeding", "dogs", "holiday", "busiest-day")]
    assert scenes == [first_scene("2026-12-21", name) for name in ("speeding", "dogs", "holiday", "busiest-day")]
    assert len(set(scenes)) == 4 and {scene.time for scene in scenes} <= set(TIMES)
