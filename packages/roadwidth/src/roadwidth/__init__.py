"""Measure pavement widths of all roads in a rectangle. README.md explains the method and its limits."""

__version__ = "0.1.0"

FOOT_M = 0.3048  # international foot
YARD_M = 0.9144


class RoadwidthError(Exception):
    """A problem the user can fix. The CLI prints the message without a traceback."""
