"""Draws a finding as a square picture for social media.

The background is site/img/street-scene.png, a screenshot of site/index.html (README.md has the command). The build adds the
Overpass fonts. The words of the post are in the PNG file too, so a published finding is one file.
"""

from __future__ import annotations

from functools import lru_cache
from importlib import resources
from io import BytesIO

import segno
from PIL import Image, ImageDraw, ImageFont
from PIL.PngImagePlugin import PngInfo

from .findings import Finding

INK = "#1d1c22"
QUIET = "#c97a1c"
SIZE, LEFT, RIGHT = 1200, 64, 1136
HEADLINE_WIDTH, HEADLINE_HEIGHT = 800, 262  # beside the QR code
RULE = 400
BARS_TOP, BARS_BOTTOM = 470, 610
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


def draw_text(draw, x: int, top: int, text: str, weight: str, size: int, width: int, spacing: float = 1.25) -> int:
    """Returns the bottom of the text."""
    face = font(weight, size)
    for line in wrap(text, face, width):
        draw.text((x, top + size), line, INK, face, anchor="ls")
        top += round(size * spacing)
    return top


def fitting_size(text: str, weight: str, sizes: range, width: int, height: float, spacing: float) -> int:
    for size in sizes:
        lines = wrap(text, font(weight, size), width)
        if len(lines) * size * spacing <= height and max(font(weight, size).getlength(line) for line in lines) <= width:
            return size
    raise ValueError(f"too long for the picture: {text}")


def draw_stats(draw, stats) -> None:
    column = (RIGHT - LEFT + 36) // 3
    size = fitting_size(max((value for value, _ in stats), key=len), "heavy", range(104, 40, -4), column - 36, 130, 1)
    for i, (value, label) in enumerate(stats):
        x = LEFT + i * column
        draw.text((x, 505), value, INK, font("heavy", size), anchor="ls")
        draw_text(draw, x, 526, label, "bold", 30, column - 36)


def draw_bars(draw, bars, highlight: int | None) -> None:
    step = (RIGHT - LEFT) / len(bars)
    top = max(value for _, value in bars)
    for i, (label, value) in enumerate(bars):
        left, right = LEFT + i * step + step * 0.1, LEFT + (i + 1) * step - step * 0.1
        height = (BARS_BOTTOM - BARS_TOP) * value / top
        draw.rectangle((left, BARS_BOTTOM - max(height, 3), right, BARS_BOTTOM), INK if i == highlight else QUIET)
        middle = (left + right) / 2
        # With many bars, only the highest one has room for its number.
        if len(bars) <= 8 or i == highlight:
            draw.text((middle, BARS_BOTTOM - height - 10), str(value), INK, font("heavy", 36), anchor="ms")
        draw.text((middle, BARS_BOTTOM + 30), label, INK, font("bold", 24), anchor="ms")


def draw_poster(finding: Finding, address: str) -> bytes:
    """The PNG. address is where the QR code goes."""
    with resources.files(__package__).joinpath("site", "img", "street-scene.png").open("rb") as file:
        picture = Image.open(file).convert("RGB")
    draw = ImageDraw.Draw(picture)

    draw.text((LEFT, 94), "Dement Street, Huntsville", INK, font("bold", 34), anchor="ls")
    size = fitting_size(finding.headline, "heavy", range(88, 44, -4), HEADLINE_WIDTH, HEADLINE_HEIGHT, 1.04)
    draw_text(draw, LEFT, 112, finding.headline, "heavy", size, HEADLINE_WIDTH, 1.04)

    code = BytesIO()
    segno.make(address, error="m", micro=False).save(code, kind="png", scale=8, border=2)
    square = Image.open(code).convert("RGB").resize((232, 232), Image.Resampling.NEAREST)
    picture.paste(square, (RIGHT - 232, 68))
    draw.text((RIGHT - 116, 336), "dementstreet.com", INK, font("bold", 27), anchor="ms")

    draw.rectangle((LEFT, RULE, RIGHT, RULE + 5), INK)
    if finding.bars:
        draw_bars(draw, finding.bars, finding.highlight)
    else:
        draw_stats(draw, finding.stats)
    draw_text(draw, LEFT, 655, finding.source, "regular", 24, RIGHT - LEFT)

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
