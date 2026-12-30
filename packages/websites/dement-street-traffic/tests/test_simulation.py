import re
import sys
import threading

import pytest

from dement_street_traffic import simulation
from dement_street_traffic.simulation import FIRST_QUESTIONS, Simulation
from dement_street_traffic.sources import Sample
from dement_street_traffic.web import create_app

# Works like the command of packages/sidewalk-sim. It writes each question to a file, to count them.
COMMAND = """#!{python}
import json, sys, time
if sys.argv[1:]:
    print(json.dumps({{"file": sys.argv[1]}}))
    sys.exit()
for line in sys.stdin:
    open({questions!r}, "a").write(line)
    settings = json.loads(line)
    if settings.get("plan") == "stop":
        sys.exit(1)
    if settings.get("plan") == "slow":
        time.sleep(60)
    print(json.dumps({{"error": "plan must be good"}} if settings.get("plan") == "bad" else {{"asked": settings}}), flush=True)
"""


@pytest.fixture
def client(tmp_path):
    command = tmp_path / "sidewalk-sim"
    command.write_text(COMMAND.format(python=sys.executable, questions=str(tmp_path / "questions")))
    command.chmod(0o755)
    running = Simulation(str(command))
    client = create_app(Sample(), simulation=running).test_client()
    client.simulation = running
    client.questions = lambda: (tmp_path / "questions").read_text().splitlines()
    yield client
    if running._process:
        running._process.kill()


def ask(client, settings):
    answer = client.post("/sidewalk-sim", json=settings)
    return answer.status_code, answer.json


def test_the_same_question_is_calculated_once(client):
    assert ask(client, {"plan": "paint", "sides": 2}) == (200, {"asked": {"plan": "paint", "sides": 2}})
    assert ask(client, {"sides": 2, "plan": "paint"})[0] == 200
    assert len(client.questions()) == 1
    assert client.get("/sidewalk-sim/knobs").json == {"file": "--knobs"}
    assert client.get("/sidewalk-sim/map").json == {"file": "--map"}
    assert client.get("/sidewalk-sim/assumptions").status_code == 404


def test_wrong_settings_have_a_message_and_do_not_stop_the_simulation(client):
    assert ask(client, {"plan": "bad"}) == (400, {"error": "plan must be good"})
    for settings in ([1], {"plan": {"a": 1}}, {"sides": True}, {"runs": 2000}, {"budget": float("inf")}, {"plan": "\ud800"}):
        status, answer = ask(client, settings)
        assert status == 400 and answer["error"], settings
    assert client.post("/sidewalk-sim", data="no", content_type="application/json").status_code == 400
    assert client.post("/sidewalk-sim", json={"plan": "x" * 3000}).status_code == 413
    assert ask(client, {})[0] == 200
    assert len(client.questions()) == 2  # only "bad" and the last one


def test_it_starts_again_after_a_failure_or_a_question_that_takes_too_long(client, monkeypatch):
    assert ask(client, {"plan": "stop"})[0] == 503
    assert ask(client, {"plan": "paint"})[0] == 200
    monkeypatch.setattr(simulation, "SECONDS", 1)
    status, answer = ask(client, {"plan": "slow"})
    assert status == 503 and "too much work" in answer["error"]
    monkeypatch.undo()
    assert ask(client, {"plan": "split"})[0] == 200


def test_a_long_queue_is_refused(client):
    for _ in range(simulation.WAITING):
        client.simulation._places.acquire()
    status, answer = ask(client, {"plan": "paint"})
    assert status == 503 and "Many people" in answer["error"]


def test_the_page_opens_with_answers_that_are_ready(client):
    client.simulation.warm_up()
    assert len(client.questions()) == len(FIRST_QUESTIONS)
    page = client.get("/sidewalk-sim").text
    fund, plan, policy = re.search(r"const START=\{neighborhood_fund:(\d+),plan:'(\w+)',policy:'(\w+)'\}", page).groups()
    assert FIRST_QUESTIONS[0] == {"neighborhood_fund": int(fund), "plan": plan, "policy": policy}


def test_the_page_never_shows_sample_answers():
    client = create_app(Sample()).test_client()
    page = client.get("/sidewalk-sim").text
    assert "SAMPLES" not in page and "data-samples" not in page
    assert "This is a simulation, not a city plan." in page
    picture = re.search(r'property="og:image" content="https://dementstreet.com([^"]+)"', page)[1]
    assert client.get(picture).status_code == 200
    # A server without the simulation says so.
    for answer in (client.post("/sidewalk-sim", json={}), client.get("/sidewalk-sim/knobs")):
        assert answer.status_code == 503 and answer.json["error"]
