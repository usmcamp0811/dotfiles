"""Draws a finding as a square picture for social media.

The background is a picture from scene.py. The build adds the Overpass fonts. The words of the post are in the PNG file too, so a published finding is one file.
"""

from __future__ import annotations

from functools import lru_cache
from importlib import resources
from io import BytesIO

import segno
from PIL import Image, ImageDraw, ImageFont, ImageStat
from PIL.PngImagePlugin import PngInfo

from .findings import Finding

DARK, LIGHT = (29, 28, 34), (244, 241, 234)
SIZE, LEFT, RIGHT = 1200, 64, 1136
HEADLINE_WIDTH, HEADLINE_HEIGHT = 800, 262  # beside the QR code
RULE = 400
BARS_TOP, BARS_BOTTOM = 470, 610
PAINT = "#0b6b77"  # --paint of the website
WORDS = ("headline", "text", "source")


@lru_cache(maxsize=None)
def font(weight: str, size: int) -> ImageFont.FreeTypeFont:
    data = resources.files(__package__).joinpath("fonts", f"overpass-{weight}.otf").read_bytes()
    return ImageFont.truetype(BytesIO(data), size)


def wrap(text: str, face: ImageFont.FreeTypeFont, width: int) -> list[str]:
    lines = [""]
    for word in text.split():
        longer = f"{lines[-1]} {word}".strip()
        if lines[-1] and face.getlength(longer) > width:
            lines.append(word)
        else:
            lines[-1] = longer
    return lines


def text_colors(picture: Image.Image, bottom: int = 690) -> tuple[tuple, tuple]:
    """(for text, for bars that are not the highlight), to be readable on the sky of this picture, down to bottom."""
    sky = ImageStat.Stat(picture.crop((0, 0, picture.width, bottom))).mean
    brightness = 0.299 * sky[0] + 0.587 * sky[1] + 0.114 * sky[2]
    ink = DARK if brightness > 120 else LIGHT
    return ink, tuple(round(0.6 * back + 0.4 * front) for back, front in zip(sky, ink))


def draw_text(draw, ink, x: int, top: int, text: str, weight: str, size: int, width: int, spacing: float = 1.25) -> int:
    """Returns the bottom of the text."""
    face = font(weight, size)
    for line in wrap(text, face, width):
        draw.text((x, top + size), line, ink, face, anchor="ls")
        top += round(size * spacing)
    return top


def fitting_size(text: str, weight: str, sizes: range, width: int, height: float, spacing: float) -> int:
    for size in sizes:
        lines = wrap(text, font(weight, size), width)
        if len(lines) * size * spacing <= height and max(font(weight, size).getlength(line) for line in lines) <= width:
            return size
    raise ValueError(f"too long for the picture: {text}")


def draw_stats(draw, ink, stats) -> None:
    column = (RIGHT - LEFT + 36) // 3
    size = fitting_size(max((value for value, _ in stats), key=len), "heavy", range(104, 40, -4), column - 36, 130, 1)
    for i, (value, label) in enumerate(stats):
        x = LEFT + i * column
        draw.text((x, 505), value, ink, font("heavy", size), anchor="ls")
        draw_text(draw, ink, x, 526, label, "bold", 30, column - 36)


def draw_bars(draw, ink, quiet, bars, highlight: int | None) -> None:
    step = (RIGHT - LEFT) / len(bars)
    top = max(value for _, value in bars)
    for i, (label, value) in enumerate(bars):
        left, right = LEFT + i * step + step * 0.1, LEFT + (i + 1) * step - step * 0.1
        height = (BARS_BOTTOM - BARS_TOP) * value / top
        draw.rectangle((left, BARS_BOTTOM - max(height, 3), right, BARS_BOTTOM), ink if i == highlight else quiet)
        middle = (left + right) / 2
        # With many bars, only the highest one has room for its number.
        if len(bars) <= 8 or i == highlight:
            draw.text((middle, BARS_BOTTOM - height - 10), str(value), ink, font("heavy", 36), anchor="ms")
        draw.text((middle, BARS_BOTTOM + 30), label, ink, font("bold", 24), anchor="ms")


def draw_steps(draw) -> None:
    """Below the road of scene.WALKWAY."""
    draw.rectangle((0, 1130, SIZE, SIZE), PAINT)
    for middle, step in ((190, "1. Paint a strip"), (600, "2. Add posts"), (1010, "3. Sidewalk later")):
        draw.text((middle, 1177), step, "#ffffff", font("heavy", 36), anchor="ms")


def draw_one_way(draw, ink) -> None:
    """Around the two drawings of scene.ONE_WAY."""
    draw_text(draw, ink, LEFT, 716, "Cars keep one lane. People get the other half, behind posts.", "bold", 34, RIGHT - LEFT)
    for left, title, labels in ((20, "Today", ("Cars + people", "Cars + people")), (608, "One-way", ("People", "Cars"))):
        draw.text((left + 286, 830), title, ink, font("heavy", 44), anchor="ms")
        for middle, label in zip((161, 411), labels):  # the dark boxes at the bottom of the drawing
            draw.text((left + middle, 1168), label, "#ffffff", font("heavy", 26), anchor="ms")


def draw_poster(finding: Finding, address: str, street: Image.Image) -> bytes:
    """The PNG. address is where the QR code goes, street is the background."""
    picture = street.copy()
    ink, quiet = text_colors(picture)
    draw = ImageDraw.Draw(picture)

    draw.text((LEFT, 94), "Dement Street, Huntsville", ink, font("bold", 34), anchor="ls")
    size = fitting_size(finding.headline, "heavy", range(88, 44, -4), HEADLINE_WIDTH, HEADLINE_HEIGHT, 1.04)
    draw_text(draw, ink, LEFT, 112, finding.headline, "heavy", size, HEADLINE_WIDTH, 1.04)

    code = BytesIO()
    segno.make(address, error="m", micro=False).save(code, kind="png", scale=8, border=2)
    square = Image.open(code).convert("RGB").resize((232, 232), Image.Resampling.NEAREST)
    picture.paste(square, (RIGHT - 232, 68))
    draw.text((RIGHT - 116, 336), "dementstreet.com", ink, font("bold", 27), anchor="ms")

    draw.rectangle((LEFT, RULE, RIGHT, RULE + 5), ink)
    if finding.bars:
        draw_bars(draw, ink, quiet, finding.bars, finding.highlight)
    else:
        draw_stats(draw, ink, finding.stats)
    draw_text(draw, ink, LEFT, 655, finding.source, "regular", 24, RIGHT - LEFT)
    if finding.drawing == "walkway":
        draw_steps(draw)
    elif finding.drawing == "one-way":
        draw_one_way(draw, ink)

    out = BytesIO()
    words = PngInfo()
    for key in WORDS:
        words.add_itxt(key, getattr(finding, key))
    picture.save(out, "PNG", optimize=True, pnginfo=words)
    return out.getvalue()


def read_words(file) -> dict[str, str]:
    """The words of the post in a picture that draw_poster made. file is a path or an open file."""
    with Image.open(file) as picture:
        return {key: str(picture.text[key]) for key in WORDS}
