"""Progress of each phase: bars on a terminal, or a line with a timestamp every few seconds."""

import sys
import time
from collections import deque
from datetime import datetime

from rich.console import Console
from rich.progress import BarColumn, Progress, TaskProgressColumn, TextColumn, TimeElapsedColumn, TimeRemainingColumn

LOG_EVERY_S = 10
RATE_WINDOW_S = 30


def _duration(seconds: float) -> str:
    minutes, seconds = divmod(round(seconds), 60)
    return f"{minutes // 60}:{minutes % 60:02}:{seconds:02}"


class Phase:
    """Counts finished work. A phase without a total shows no percentage and no remaining time."""

    def __init__(self, display, name, total, unit, scale):
        self.display, self.name, self.total, self.unit, self.scale = display, name, total, unit, scale
        self.done = 0
        self.started = self.logged = time.monotonic()
        self.recent = deque([(self.started, 0)])
        self.task = display.bars.add_task(name, total=total, amount="", detail="") if display.bars else None
        if not display.bars:
            display.log(f"{name}: started")

    def _amount(self) -> str:
        total = f"/{self.total * self.scale:.0f}" if self.total else ""
        return f"{self.done * self.scale:.0f}{total} {self.unit}" if self.unit else ""

    def resume_from(self, done: int) -> None:
        """Work of an earlier run counts as done, but not for the speed."""
        self.done = done
        self.recent = deque([(time.monotonic(), done)])
        if self.display.bars:
            self.display.bars.reset(self.task, total=self.total, completed=done, amount=self._amount(), detail="")

    def advance(self, count=1, detail="") -> None:
        self.done += count
        now = time.monotonic()
        self.recent.append((now, self.done))
        while len(self.recent) > 2 and now - self.recent[0][0] > RATE_WINDOW_S:
            self.recent.popleft()
        elapsed = now - self.recent[0][0]
        rate = (self.done - self.recent[0][1]) / elapsed if elapsed > 1 else 0
        speed = f"{rate * self.scale:.1f} {self.unit}/s" if rate else ""
        if self.display.bars:
            self.display.bars.update(self.task, completed=self.done, amount=self._amount(), detail=f"{speed}  {detail}")
        elif now - self.logged >= LOG_EVERY_S:
            self.logged = now
            left = f"ETA {_duration((self.total - self.done) / rate)}" if rate and self.total else "ETA unknown"
            self.display.log(f"{self.name}: {self._amount()}, {speed or 'rate unknown'}, {left}. {detail}")

    def finish(self, detail="") -> None:
        if self.display.bars:
            self.display.bars.update(self.task, total=self.done or 1, completed=self.done or 1, amount=self._amount(), detail=detail)
        else:
            self.display.log(f"{self.name}: done in {_duration(time.monotonic() - self.started)}. {self._amount()} {detail}")


class Display:
    def __init__(self, interactive: bool):
        self.console = Console(stderr=True)
        self.bars = None
        if interactive and self.console.is_terminal:
            self.bars = Progress(
                TextColumn("{task.description:<16}"),
                BarColumn(20),
                TaskProgressColumn(),
                TextColumn("{task.fields[amount]}"),
                TimeElapsedColumn(),
                TextColumn("ETA"),
                TimeRemainingColumn(),
                TextColumn("{task.fields[detail]}", markup=False),
                console=self.console,
                speed_estimate_period=RATE_WINDOW_S,
            )

    def __enter__(self):
        if self.bars:
            self.bars.start()
        return self

    def __exit__(self, *_):
        if self.bars:
            self.bars.stop()

    def log(self, message: str) -> None:
        if self.bars:
            self.console.print(message, markup=False, highlight=False)
        else:
            print(f"{datetime.now():%Y-%m-%d %H:%M:%S} {message.strip()}", file=sys.stderr, flush=True)

    def phase(self, name: str, total=None, unit="", scale=1.0) -> Phase:
        return Phase(self, name, total, unit, scale)
