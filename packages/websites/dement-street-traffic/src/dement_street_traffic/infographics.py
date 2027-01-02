"""The posters of /infographics. Each has two pictures in site/img: infographic-<slug>.webp and infographic-<slug>-small.webp."""

from __future__ import annotations

import functools
import hashlib
import io
from importlib import resources
from pathlib import Path
from typing import NamedTuple

from PIL import Image


class Infographic(NamedTuple):
    slug: str
    title: str
    text: str
    place: str = ""  # only for the posters of the painted walkway with one photo
    height: int = 3710  # of the large picture; the small one of a taller poster has only the top


WALKWAY = "Paint a walkway now. Pour a sidewalk later."
WALKWAY_TEXT = "What a painted walkway with posts could look like on Dement Street."

# This poster has the counts of the last seven full days. The review page draws it (review.py), the website gets a copy with the
# published pictures. The pictures in site/img are for a website without that copy.
DAILY = "already-walking-here"

# In the order of the page.
INFOGRAPHICS = (
    Infographic("we-live-on-islands", "We live on islands", "A map of the homes in Five Points and the Mill District with no sidewalk on their street."),
    Infographic("what-happened-to-walking", "Our neighborhood was built for walking. What happened?", "100 years around Dement Street, and why streets that worked then need to change today."),
    Infographic(DAILY, "We're already walking here", "One week of people on foot and on bikes, counted by a camera on Dement Street. The numbers are updated every day."),
    Infographic("shops-right-there", "The shops are right there. The sidewalk isn't.", "How a missing sidewalk can cost a neighborhood shop a sale."),
    Infographic("two-trucks-fit", "Two trucks fit. You don't.", "A map of the streets with no sidewalk that are too narrow for a walkway and two lanes, and one idea for them."),
    Infographic("painted-walkway", WALKWAY, WALKWAY_TEXT),
    Infographic("cost-of-driving", "Around here, you need a car. Here's the bill.", "What one used car costs in a month."),
    Infographic("railway-detour", "2,000 feet to the bakery. A mile to walk there.", "The long way around the railway that cuts the Mill District in half."),
    Infographic("walmart-walk", "You already walk this far at Walmart", "The parking lot to the milk is about as far as the coffee shop to the grocery store."),
    Infographic("next-customer", "Your next customer can't walk here", "For business owners: who lives nearby, and what keeps them from walking over."),
    Infographic("sidewalk-loop", "A sidewalk could start something", "For business owners: how a little more local spending can come back around."),
    Infographic("painted-walkway-dog-walk", WALKWAY, WALKWAY_TEXT, "Walking the dogs"),
    Infographic("painted-walkway-dip-sign", WALKWAY, WALKWAY_TEXT, "By the dip sign"),
    Infographic("painted-walkway-green-house", WALKWAY, WALKWAY_TEXT, "By the green house"),
    Infographic("painted-walkway-orange-door", WALKWAY, WALKWAY_TEXT, "By the orange door"),
    Infographic("painted-walkway-oshaughnessy-crossing", WALKWAY, WALKWAY_TEXT, "Crossing at Oshaughnessy"),
    Infographic("painted-walkway-red-truck", WALKWAY, WALKWAY_TEXT, "Meeting a red truck"),
    Infographic("painted-walkway-townhomes", WALKWAY, WALKWAY_TEXT.replace("posts", "low bumps"), "In front of the townhomes"),
    Infographic("painted-walkway-yoga-studio", WALKWAY, WALKWAY_TEXT.replace("posts", "stripes at parking"), "By the yoga studio"),
)


# Where the photo starts on a poster with one photo, in pixels from the top.
PHOTO_TOP = 870


def daily_file_name(last_day: str, page: str) -> str:
    """The name changes with the content: the copy job compares only names and sizes. The newest name is the last one."""
    return f"{DAILY}.{last_day}.{hashlib.sha256(page.encode()).hexdigest()[:16]}.png"


def daily_picture(photos: Path | None) -> Path | None:
    """The newest poster in the directory of published pictures."""
    return max(photos.glob(f"{DAILY}.*.png"), default=None) if photos is not None else None


@functools.lru_cache(maxsize=2)  # the large and the small one of today
def daily_webp(picture: Path, width: int) -> bytes:
    with Image.open(picture) as opened:
        poster = opened.convert("RGB").resize((width, round(width * opened.height / opened.width)), Image.Resampling.LANCZOS)
    data = io.BytesIO()
    poster.save(data, "WEBP", quality=80)
    return data.getvalue()


@functools.lru_cache(maxsize=2 * len(INFOGRAPHICS))
def link_preview(poster: Infographic, picture: Path | None = None) -> bytes:
    """The headline of a poster, or its one photo, as a 1200 x 630 JPEG. Not every website that shows link previews can read a tall WebP picture.

    picture is the file to use instead of the packaged one, for the poster of today."""
    file = picture or resources.files(__package__) / "site" / "img" / f"infographic-{poster.slug}.webp"
    top = PHOTO_TOP if poster.place else 0
    with file.open("rb") as opened, Image.open(opened) as picture:
        part = picture.convert("RGB").crop((0, top, picture.width, top + picture.width * 630 // 1200)).resize((1200, 630), Image.Resampling.LANCZOS)
    data = io.BytesIO()
    part.save(data, "JPEG", quality=88)
    return data.getvalue()
