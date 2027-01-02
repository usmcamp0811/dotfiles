# Dement Street traffic

The source of [dementstreet.com](https://dementstreet.com) and [weather.dementstreet.com](https://weather.dementstreet.com):
a few pages, and the small web server behind them. The first page shows
how many people, bicycles, dogs and cars use Dement Street in Huntsville, Alabama, and how fast the cars go.

## How the numbers are made

1. A camera watches the street. [Frigate](https://frigate.video) finds people, bicycles, dogs and cars in the video, follows
   each one while it is in view, and estimates the speed of cars.
2. [`frigate-event-recorder`](../../../modules/nixos/services/media/frigate-event-recorder/README.md) stores one row for each
   of them in PostgreSQL. The view that this website reads has no license plates.
3. `sources.py` selects what counts as street traffic. Objects that did not travel across the picture, and visitors to the
   house with the camera, are left out. Groups that a person counted from the video replace what the camera found.
4. `traffic.py` turns the rows into the numbers on the page. A person on a bicycle counts once, as a bicycle.

Two Frigate zones, `near_side_road` and `far_side_road`, tell on which side of the road a person or bicycle was. Northbound cars use
the far lane and southbound cars the near lane (`LANE` in `traffic.py`). In `/api/history`, `side` counts the people on each side, and
`lane` tells for people with a car in view at the same moment if a car was in the lane on their side (`same`) or not (`other`). The
page shows this after 20 people with a known side.

Frigate can miss people, bicycles and dogs, mostly in groups. The speeds are estimates of the camera, not of a calibrated
radar.

## Take action

The section `#act` of `site/index.html` has an email to the city council member and the city planner for sidewalks, and how to speak at a
council meeting. The visitor sends the email from their own email app: this server does not see it. Check the names, addresses, phone
number and meeting times on huntsvilleal.gov now and then, and after each election. The addresses are in the text and in the link `#send`.

## The weather page

`site/weather.html` is served at `/weather`, and at `/` when the host name starts with `weather.`. The browser of the visitor
gets everything from public services: the forecast from [Open-Meteo](https://open-meteo.com), alerts from the National
Weather Service, and radar from Windy or the National Weather Service. Only the moving street uses this server: it follows the
recorded days.

Both pages calculate where the sun and the moon are over Huntsville, and the phase of the moon. Type `sunset`, `sunrise` or
`moon` on either page to see a preview.

`pacing` in both pages sets how many people and cars go by, and how fast the cars go, from the recorded days in `/api/history`. One day
is squeezed into 10 minutes. The time until the next person or car is drawn from the counts of each hour, and the speed of a car from the
recorded speeds, to the same scale as the people. A car slower than 10 mph is drawn at 10. Only one car at a time is on the road, so fewer
drive past than were counted. The recorded number of people passes the dark house in the middle (`CAM`), as if the camera were there.
Another 20% (`NEAR`) come from the houses or go home without passing it. With the painted walkway on the front page, all people come 20%
more often. Both numbers are guesses, not counts.

The Android wallpaper does not read the recorded days. It has one average day, `AVERAGE` in `site/weather.html`. The weather page uses it
too when it cannot get the recorded days. To bring it up to date, once a month for example, run this in the root of a checkout of this
repository, then commit, push and deploy. The app then has a new version name.

```bash
nix run nixpkgs#python3 -- packages/websites/dement-street-traffic/src/dement_street_traffic/average_day.py
```

It gets the days from the public website, prints the average number of cars and people, and changes one line. `git diff` shows it. If it
fails, it changes nothing.

`RIDES` in both pages has the vehicles, and how often each one comes by day and by night. Type `truck` on either page to see the next
truck at work.

About one in three walkers from the left carries groceries: Star Market is up the street on that side. Type `groceries` on either
page to see one. About one in four of the others has a cup from Olde Towne Coffee, which is that way too: type `coffee`.
About one in seven of the rest, in both directions, carries a mat to or from Light On Yoga: type `yoga`.

Every house has its own made-up couple. They go to Star Market, yoga or coffee, or for a walk, and come back home from it. One
house has a baby, one has a dog, and one has two dogs that walk in harnesses on a split leash: type `dogs`. Type `home` to see someone leave, and again once they are out of sight to see them come back.
`COUPLES` in both pages has the people, and `HOMES=0` turns this off.

Some people come out of the two side streets onto Dement, or turn off Dement into one. Type `turn` to see one come out, and again
to see one turn off. Now and then residents use them too, and a house close to one needs no crossing. `TURNS` in both pages is how often, a guess, and `TURNS=0` turns this off. The number of people who pass the
camera stays the same.

One regular walks without a shirt when it feels like 70 °F or more, and in a sleeveless shirt in the 60s. Type `shirt` to see him,
and again to see him change.

They also show the International Space Station while people in Huntsville can see it. The browser gets its orbit from
[wheretheiss.at](https://wheretheiss.at/) and calculates the rest. Type `iss` on either page to see the next pass.

## The infographics page

`/infographics` shows all posters, and `/infographics/<slug>` shows one, with its own link preview. `infographics.py` cuts the
preview out of the poster: the top with the headline, or the photo (`PHOTO_TOP`) on a poster with one photo.

The posters are pictures: a change of a number on the website does not change them. The costs in Seattle on the painted walkway
posters must agree with `site/index.html`.

### The poster that changes every day

`already-walking-here` shows the last seven full days, and says of which day it is. Nobody has to do anything:

1. The website asks the review page every two minutes for published pictures. The review page then compares the poster with the
   counts, and draws it again when they changed (`already_walking_here.py`, and `daily_posters` in `review.py`). So the new
   poster is there a few minutes after midnight, and also after a correction of a count.
2. The review page keeps it as `infographics/already-walking-here.<last day>.<digest>.png`. It is published without a check by a person: it has
   only counts that are already on the website.
3. The website uses the newest copy for the page, the list and the link preview.

When one of the seven days is missing, nobody was counted on foot, or the drawing fails, the last poster stays and the journal of the review page says why.
Without any copy, for example with sample data, the website shows the packaged pictures in `site/img/`.

To look at a change of the design:

```bash
nix build .#dement-street-traffic
curl -A test -o /tmp/history.json https://dementstreet.com/api/history
nix run nixpkgs#python3 -- result/lib/python3*/site-packages/dement_street_traffic/already_walking_here.py /tmp/history.json /tmp/poster.html
nix run nixpkgs#chromium -- /tmp/poster.html
```

### Add or change a poster

To add a poster:

1. Put two WebP pictures in `site/img/`: `infographic-<slug>.webp` (2400 x 3710) and `infographic-<slug>-small.webp` (600 x 928).
   A taller poster has its `height` in `infographics.py`, and its small picture is only the top.
2. Add a line to `INFOGRAPHICS` in `infographics.py`. The page shows the posters in that order. A poster with a `place` goes in the
   second group, for photos of the painted walkway.
3. Run the tests. They fail if a picture is missing or has another size.

To change a poster, use a new slug or tell people to reload: browsers and Cloudflare can keep the old picture for some hours.

## The wallpaper page

`site/wallpaper.html` is served at `/wallpaper`. It offers the [Android live wallpaper](../../dement-street-wallpaper/README.md),
which the host signs at each deploy (`--wallpaper-app`), and still pictures for iPhone. `wallpaper.py` makes the moving street
of the page and of the app from `site/weather.html`.

The pictures are `site/img/dement-street-day.png` and `dement-street-night.png` (1500 x 3251). The README of the app and the
picture for Nextdoor use them too. Make them again when the drawing changes. The time, the weather and the place of the space
station are fixed, so the result is always the same:

```bash
# Run in: packages/websites/dement-street-traffic, with bash and python3
W=src/dement_street_traffic
python3 $W/wallpaper.py $W/site/weather.html > /tmp/street.html
picture() { # name, time, scene, extra CSS
  sed "s|^let middle=720|Date.now=()=>Date.parse('$2');Math.random=()=>.37;&|; s|^sky();weather();.*|setScene($3);|; s|</style>|$4</style>|" \
    /tmp/street.html > "/tmp/$1.html"
  nix run nixpkgs#chromium -- --headless --force-prefers-reduced-motion --hide-scrollbars --virtual-time-budget=4000 \
    --force-device-scale-factor=3 --window-size=500,1200 --screenshot="/tmp/$1.png" "file:///tmp/$1.html"
  nix run nixpkgs#imagemagick -- "/tmp/$1.png" -crop 1500x3251+0+0 +repage "$W/site/img/$1.png"
}
phone='.hero{bottom:auto;height:1084px}#scene{bottom:141px;height:499px}#days{height:217px}'
picture dement-street-day 2026-12-26T18:00Z "{kind:'clear',feels:65}" "$phone"
picture dement-street-night 2026-12-28T11:55Z "{kind:'clear',feels:35}" \
  "$phone#iss{display:inline!important;transform:translate(600px,-20px)}"
```

`site/img/wallpaper-share.png` is the picture for Nextdoor and link previews. It contains the night picture. To make it again after a change of
that picture or of `share/wallpaper-share.html`:

```bash
# Run in: packages/websites/dement-street-traffic
nix run nixpkgs#chromium -- --headless --allow-file-access-from-files --hide-scrollbars --virtual-time-budget=8000 \
  --window-size=1200,1300 --screenshot=/tmp/share.png "file://$PWD/share/wallpaper-share.html"
nix run nixpkgs#imagemagick -- /tmp/share.png -crop 1200x1200+0+0 +repage src/dement_street_traffic/site/img/wallpaper-share.png
```

## The simulation page

`site/sidewalk-sim.html` is served at `/sidewalk-sim`. A visitor changes the money and the plan, and
[`sidewalk-sim`](../../sidewalk-sim/README.md) calculates how many homes can walk to a shop in each year. Its
[brief](../../sidewalk-sim/design/BRIEF.md) describes the requests and the answers.

`simulation.py` runs the command that `--simulation` names, as one process that stays open:

- It calculates one question at a time and remembers the last 200 answers. When the server starts, it calculates what the page asks first.
- A question that takes more than 40 seconds is stopped, and the visitor sees a message. Only extreme settings do this.
- More than 12 questions at the same time are refused, so that the other pages stay fast.
- `runs`, `seed` and `years` cannot be changed on the website: they only make the calculation longer or the answers different.

To try it, in the root of a checkout:

```bash
nix run .#dement-street-traffic -- --simulation "$(nix build --no-link --print-out-paths .#sidewalk-sim)/bin/sidewalk-sim"
```

When you import a new design, remove its sample answers (`data-samples` and `SAMPLES`), and keep the `<meta>` tags, the icons, and the
sentence in `compare()` that tells which order the plans follow. If `START` changes, change `FIRST_QUESTIONS` in `simulation.py` too.
The tests fail if they differ.

The page has its own copy of the map's background and of the addresses (`BACK` and `LOOK`), from the design. The blocks, homes and shops
come from the simulation. After a change of `data/network.json` there, check that they still fit.

`site/img/sidewalk-sim-preview.png` (1200 x 630) is the picture in link previews: a screenshot of the title and the map.

## The picture to share the street

`site/img/street-share.png` is a picture of the main page for Nextdoor, Reddit and flyers. It has numbers in it, so it gets old.
To make a new one, change the numbers in `share/street-share.html`, and then:

```bash
# Run in: packages/websites/dement-street-traffic, with bash
css='.hero{height:1200px}.hero .in,.bar{display:none}#scene{position:absolute;left:0;bottom:0;width:1200px;height:560px}#sun{display:none}'
sed "s|^sky();setInterval.*|Date.now=()=>Date.parse('2026-12-26T18:00Z');sky();|; s|^getWeather();.*||; s|</style>|$css</style>|" \
  src/dement_street_traffic/site/index.html > /tmp/street-scene.html
nix run nixpkgs#chromium -- --headless --force-prefers-reduced-motion --hide-scrollbars --virtual-time-budget=6000 \
  --window-size=1200,1300 --screenshot=/tmp/street-scene.png file:///tmp/street-scene.html
nix run nixpkgs#chromium -- --headless --allow-file-access-from-files --hide-scrollbars --virtual-time-budget=8000 \
  --window-size=1200,1300 --screenshot=/tmp/share.png "file://$PWD/share/street-share.html"
nix run nixpkgs#imagemagick -- /tmp/share.png -crop 1200x1200+0+0 +repage src/dement_street_traffic/site/img/street-share.png
```

## Findings: pictures for social media

A finding is one fact from the counts of one week, Monday to Sunday, as a square picture with a QR code and a text to post.
Examples are the busiest day, or how many cars went over the limit. The private review page lists them at `/social`. Nothing is public until a
person publishes it there. A published finding then has:

- a page, `/findings/<monday>/<name>`, for example `/findings/2026-12-21/busiest-day`. The QR code and the link preview use it;
- its picture, at the same address with `.png`;
- a place on `/findings`, the list of all of them.

Each picture has its own street behind it. On the review page a person chooses the weather, the time of day, and other people, dogs
and cars. `scene.py` opens the drawing of `site/index.html` with those choices in Chromium and takes a screenshot, in a few seconds.
A change of the drawing changes the pictures too. If it removes a place that `scene.py` needs, the tests fail.

Two of them explain an idea instead of a count: `painted_walkway` and `one_way` in `findings.py`. Each has three versions of its words,
with other numbers. `this_week` takes the next version each week, so the same idea can be posted again without being the same post.
Add a version to the list to have more. Their drawings are `WALKWAY` and `ONE_WAY` in `scene.py`; the one-way drawing is the one
of `site/index.html`. Costs and notes must agree with that page.

A week needs three full days of counts. A published finding keeps its numbers. The others follow the counts.

To add a kind of finding, write a function in `findings.py`, add it to `KINDS`, and add it to `test_every_kind_of_finding`.
`poster.py` draws up to three large numbers (`stats`), or bars. A headline that does not fit fails with `too long for the picture`.

## The icon

All pages use the street sign: `site/img/street-sign.svg` in a browser tab, and `site/img/touch-icon.png` (180 x 180) on the home screen of a
phone. The second one is the "Street sign" profile picture of the review page, made smaller.

## Pictures for the Facebook page

The private review page makes a banner and a profile picture at `/facebook`. A person chooses the words, the weather, the time and the
people, and downloads the picture. Nothing is stored or published.

`page_pictures.py` has the suggested words (`WORDS`) and draws the words and the street sign. `scene.py` draws the street:
`COVER` is the banner, `profile_view` the profile picture. To offer another person for the profile picture, add the name from
`FOLK` in `site/index.html` to `PROFILES` in both files.

## Files

All in `src/dement_street_traffic/`:

| File | Content |
| --- | --- |
| `site/index.html` | The traffic page: HTML, CSS, JavaScript and drawings |
| `site/driving-and-activity-by-state.csv` | The numbers behind the chart of the poster `cost-of-driving`, from America's Health Rankings. A test compares the correlation on the poster with this file |
| `site/weather.html` | The weather page, in the same form. It has its own copy of the moving street drawing |
| `site/wallpaper.html`, `wallpaper.py` | The wallpaper page, and the street without the forecast |
| `site/sidewalk-sim.html`, `simulation.py` | The simulation page, and the process that calculates its answers |
| `infographics.py`, `templates/infographics.html` | The posters, their page and their link previews |
| `already_walking_here.py` | Draws the poster of the last seven full days |
| `average_day.py` | Writes the average day for the Android wallpaper into `site/weather.html` |
| `sources.py` | The database query, and which objects count |
| `traffic.py` | Calculations: hours, speeds, time to the nearest car |
| `web.py` | Web server: the pages, `/api/history`, `/api/today`, and the published photos and findings |
| `findings.py`, `poster.py`, `scene.py` | The facts for social media, their pictures, and the street in them |
| `page_pictures.py` | The banner and the profile picture of the Facebook page |
| `review.py`, `cutout.py` | Private pages to check findings and car photos; a published photo has everything except the car blurred |
| `sample.json` | Made-up numbers, for a server without a database |

## Run and change it

```bash
nix run .#dement-street-traffic      # http://127.0.0.1:8095, with made-up numbers and a notice that says so
nix build .#dement-street-traffic    # runs the tests
```

`--database "dbname=frigate_events"` shows real data. The database must have the views of `frigate-event-recorder`.
The configuration of the server that hosts the website is not in this repository.
