"""The street behind the words of a finding: a screenshot of site/index.html with a chosen weather, time of day and people.

The review page uses it. Chromium opens the drawing of the website, so a change of the drawing changes these pictures too.
"""

from __future__ import annotations

import random
import subprocess
import tempfile
import threading
from dataclasses import dataclass
from importlib import resources
from io import BytesIO
from pathlib import Path

from PIL import Image

SIZE = 1200
AT_THE_SAME_TIME = 3  # the review page asks for about seven pictures at once; Frigate needs the processor too

# Names of TRY in site/index.html -> label on the review page.
WEATHER = {
    "clear": "Clear",
    "cold": "Clear and cold",
    "hot": "Clear and hot",
    "clouds": "Some clouds",
    "gray": "Gray",
    "fog": "Fog",
    "rain": "Rain",
    "storm": "Storm",
    "snow": "Snow",
}
TIMES = {"sunrise": "Sunrise", "day": "Day", "sunset": "Sunset", "night": "Night"}
# The others are only for a person to choose: snow in July looks like a mistake.
USUAL_WEATHER = ("clear", "clouds", "gray")


@dataclass(frozen=True)
class Scene:
    weather: str
    time: str
    people: int  # start of the random numbers: another number gives other people, dogs and cars
    date: str  # YYYY-MM-DD, for the sun, the moon and the Santa hats

    def __post_init__(self) -> None:
        if self.weather not in WEATHER or self.time not in TIMES or not 0 < self.people < 2**31 - 1:
            raise ValueError(f"unknown scene: {self}")


def first_scene(date: str, name: str) -> Scene:
    """The scene before a person chooses one: always the same for this post, different for another."""
    pick = random.Random(f"{date}/{name}")
    return Scene(pick.choice(USUAL_WEATHER), pick.choice(list(TIMES)), pick.randrange(1, 10**6), date)


# The page fills the picture with the street, and has no text.
STYLE = """<style>.hero{height:1200px}.hero .in,.bar{display:none}
#scene{position:absolute;left:0;bottom:0;width:1200px;height:560px}
#moon{transform:translate(1010px,115px)}</style>
"""

# Before the scripts of the page: a fixed clock, no network, and random numbers that can be repeated.
CLOCK = """<script>
let NOW=Date.parse('DATE_T18:00Z'),SEED=PEOPLE_; // noon in Huntsville, 1 PM in summer
Date=class extends Date{constructor(...a){a.length?super(...a):super(NOW)}static now(){return NOW}};
performance.now=()=>3000;
fetch=()=>new Promise(()=>{}); // no answers from the internet: Chromium waits seconds for them, and the picture does not use them
Math.random=()=>(SEED=SEED*48271%2147483647)/2147483647;for(let i=0;i<20;i++)Math.random();
</script>
"""

# In place of the live weather, where the names of the drawing can be used.
CHOOSE = """
{const time='TIME_',[kind,feels]=TRY['WEATHER_'],until=up=>{while(sunUp(NOW)!=up)NOW+=6e4};
if(time=='sunrise'){NOW-=12*36e5;until(true);NOW+=15*6e4}
if(time=='sunset'){until(false);NOW-=15*6e4}
if(time=='night'){until(false);NOW+=3*36e5}
Object.assign(wx,{kind,feels,wind:kind=='storm'?22:8,n:kind=='storm'?1:.7});
// Four places along the road: one for the car, and one to three with somebody in them.
const places=[230,540,850,1160].sort(()=>Math.random()-.5),at=places.pop();
for(const q of folk)q.g.remove();folk.length=0;
const who=['walker','walker','walker','dog','stroller','runner','bike'].sort(()=>Math.random()-.5);
for(const x of places.slice(0,1+Math.random()*3|0)){addFolk(x+Math.random()*90-45,'walker',Math.random()<.5?1:-1);folk.at(-1).t=who.pop()}
Object.assign(car,{on:Math.random()<.85,x:at,y:-66,d:Math.random()<.6?1:-1});
$('auto').style.setProperty('--c',any(['#d9402a','#f2b632','#4d7fb8','#e8e4da','#3f8a6c']));
dressScene();
// The sky behind the words must stay free: at noon the sun goes just above the houses, and STYLE does the same for the moon.
if(time=='day')$('sun').style.cy='115px'}
"""


def replace(page: str, old: str, new: str) -> str:
    if page.count(old) != 1:
        raise ValueError(f"index.html changed, expected once: {old}")
    return page.replace(old, new)


def scene_page(scene: Scene) -> str:
    page = resources.files(__package__).joinpath("site", "index.html").read_text(encoding="utf-8")
    clock = CLOCK.replace("DATE_", scene.date).replace("PEOPLE_", str(scene.people))
    page = replace(page, "</head>", STYLE + clock + "</head>")
    choose = CHOOSE.replace("TIME_", scene.time).replace("WEATHER_", scene.weather)
    page = replace(page, "getWeather();setInterval(getWeather,9e5);", choose)
    # The drawing has no text, so it needs no fonts from the internet.
    return page.replace("https://fonts.googleapis.com", "about:blank#")


class Camera:
    """Takes the pictures. Each one starts Chromium for a second or two."""

    def __init__(self, chromium: str) -> None:
        self._chromium = chromium
        # Kept between pictures: without its list of fonts, Chromium needs seconds more to start.
        self._home = tempfile.TemporaryDirectory(prefix="scene-home-")
        self._places = threading.BoundedSemaphore(AT_THE_SAME_TIME)

    def __call__(self, scene: Scene) -> Image.Image:
        with self._places, tempfile.TemporaryDirectory(prefix="scene-") as directory:
            page, picture = Path(directory, "street.html"), Path(directory, "street.png")
            page.write_text(scene_page(scene), encoding="utf-8")
            command = [
                self._chromium,
                "--headless",
                "--no-sandbox",  # it opens only this page of ours, and its sandbox does not work in every service
                "--disable-gpu",
                "--hide-scrollbars",
                "--force-prefers-reduced-motion",
                "--virtual-time-budget=3000",
                f"--user-data-dir={directory}/profile",
                f"--window-size={SIZE},{SIZE + 100}",  # a part of the window is not in the picture
                f"--screenshot={picture}",
                page.as_uri(),
            ]
            done = subprocess.run(command, env={"HOME": self._home.name}, capture_output=True, text=True, timeout=60)
            if done.returncode or not picture.exists():
                raise RuntimeError(f"Chromium made no picture: {done.stderr[-2000:]}")
            return Image.open(BytesIO(picture.read_bytes())).convert("RGB").crop((0, 0, SIZE, SIZE))
