"""The street as a phone wallpaper: the drawing and its script from site/weather.html, without the forecast.

The website shows it at /wallpaper/street. The Android app has it inside: its build runs this file with the path of
weather.html (packages/dement-street-wallpaper). So the drawing is not copied a third time.
"""

from __future__ import annotations

import re
import sys


def between(text: str, start: str, end: str) -> str:
    first = text.index(start)
    return text[first : text.index(end, first)]


def replace(text: str, old: str, new: str) -> str:
    if text.count(old) != 1:
        raise ValueError(f"weather.html changed, expected once: {old}")
    return text.replace(old, new)


def street_page(site: str) -> str:
    """site is the text of weather.html."""
    colors = between(site, ":root{", "*{box-sizing")
    scene_css = between(site, "/* live weather in the scene */", "/* next 24 hours */")
    svg = between(site, '<svg id="scene"', "</svg>\n\n</section>") + "</svg>"
    script = between(site, "'use strict';", "// ---- forecast ----")
    kinds = re.search(r"^const kindOf=.*\n^const amount=.*$", site, re.M)
    if kinds is None:
        raise ValueError("weather.html changed: kindOf and amount are gone")

    # The view can move along the street: pan() changes `middle`, the part of the drawing in the middle of the screen.
    script = replace(script, "return[720-w,720+w]}", "return[middle-w,middle+w]}")
    # The sun and moon go in the free sky above the houses, as on a narrow screen, also on a tablet.
    script = replace(script, "wide=innerWidth>=1000", "wide=false")
    # When animations are off, the car stands still. A phone is narrow: keep it away from the person in front of it.
    script = replace(script, "return a+(b-a)*.32", "return a+(b-a)*.08")

    return f"""<!DOCTYPE html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Dement Street</title>
<style>
{colors}
*{{box-sizing:border-box}}body{{margin:0;overflow:hidden}}
.hero.day{{color-scheme:light}}.hero.night{{color-scheme:dark}}
/* Sky above for the clock and icons, grass below for the dock. */
.hero{{position:fixed;inset:0;overflow:hidden;background:linear-gradient(var(--sky),var(--sky2) 75%)}}
.hero::after{{content:"";position:absolute;inset:auto 0 0;height:calc(13vh + 1px);background:#4e9a55}}
#scene{{position:absolute;left:0;bottom:13vh;width:100%;height:46vh;overflow:visible}}
/* sky() reads this box: the noon sun is just under it. On the weather page it is the row of days. */
#days{{position:absolute;top:0;height:20vh;visibility:hidden}}
#streak{{opacity:0}}.fastcar #streak{{opacity:.8}}
{scene_css}
</style>
<div class="hero" id="hero">{svg}<i id="days"></i></div><button id="b-move" hidden></button><i id="moon-line" hidden></i>
<script>
let middle=720,F=null; // F: the forecast of the weather page, not used here
// At most 30 frames a second.
{{const frame=window.requestAnimationFrame.bind(window);let last=0;
window.requestAnimationFrame=f=>frame(function next(t){{if(t-last<30)return frame(next);last=t;f(t)}})}}
{script}
{kinds.group()}
let read=0,visible=true;
async function weather(){{if(!visible||Date.now()-read<9e5)return;try{{
 const r=await fetch('https://api.open-meteo.com/v1/forecast?latitude=34.74&longitude=-86.58&current=apparent_temperature,weather_code,cloud_cover,wind_speed_10m&temperature_unit=fahrenheit&wind_speed_unit=mph');
 if(!r.ok)throw Error('HTTP '+r.status);const c=(await r.json()).current;read=Date.now();
 setScene({{kind:kindOf(c.weather_code,c.cloud_cover),feels:c.apparent_temperature,wind:c.wind_speed_10m,n:amount(c.weather_code)}})
 }}catch(e){{console.log('no weather: '+e.message)}}}}
// The app calls these two (StreetWallpaper.java).
window.street={{show(on){{if(on!=visible)$('b-move').click();visible=on;if(on){{sky();weather()}}}},
// The houses move, the sky does not.
pan(x){{const w=innerWidth/($('scene').clientHeight/560)/2;middle=w+x*(1440-2*w);$('scene').setAttribute('viewBox',`${{middle-720}} 0 1440 560`);$('heaven').setAttribute('transform',`translate(${{middle-720}} 0)`)}}}};
sky();weather();setInterval(weather,6e4);
</script></html>
"""


if __name__ == "__main__":
    with open(sys.argv[1], encoding="utf-8") as file:
        print(street_page(file.read()), end="")
