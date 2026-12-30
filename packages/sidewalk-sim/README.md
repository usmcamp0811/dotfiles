# Sidewalk simulation

How many years, and how much money, until the homes of Five Points and the Mill District in Huntsville, Alabama have a sidewalk
that leads to a shop? This is a discrete-event simulation of the city's sidewalk program, in Julia. A page on
[dementstreet.com](https://dementstreet.com) will use it later.

It is a model, not a promise by the city. Read "Limits" before you quote a number.

## What counts as done

- A street needs a sidewalk on **one** side. A home across the street from it counts as served. The knob `sides` can ask for two.
- A home is **connected** when its block has a sidewalk and an unbroken line of such blocks leads to a block with a shop, a
  restaurant or a pharmacy. Crossing at a corner is allowed.
- A block is complete when at least 90 percent of one side has a sidewalk.

## Run it

```sh
echo '{}' | nix run "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#sidewalk-sim" > answer.json
```

`{}` asks with the usual settings. Each line of the input is one question, and each line of the output is one answer:

```sh
echo '{"budget": 5000000, "first_street": "Dement Street Northeast"}' | sidewalk-sim
sidewalk-sim --knobs   # all settings: label, unit, range, usual value, and where that value comes from
```

A wrong setting gives `{"error": "..."}`. The first run compiles the model into `~/.julia`; later runs start faster.

In the answer, `low`, `middle` and `high` are the 10th, 50th and 90th percentiles of the runs. A year is `null` when that part of the
runs did not finish in the time that `years` allows. `blocks` has one entry for each block, in the order of `data/network.json`: that
is what a map needs.

## How it works

Each run is one possible future. Each October:

1. The city gets its budget. It pays for projects in the whole city, one after the other. Each has a small chance to be in this
   neighborhood. Money for this neighborhood only (`neighborhood_fund`) goes to the next project here.
2. A project here is a line of neighboring blocks of one street, at most 1,500 feet. `policy` selects which one is next.
3. A project needs months of design and bids, and then it is built. With the knob `crews`, it also waits for a free crew, and the city
   starts no more projects than the crews can do in about two years.

Money that is not enough for the next project waits for the next year. Painted walkways with posts (`quick_build_fund`) are separate:
their fund pays the upkeep first, and a block leaves that list when it has its concrete.

| File | Contents |
| --- | --- |
| `src/network.jl` | Blocks, corners, and which homes can walk to a shop |
| `src/evidence.jl` | Probability distributions from `data/evidence.json` |
| `src/knobs.jl` | The settings: ranges, usual values and their basis |
| `src/program.jl` | One run: money, projects, design, crews |
| `src/results.jl` | Many runs and their summary |
| `data/evidence.json` | Costs and lengths of real projects, with sources |
| `data/network.json` | The map, made by `tools/make_network.py` |

To add a knob, add a line to `KNOBS` in `src/knobs.jl`, use `s.<name>` in `src/program.jl`, and add a test.

## Where the numbers come from

| Number | Basis |
| --- | --- |
| Price of a foot | Measured: three bids of the 2023 contract, in dollars of 2026 |
| Difference between projects | Measured: 16 projects of 2018 and 2019 |
| Growth of prices | Measured: FHWA construction cost index |
| Chance that a project is here | Little evidence: 1 of 26 known projects (Stevens Avenue) |
| City money for new sidewalks | Estimate: miles planned for 2025, at the price of 2023 |
| Speed of a crew | Estimate: one contract, about ten months |
| Design time | Estimate: one contract |
| Design and inspection cost, growth of the budget, time for a painted walkway | Assumption |

## The map data

Streets are from OpenStreetMap (© OpenStreetMap contributors, ODbL). Buildings and places are from the Overture Maps Foundation. The
sidewalks are those of the posters on dementstreet.com:

- the "Existing Sidewalks" of the City of Huntsville, from the [map of its Five Points area plan](http://bigpicturehuntsville.com/wp-content/uploads/2019/08/NE_FivePoints_AreaSWGW_Trails-James-C.pdf), made in July 2018,
- sidewalks of OpenStreetMap,
- corrections by a neighbor on 23 blocks (December 2026). They include Stevens Avenue, which the city built with the 2023 contract.

`tools/make_network.py` needs Python and a directory with these files. They are not in this repository:

| File | Contents |
| --- | --- |
| `osm.json` | Overpass: all streets with their nodes, box 34.733,-86.587,34.755,-86.554 |
| `bld.json`, `plc.json` | Overture buildings and places in the same area, from DuckDB. The script shows the fields. |
| `3-sidewalks-as-drawn-on-posters.geojson` | The export of the posters' map: a line for each stretch, with `street` and `status` |

```sh
python3 tools/make_network.py INPUT > data/network.json
```

To correct one block, change the export and run the script again.

## Limits

- **The sidewalks are mostly from a map of 2018.** Sidewalks that were built later are missing, except on the corrected blocks.
  The sidewalk layer of the city's map server would be better.
- Homes are buildings of the size of a house, near a street. A few are sheds or shops, and apartments are left out.
- The price is for each foot of street in the 2023 contract. Stevens Avenue got two sidewalks, so one can be cheaper than that.
- Curbs, drainage, trees, walls and property that the city must buy are only in the differences between projects.
- Sidewalks that developers build, or that come with the resurfacing of a street, are not in the model. Both can make it faster.
- The city's score has parts that nobody published for each street (property, utilities, slope). Here they are random.

## Test

The build runs the tests:

```sh
nix build "git+https://gitlab.com/usmcamp0811/dotfiles.git?ref=nixos#sidewalk-sim"
```

They compare the model with a calculation by hand and with the feet that the city says it builds each year.
