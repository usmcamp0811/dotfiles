# Page: "How long until we're connected?"

A page for dementstreet.com. A visitor changes a few settings and sees how many years and how much money it takes until the homes of
Five Points and the Mill District can walk to a shop, on sidewalks or on painted walkways. A simulation on the server calculates the
answers. You make the page only.

The server part does not exist yet: the simulation is not connected to the website. Until then, the page uses the sample files.

Latest version of these files: https://gitlab.com/usmcamp0811/dotfiles/-/tree/nixos/packages/sidewalk-sim/design. In that repository,
`map.json` is `data/network.json`, and `ASSUMPTIONS.md` is one directory up.

## The story to show

One yearly amount of money, four plans (`plan`):

| Value | Name on the page |
| --- | --- |
| `sidewalks` | Sidewalks only |
| `paint` | Paint only |
| `paint_first` | Paint now, sidewalks later |
| `split` | Some of each |

**The main measure is homes connected**: homes with an unbroken way to a shop, by sidewalk or paint.

## What the page needs

1. **A short answer at the top**, in words, for the current settings: percent of homes connected in 5 and 10 years, the year when all
   are connected, and the money spent.
2. **The map**, in the style of the poster "The shops are right there". A year slider with a play button. For each block:
   - it has a sidewalk today,
   - it has a painted walkway by this year,
   - it has a new sidewalk by this year,
   - nothing yet.
   Homes change color when one of their blocks has a way to walk. Shops are dots.
3. **A line chart** of homes connected for each year, with the likely range as a band. All four plans together, the chosen one strong.
4. **The money** for each year so far: paint, upkeep of the paint, sidewalks from the extra money, sidewalks from the city's program.
5. **The controls.** In view: `neighborhood_fund`, `plan`, `paint_share` (only with the plan `split`), `quick_build_price`, `sides`,
   `first_street`. Behind "Advanced": the others, without `runs`, `seed` and `years`. Labels, units, ranges and usual values are in
   `knobs.json`. A slider for money can stop at 1 million with a way to type more.
6. **"What we assumed"**: a table made from `knobs.json`, with a mark for measured, estimate, guess and choice, and a link to the full
   page: https://gitlab.com/usmcamp0811/dotfiles/-/blob/nixos/packages/sidewalk-sim/ASSUMPTIONS.md

## How the page gets its data

    POST /sidewalk-sim          body: {"neighborhood_fund": 300000, "plan": "paint_first"}
    GET  /sidewalk-sim/knobs    the content of knobs.json
    GET  /sidewalk-sim/map      the content of map.json

- Send only the settings that the visitor changed. The server uses the usual values for the rest.
- An answer usually takes about a second, and longer with a limited number of crews. Wait until the visitor stops moving a
  control, keep the old result visible, and show that a new one is on its way. Ignore an answer that comes after a newer question.
- For the chart with four plans, ask four times with the same settings and the same `seed`. Ask for the chosen plan first.
- A wrong setting gives `answer-error.json`. Show its text.
- If the server does not answer, say so. Never show the sample files or made-up numbers on the real page.
- Keep the settings in the address of the page, so that a visitor can share a result.

The `answer-*.json` files are real answers. Use them to design.

| File | Question |
| --- | --- |
| `answer-today.json` | `{}`: no extra money |
| `answer-sidewalks.json`, `-paint`, `-paint_first`, `-split` | 300,000 dollars a year, with this `plan` |
| `answer-two_sides.json` | 300,000 dollars a year, `paint_first`, `sides` 2 |
| `answer-dement_first.json` | 300,000 dollars a year, `paint_first`, `first_street` "Dement Street Northeast" |
| `answer-error.json` | A wrong setting |

The page opens at 300,000 dollars a year with `paint_first` and `policy` "homes_per_dollar", so that sidewalks and paint follow the same
order. The samples have the usual `policy`, "city_score". The visitor must see that nobody has promised this money, and a button
shows no extra money. Keep the line of `answer-today.json` in the chart as "Today's pace". Without extra money, all four plans are the same.

Put all the requests in one small function, so that it can use the files now and the server later.

## The answer

- `low`, `middle`, `high`: 8 of 10 simulated futures are between `low` and `high`.
- `years`: a list of 61 dates. 2026.75 is October 2026. All lists "for each year" have the same order.
- `homes_connected_by_any_space`: for each year, the part of the homes (0 to 1) that are connected by sidewalk or paint. **The main line.**
- `homes_connected`: the same, by sidewalks only.
- `finished.all_connected_by_any_space`, `finished.all_connected`: the year when all homes that can be connected are connected.
  `null` means "not in the next 60 years". `share_finished` is the part of the futures that got there.
- `paid`: for each year, the total dollars until then. `paint`, `paint_upkeep` and `extra_sidewalks` come from the extra money, and
  `extra_total` is their sum. `city_sidewalks` comes from the city's program, and `total` is everything. Use the totals from here with
  their ranges: the middle values of the parts do not add up to the middle of the total.
- `cost_of_all`, `cost_of_all_walkways`: dollars to build all missing sidewalks, or to paint all gaps once.
- `today`: the homes now. "All" means `homes_that_can_be_connected`: today that is each of the 972 homes.
- `blocks`: 183 entries in the same order as `blocks` in `map.json`. **Draw the map from `typical`**: the one simulated future that is
  nearest to the middle of all of them, in all years. It agrees with the main line within a few points, for each year of the slider.
  - `typical.sidewalk`: the year of the sidewalk. `typical.any_space`: the year of the first way to walk, sidewalk or paint. If it is
    earlier than `sidewalk`, the block has paint in between. `typical.connected`: the year when there is an unbroken way to a shop.
    `null` means not in the next 60 years. `2026.8` (the start) means today.
  - `sidewalk`, `any_space`, `connected`: the same three with `low`, `middle` and `high` over all futures. Use them for the details of
    one block ("a sidewalk around 2039, likely 2034 to 2047"). A map of the middle years of all blocks does not agree with the headline.
  - Label the map "One typical future".
- With `sides` 2, a block with one sidewalk already counts as walkable. The second side only adds cost and time.
  `finished.all_built` is the year when each block has as many sides as asked.
- All money is in dollars of 2026.

`map.json`: `blocks[].line` is a list of [longitude, latitude]. `left` and `right` are the parts of each side with a sidewalk today,
seen along the line. `homes` are [longitude, latitude, number of the nearest block, numbers of all blocks where the home can start,
number of homes in the building]. `apartments` are the same, with a name at the end: large buildings that are on the map but in no total.
`destinations` are [longitude, latitude, name, kind, number of the nearest block, numbers of all its blocks]. Blocks count from 1. A home
is connected in the year of its earliest block: a home on a corner has more than one.

## Rules

- Say near the top: "This is a simulation, not a city plan."
- Always show a year or a cost with its range, or with "about".
- Do not claim fewer injuries, more sales or more safety. The simulation does not calculate them.
- Say that painted walkways are not as safe or as durable as a raised sidewalk.
- Say near the paint price that it comes from other cities, and that nobody has a price for Huntsville yet.
- Do not name a council member.
- Credit under the map: the text in `credit` of `map.json`.
- It must work on a phone: the map and the main controls first, no sideways scrolling, controls big enough for a thumb. Changing a
  setting must not move the page.
- It must work with a keyboard and a screen reader. Do not show a state by color only.
- One HTML file with its own CSS and JavaScript, no outside scripts or map tiles. Same fonts, colors and header as dementstreet.com.
