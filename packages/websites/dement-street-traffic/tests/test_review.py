import json
import re

import pytest
from test_findings import CHRISTMAS, STREET

from dement_street_traffic.cutout import NoCar
from dement_street_traffic.review import create_app

WEBSITE = "10.0.0.9"
SAME_ORIGIN = {"Origin": "http://localhost"}


def cut_out(picture):
    if picture == b"wide 2":
        raise NoCar
    return b"public " + picture


SCENE = {"weather": "rain", "time": "night", "people": "7"}


def take_picture(scene, view):
    # Another scene, another picture.
    street = STREET.resize((view.width * view.scale, view.height * view.scale))
    street.putpixel((0, street.height - 1), (len(scene.weather), len(scene.time), scene.people % 256))
    return street


class Memory(dict):
    """A bucket without S3."""

    def put(self, key, data):
        self[key] = data

    def delete(self, key):
        self.pop(key, None)


@pytest.fixture
def bucket():
    def car(mph):
        return json.dumps({"start_time": 1798122740.9, "end_time": 1798122743.9, "mph": mph}).encode()

    return Memory(
        {
            "1.5-ab/driveway.jpg": b"wide",
            "1.5-ab/driveway_ptz.jpg": b"close",
            "1.5-ab/event.json": car(41.26),
            "2.5-cd/driveway.jpg": b"wide 2",
            "2.5-cd/event.json": car(52),
            "3.5-ef/driveway.jpg": b"copy not finished",
        }
    )


@pytest.fixture
def client(bucket):
    return create_app(bucket, cut_out, take_picture, WEBSITE, lambda: CHRISTMAS).test_client()


def send(client, event_id, **form):
    return client.post(f"/review/{event_id}", data=form, headers=SAME_ORIGIN).status_code


def test_waiting_cars_are_listed_fastest_first(client):
    page = client.get("/").text
    assert page.index("52 mph") < page.index("41.3 mph")
    assert "Waiting (2)" in page and "3.5-ef" not in page


def test_nothing_is_public_until_it_is_published(client):
    assert client.get("/approved/").text == ""
    assert client.get("/approved/1.5-ab.jpg").status_code == 404
    assert send(client, "1.5-ab", action="publish", picture="driveway_ptz.jpg") == 303
    assert client.get("/approved/").text == '<a href="1.5-ab.jpg">1.5-ab.jpg</a>'
    assert client.get("/approved/1.5-ab.jpg").data == b"public close"
    assert send(client, "1.5-ab", action="undo") == 303
    assert client.get("/approved/").text == ""


def test_reject_removes_a_published_picture(client):
    send(client, "1.5-ab", action="publish", picture="driveway.jpg")
    send(client, "1.5-ab", action="reject")
    assert client.get("/approved/").text == ""
    assert "Rejected (1)" in client.get("/").text


def test_the_original_is_never_published(client, bucket):
    assert client.get("/preview/1.5-ab/driveway.jpg").data == b"public wide"
    send(client, "1.5-ab", action="publish", picture="driveway.jpg")
    assert bucket["1.5-ab/published.jpg"] == b"public wide"
    # Without a clear car there is nothing to publish.
    assert client.get("/preview/2.5-cd/driveway.jpg").status_code == 404
    assert send(client, "2.5-cd", action="publish", picture="driveway.jpg") == 400
    assert "2.5-cd/published.jpg" not in bucket


def test_only_existing_pictures_can_be_published(client):
    assert send(client, "2.5-cd", action="publish", picture="driveway_ptz.jpg") == 400
    assert send(client, "2.5-cd", action="publish", picture="event.json") == 400
    assert send(client, "unknown", action="reject") == 404


def test_another_site_cannot_press_the_buttons(client, bucket):
    for headers in ({}, {"Origin": "https://example.com"}):
        answer = client.post("/review/1.5-ab", data={"action": "reject"}, headers=headers)
        assert answer.status_code == 403
    assert "1.5-ab/rejected" not in bucket


def test_the_buttons_work_behind_https(client, bucket):
    headers = {"Host": "dement.lan.example.com", "Origin": "https://dement.lan.example.com"}
    answer = client.post("/review/1.5-ab", data={"action": "reject"}, headers=headers)
    assert answer.status_code == 303
    assert "1.5-ab/rejected" in bucket


def test_the_website_sees_only_published_pictures(client):
    send(client, "1.5-ab", action="publish", picture="driveway.jpg")

    def status(path):
        return client.get(path, environ_base={"REMOTE_ADDR": WEBSITE}).status_code

    assert status("/approved/") == status("/approved/1.5-ab.jpg") == 200
    assert status("/") == status("/picture/2.5-cd/driveway.jpg") == status("/preview/1.5-ab/driveway.jpg") == 403


def publish_finding(client, slug="speeding", digest=None):
    digest = digest or re.search(rf"/social/2026-12-21/{slug}/(\w+)\.png", client.get("/social").text)[1]
    return client.post(f"/social/2026-12-21/{slug}", data={"action": "publish", "digest": digest, **SCENE}, headers=SAME_ORIGIN).status_code


def test_a_finding_is_public_only_while_it_is_published(client, bucket):
    draft = re.search(r"/social/2026-12-21/speeding/\w+\.png", client.get("/social").text)[0]
    picture = client.get(draft, query_string=SCENE).data
    assert picture != client.get(draft, query_string={**SCENE, "time": "day"}).data
    assert client.get(draft, query_string={**SCENE, "weather": "'];alert(1)"}).status_code == 400
    assert client.get("/approved/").text == ""
    assert publish_finding(client) == 303
    name = re.fullmatch(r'<a href="(.+)">.+</a>', client.get("/approved/").text)[1]
    assert client.get(f"/approved/{name}").data == picture
    assert "Take off the website" in client.get("/social").text
    # It is not a car.
    assert "Waiting (2)" in client.get("/").text
    client.post("/social/2026-12-21/speeding", data={"action": "undo"}, headers=SAME_ORIGIN)
    assert client.get("/approved/").text == ""
    assert client.get(f"/approved/{name}").status_code == 404


def test_only_the_finding_that_was_shown_can_be_published(client):
    assert publish_finding(client, digest="0" * 64) == 409
    assert publish_finding(client, slug="unknown", digest="0" * 64) == 404
    assert client.get("/approved/").text == ""


def test_the_website_cannot_see_the_drafts(client):
    publish_finding(client)
    name = re.search(r'href="(.+?)"', client.get("/approved/").text)[1]
    visitor = {"environ_base": {"REMOTE_ADDR": WEBSITE}}
    assert client.get(f"/approved/{name}", **visitor).status_code == 200
    assert client.get("/social", **visitor).status_code == 403
