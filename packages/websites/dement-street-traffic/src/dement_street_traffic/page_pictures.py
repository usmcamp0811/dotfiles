"""The banner and the profile picture of a Facebook page. A person downloads them from the review page; nothing is stored."""

from __future__ import annotations

from datetime import date
from io import BytesIO

from PIL import Image, ImageDraw

from .poster import font, text_colors, wrap

# Suggestions for the words on the banner. No counts: a banner stays for months.
WORDS = (
    "We walk in the road\nbecause our sidewalk runs out",
    "Rain or shine,\nwe walk in the road",
    "Let's finish\nthe sidewalk",
    "Dement Street\nHuntsville, Alabama",
)
PROFILES = {
    "dog": "Walker with a dog",
    "stroller": "Walker with a stroller",
    "bike": "Bike rider",
    "walker": "Walker",
    "runner": "Runner",
    "sign": "Street sign",
}

# Pixels of the banner (scene.COVER, 3280 x 1440). The words fit between the edge that Facebook cuts on a computer and the
# skyline, and between the edges that it cuts on a phone.
WORDS_WIDTH, WORDS_HEIGHT, WORDS_MIDDLE = 2320, 330, 268
LINES = 2

BROWN = "#55292a"  # of the street signs in the Dallas Mill District


def png(picture: Image.Image) -> bytes:
    out = BytesIO()
    picture.save(out, "PNG")
    return out.getvalue()


def first_words(day: date) -> str:
    """Another suggestion each week."""
    return WORDS[day.toordinal() // 7 % len(WORDS)]


def draw_cover(words: str, street: Image.Image) -> bytes:
    """street is a picture of scene.COVER. Raises ValueError if the words do not fit."""
    picture = street.copy()
    ink, _ = text_colors(picture, WORDS_HEIGHT + 100)
    draw = ImageDraw.Draw(picture)
    for size in range(160, 80, -4):
        face = font("heavy", size)
        lines = [line for part in words.split("\n") if part.strip() for line in wrap(part, face, WORDS_WIDTH)]
        spacing = size * 1.06
        if len(lines) <= LINES and len(lines) * spacing <= WORDS_HEIGHT and all(face.getlength(line) <= WORDS_WIDTH for line in lines):
            break
    else:
        raise ValueError("The words do not fit. Use fewer words, on one or two lines.")
    for i, line in enumerate(lines):
        baseline = WORDS_MIDDLE + (i - (len(lines) - 1) / 2) * spacing + size * 0.35
        draw.text((picture.width / 2, baseline), line, ink, face, anchor="ms")
    return png(picture)


def street_sign() -> Image.Image:
    """The sign on the corners of the street: brown, with the emblem of the Dallas Mill District. 1040 x 256."""
    big = 3  # drawn larger and made smaller, for smooth edges
    sign = Image.new("RGBA", (1040 * big, 256 * big))
    draw = ImageDraw.Draw(sign)
    white = "#f4f1ea"

    def box(left: float, top: float, right: float, bottom: float, color: str = white) -> None:
        draw.rectangle((left * big, top * big, right * big - 1, bottom * big - 1), color)

    draw.rounded_rectangle((0, 0, 1040 * big - 1, 256 * big - 1), 12 * big, "#c9c8c6")
    draw.rounded_rectangle((12 * big, 12 * big, 1028 * big, 244 * big), 6 * big, BROWN)

    # The emblem: the mill with its two towers and two chimneys.
    for top in (76, 87, 98, 109, 120):
        box(30, top, 176, top + 5)
    for left in (64, 142):
        box(left - 3, 50, left + 19, 128, BROWN)
        draw.pieslice(((left - 1) * big, 42 * big, (left + 17) * big, 60 * big), 180, 360, white)
        box(left, 52, left + 16, 126)
        for top in (58, 74, 90, 106):
            box(left + 5, top, left + 11, top + 9, BROWN)
    for left in (113, 172):
        box(left - 3, 34, left + 12, 130, BROWN)
        box(left, 34, left + 9, 130)
    box(30, 138, 181, 142)
    for baseline, line in ((174, "DALLAS MILL"), (200, "DISTRICT")):
        draw.text((105 * big, baseline * big), line, white, font("regular", 24 * big), anchor="ms")

    # The letters of the real sign are taller and narrower than Overpass.
    name = Image.new("L", (1000 * big, 256 * big))
    ImageDraw.Draw(name).text((0, 200 * big), "Dement St", 255, font("bold", 210 * big), anchor="ls")
    name = name.crop(name.getbbox())
    name = name.resize((676 * big, name.height))
    sign.paste(white, (214 * big, 54 * big), name)
    draw.text((964 * big, 128 * big), "NE", white, font("bold", 66 * big), anchor="ms")
    return sign.resize((1040, 256), Image.Resampling.LANCZOS)


def draw_sign(street: Image.Image) -> bytes:
    """The street sign, on a picture of scene.profile_view(None)."""
    picture = street.copy()
    draw = ImageDraw.Draw(picture)
    draw.rectangle((580, 300, 620, 1035), "#8d8a94")
    draw.rectangle((604, 300, 620, 1035), "#6f6c77")
    sign = street_sign()
    picture.paste(sign, (80, 390), sign)
    return png(picture)
