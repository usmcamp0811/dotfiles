"""The posters of /infographics. Each has two pictures in site/img: infographic-<slug>.webp and infographic-<slug>-small.webp."""

from __future__ import annotations

import functools
import io
from importlib import resources
from typing import NamedTuple

from PIL import Image


class Infographic(NamedTuple):
    slug: str
    title: str
    text: str
    place: str = ""  # only for the posters of the painted walkway with one photo


WALKWAY = "Paint a walkway now. Pour a sidewalk later."
WALKWAY_TEXT = "What a painted walkway with posts could look like on Dement Street."

# In the order of the page.
INFOGRAPHICS = (
    Infographic("we-live-on-islands", "We live on islands", "A map of the homes in Five Points and the Mill District with no sidewalk on their street."),
    Infographic("shops-right-there", "The shops are right there. The sidewalk isn't.", "How a missing sidewalk can cost a neighborhood shop a sale."),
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
)


# Where the photo starts on a poster with one photo, in pixels from the top.
PHOTO_TOP = 870


@functools.cache
def link_preview(poster: Infographic) -> bytes:
    """The headline of a poster, or its one photo, as a 1200 x 630 JPEG. Not every website that shows link previews can read a tall WebP picture."""
    file = resources.files(__package__) / "site" / "img" / f"infographic-{poster.slug}.webp"
    top = PHOTO_TOP if poster.place else 0
    with file.open("rb") as opened, Image.open(opened) as picture:
        part = picture.convert("RGB").crop((0, top, picture.width, top + picture.width * 630 // 1200)).resize((1200, 630), Image.Resampling.LANCZOS)
    data = io.BytesIO()
    part.save(data, "JPEG", quality=88)
    return data.getvalue()
