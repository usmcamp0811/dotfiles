from io import BytesIO

import pytest
from PIL import Image, ImageChops
from test_review import SCENE, WEBSITE, bucket, client  # noqa: F401  (fixtures)

from dement_street_traffic.page_pictures import PROFILES, WORDS, draw_cover
from dement_street_traffic.scene import COVER, Scene, profile_view, scene_page
from dement_street_traffic.scene import PROFILES as PEOPLE

SKY = Image.new("RGB", (COVER.width * COVER.scale, COVER.height * COVER.scale), "#ffd13b")


@pytest.mark.parametrize("words", [*WORDS, "One line", "A long sentence without a new line, that goes on two lines"])
def test_the_words_stay_in_the_part_that_facebook_shows(words):
    picture = Image.open(BytesIO(draw_cover(words, SKY)))
    left, top, right, bottom = ImageChops.difference(picture, SKY).getbbox()
    # On a computer 96 pixels go at the top, on a phone 360 at each side. The skyline starts at 440.
    assert left >= 360 and right <= 3280 - 360 and top >= 96 and bottom <= 440


def test_the_banner_can_have_no_words():
    assert not ImageChops.difference(Image.open(BytesIO(draw_cover(" ", SKY))), SKY).getbbox()


def test_words_that_do_not_fit_are_refused(client):  # noqa: F811
    answer = client.get("/facebook/cover.png", query_string={**SCENE, "words": "one\ntwo\nthree"})
    assert answer.status_code == 400 and "do not fit" in answer.text


def test_the_page_makes_the_pictures_and_stores_nothing(client, bucket):  # noqa: F811
    before = dict(bucket)
    assert "We walk in the road" in client.get("/facebook").text
    cover = client.get("/facebook/cover.png", query_string={**SCENE, "words": "Hello"})
    assert Image.open(BytesIO(cover.data)).size == (3280, 1440)
    for who in PROFILES:
        profile = client.get("/facebook/profile.png", query_string={**SCENE, "who": who})
        assert Image.open(BytesIO(profile.data)).size == (1200, 1200)
    assert client.get("/facebook/profile.png", query_string={**SCENE, "who": "');alert(1)"}).status_code == 400
    assert bucket == before


def test_the_website_cannot_open_it(client):  # noqa: F811
    assert client.get("/facebook", environ_base={"REMOTE_ADDR": WEBSITE}).status_code == 403


def test_the_drawing_has_everybody():
    assert set(PROFILES) == {*PEOPLE, "sign"}
    for who in PEOPLE:
        page = scene_page(Scene("clear", "day", 1, "2026-12-21"), profile_view(who))
        assert f"\n{who}:{{v:" in page and f"t:'{who}'" in page and "VIEW_" not in page
