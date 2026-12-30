"""The sidewalk simulation behind /sidewalk-sim: runs the command of packages/sidewalk-sim and keeps its answers.

The command is one process that reads a question as JSON on each line and writes an answer on each line. It stays open, because
its start takes some seconds. It calculates one question at a time, so that the rest of the website stays fast.
"""

from __future__ import annotations

import json
import logging
import subprocess
import threading
from collections import OrderedDict

log = logging.getLogger(__name__)

SECONDS = 40  # for one question. Cloudflare gives up after 100, and one question can wait for another
WAITING = 12  # questions at the same time, the one that is calculated included. The page asks up to four for one visitor
KEPT = 200  # answers of about 100 kB
FIXED = ("runs", "seed", "years")  # settings that only make the calculation longer or the answers different
# What the page asks when it opens: its START, for the four plans, and today's pace.
FUND = {"neighborhood_fund": 300000, "policy": "homes_per_dollar"}
FIRST_QUESTIONS = ({**FUND, "plan": "paint_first"}, {}) + tuple({**FUND, "plan": plan} for plan in ("sidewalks", "paint", "split"))


class Unavailable(Exception):
    """There is no answer now. The message is for the visitor."""


class Simulation:
    def __init__(self, command: str) -> None:
        self._command = command
        self._process: subprocess.Popen | None = None
        self._one_at_a_time = threading.Lock()
        self._places = threading.BoundedSemaphore(WAITING)
        self._answers: OrderedDict[str, bytes] = OrderedDict()
        self._files: dict[str, bytes] = {}

    def file(self, name: str) -> bytes:
        """The "knobs" or the "map" as JSON. They change only with a new version of the command."""
        if name not in self._files:
            self._files[name] = subprocess.run([self._command, f"--{name}"], stdout=subprocess.PIPE, check=True, timeout=SECONDS).stdout
        return self._files[name]

    def answer(self, settings: object) -> bytes:
        """The answer as JSON. Wrong settings are a ValueError with a message for the visitor."""
        if not isinstance(settings, dict) or not all(value is None or type(value) in (str, int, float) for value in settings.values()):
            raise ValueError("The settings must be names with a number or a word.")
        if fixed := sorted(set(settings) & set(FIXED)):
            raise ValueError(f"This website does not change {', '.join(fixed)}.")
        # Also a ValueError: infinity, and text that is not valid Unicode. Both would stop the command.
        question = json.dumps(settings, sort_keys=True, ensure_ascii=False, allow_nan=False)
        question.encode()
        if question in self._answers:
            return self._answers[question]
        if not self._places.acquire(blocking=False):
            raise Unavailable("Many people are using the simulation right now. Try again in a minute.")
        try:
            with self._one_at_a_time:
                if question not in self._answers:
                    answer = self._ask(question)
                    if error := json.loads(answer).get("error"):
                        raise ValueError(error)
                    self._answers[question] = answer
                    if len(self._answers) > KEPT:
                        self._answers.popitem(last=False)
                return self._answers[question]
        finally:
            self._places.release()

    def _ask(self, question: str) -> bytes:
        if self._process is None or self._process.poll() is not None:
            self._process = subprocess.Popen([self._command], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        process = self._process
        too_long = threading.Event()

        def stop() -> None:
            too_long.set()
            process.kill()

        timer = threading.Timer(SECONDS, stop)
        timer.start()
        try:
            process.stdin.write(question.encode() + b"\n")
            process.stdin.flush()
            answer = process.stdout.readline()
        except BrokenPipeError:
            answer = b""
        finally:
            timer.cancel()
        if answer.endswith(b"\n"):
            return answer
        process.kill()
        process.wait()
        self._process = None
        if too_long.is_set():
            log.warning("no answer in %s seconds: %s", SECONDS, question)
            raise Unavailable("These settings make too much work to calculate here. Try a smaller budget for the city.")
        log.error("the simulation stopped at: %s", question)
        raise Unavailable("The simulation does not answer right now.")

    def warm_up(self) -> None:
        """Calculates what the page asks when it opens, so that the first visitor does not wait for it."""
        try:
            for name in ("knobs", "map"):
                self.file(name)
            for settings in FIRST_QUESTIONS:
                self.answer(settings)
        except Exception:
            log.exception("the simulation did not start well")
        else:
            log.info("the simulation is ready")
