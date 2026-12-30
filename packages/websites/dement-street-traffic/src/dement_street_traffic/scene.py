"""Pictures of the street: a screenshot of site/index.html with a chosen weather, time of day and people.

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



@dataclass(frozen=True)
class View:
    """What a picture shows of the street, and its size."""

    width: int
    height: int
    style: str  # CSS for the drawing
    people: str  # JavaScript that puts people and the car on the road; the names of the drawing can be used
    after: str = ""  # JavaScript for after the drawing
    scale: int = 1  # pixels of the picture for each CSS pixel


def somebody(places: list[int], jitter: int, least: int) -> str:
    """Four places along the road: one for the car, and `least` to three with somebody in them."""
    return f"""const places={places}.sort(()=>Math.random()-.5),at=places.pop();
const who=['walker','walker','walker','dog','stroller','runner','bike'].sort(()=>Math.random()-.5);
for(const x of places.slice(0,{least}+Math.random()*{4 - least}|0)){{addFolk(x+Math.random()*{2 * jitter}-{jitter},'walker',Math.random()<.5?1:-1);folk.at(-1).t=who.pop()}}
Object.assign(car,{{on:Math.random()<.85,x:at,y:-66,d:Math.random()<.6?1:-1}});"""


# The background of a finding, for poster.py. The sky behind the words must stay free: at noon the sun goes just above the
# houses, and so does the moon.
POST = View(
    1200,
    1200,
    "#scene{position:absolute;left:0;bottom:0;width:1200px;height:560px}#moon{transform:translate(1010px,115px)}",
    somebody([230, 540, 850, 1160], 45, 1),
    "if(time=='day')$('sun').style.cy='115px'",
)

# The painted walkway of the website's button, for poster.py. poster.py writes the steps in the 70 pixels below the road.
WALKWAY = View(
    1200,
    1200,
    "#scene{position:absolute;left:0;bottom:70px;width:1200px;height:560px}#skyline{transform:translate(0,57px) scale(1,.95)}"
    "#moon{transform:translate(1010px,190px)}",
    "build(true);" + somebody([230, 540, 850, 1160], 45, 2) + "car.on=true;",
    "if(time=='day')for(const i of ['sun','halo']){$(i).style.cx='1010px';$(i).style.cy='222px'}",
)

# The two drawings of the one-way idea on the website, side by side: today and one-way. The sky, and the rain or snow, are of
# the chosen weather. poster.py writes the labels, because Chromium has no Overpass font here.
ONE_WAY = View(
    1200,
    1200,
    "#scene{position:absolute;left:0;bottom:0;width:1200px;height:560px;z-index:2}#scene>:not(#fall){display:none}"
    ".hero .cut{position:absolute;top:848px;width:572px;height:332px}.cut text{display:none}",
    "Object.assign(car,{on:false});",
    """const some=colors=>colors[Math.random()*colors.length|0];
for(const [i,cut] of document.querySelectorAll('svg.cut').entries()){cut.style.left=[20,608][i]+'px';$('hero').append(cut);
for(const g of cut.querySelectorAll('g')){const shirt=g.querySelector('[d^="M-15-78"]'),body=g.querySelectorAll('[d^="M-50-62"],[d^="M-70-50"]');
if(shirt)shirt.setAttribute('fill',some(['#d9402a','#f4f1ea','#f2b632','#6b4aa0','#5b8f6a']));
const paint=some(['#d9402a','#4d7fb8','#f4f1ea','#5b8f6a','#8d8a94']);for(const part of body)part.setAttribute('fill',paint)}}""",
)

# The drawing of a finding -> its view.
VIEWS = {"": POST, "walkway": WALKWAY, "one-way": ONE_WAY}

# The banner of a Facebook page. Facebook cuts the top and bottom on a computer (1640 x 624 stay) and the sides on a phone
# (1280 x 720 stay). So the people are near the middle, there is more grass below the road, and a lower skyline leaves
# room for the words.
COVER = View(
    1640,
    720,
    "#scene{position:absolute;left:0;bottom:46px;width:1640px;height:638px}#skyline{transform:translate(0,57px) scale(1,.95)}"
    "#moon{transform:translate(1130px,150px)}"
    ".hero::after{content:'';position:absolute;left:0;right:0;bottom:0;height:48px;background:#4e9a55}",
    somebody([440, 640, 860, 1080], 20, 2),
    "if(time=='day')for(const i of ['sun','halo']){$(i).style.cx='1010px';$(i).style.cy='222px'}",
    scale=2,
)

# People for a profile picture -> left edge and size of the part of the drawing that shows them.
PROFILES = {"dog": (819, 226), "stroller": (812, 226), "bike": (785, 230), "walker": (787, 226), "runner": (787, 226)}


def profile_view(who: str | None) -> View:
    """One person, large, on a road with only sky behind: Facebook shows it as a circle, often 40 pixels wide. None: nobody."""
    left, size = PROFILES[who] if who else (787, 226)
    person = f"addFolk(900,'walker',1);Object.assign(folk.at(-1),{{t:'{who}',ph:.7,load:false,cup:false,mat:false}});" if who else ""
    moon = 975 if who in ("dog", "stroller", "bike") else 940  # not behind a head, and not cut by the circle
    return View(
        1200,
        1200,
        "#scene{position:absolute;left:0;top:0;width:1200px;height:1200px}",
        f"{person}Object.assign(car,{{on:false}});",
        # An umbrella or a winter hat needs room above the head. The feet stay at the same height.
        f"""const more=wet()?48:wx.feels<50?14:0;
$('scene').setAttribute('viewBox',`${{{left}-more/2}} ${{577-{size}-more}} ${{{size}+more}} ${{{size}+more}}`);
$('people').insertAdjacentHTML('beforebegin',`<path d="M0 0h1440v486H0z" fill="var(--sky)"/>${{time=='night'&&kind in {{clear:1,cold:1,hot:1}}?'<circle cx="{moon}" cy="393" r="17" fill="#fff4d6"/>':''}}<path d="M0 483h1440v5H0z" fill="#d8d3c7"/>`);
$('scene').insertAdjacentHTML('beforeend','<path d="M0 546h1440v90H0z" fill="#4e9a55"/>');""",
    )


# The page fills the picture with the street, and has no text.
STYLE = """<style>body{overflow:hidden}.hero{height:HEIGHT_px!important;min-height:0!important}.hero .in,.bar{display:none}
VIEW_</style>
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
for(const q of folk)q.g.remove();folk.length=0;
VIEW_PEOPLE_
dressScene();ride=null;newRide();draw(); // after dressScene: trucks work by day
VIEW_AFTER_}
"""


def replace(page: str, old: str, new: str) -> str:
    if page.count(old) != 1:
        raise ValueError(f"index.html changed, expected once: {old}")
    return page.replace(old, new)


def scene_page(scene: Scene, view: View = POST) -> str:
    page = resources.files(__package__).joinpath("site", "index.html").read_text(encoding="utf-8")
    clock = CLOCK.replace("DATE_", scene.date).replace("PEOPLE_", str(scene.people))
    style = STYLE.replace("HEIGHT_", str(view.height)).replace("VIEW_", view.style)
    page = replace(page, "</head>", style + clock + "</head>")
    choose = CHOOSE.replace("TIME_", scene.time).replace("WEATHER_", scene.weather)
    choose = choose.replace("VIEW_PEOPLE_", view.people).replace("VIEW_AFTER_", view.after)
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

    def __call__(self, scene: Scene, view: View = POST) -> Image.Image:
        return self.page(scene_page(scene, view), view.width, view.height, view.scale)

    def page(self, html: str, width: int, height: int, scale: int) -> Image.Image:
        with self._places, tempfile.TemporaryDirectory(prefix="scene-") as directory:
            page, picture = Path(directory, "page.html"), Path(directory, "page.png")
            page.write_text(html, encoding="utf-8")
            command = [
                self._chromium,
                "--headless",
                "--no-sandbox",  # it opens only this page of ours, and its sandbox does not work in every service
                "--disable-gpu",
                "--hide-scrollbars",
                "--force-prefers-reduced-motion",
                "--virtual-time-budget=3000",
                f"--user-data-dir={directory}/profile",
                f"--force-device-scale-factor={scale}",
                f"--window-size={width},{height + 140}",  # a part of the window is not in the picture
                f"--screenshot={picture}",
                page.as_uri(),
            ]
            done = subprocess.run(command, env={"HOME": self._home.name}, capture_output=True, text=True, timeout=60)
            if done.returncode or not picture.exists():
                raise RuntimeError(f"Chromium made no picture: {done.stderr[-2000:]}")
            return Image.open(BytesIO(picture.read_bytes())).convert("RGB").crop((0, 0, width * scale, height * scale))
