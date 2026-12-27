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


def draw_sign(street: Image.Image) -> bytes:
    """The street sign, on a picture of scene.profile_view(None)."""
    picture = street.copy()
    draw = ImageDraw.Draw(picture)
    draw.rectangle((578, 300, 622, 1035), "#8d8a94")
    draw.rectangle((604, 300, 622, 1035), "#6f6c77")
    draw.rounded_rectangle((130, 380, 1070, 680), 34, "#ffffff")
    draw.rounded_rectangle((148, 398, 1052, 662), 22, "#1f7a4d")
    draw.text((600, 587), "Dement St", "#ffffff", font("heavy", 160), anchor="ms")
    return png(picture)
