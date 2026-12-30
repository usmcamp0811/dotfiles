# Assumptions of the sidewalk simulation

All assumptions in one place. The program writes this page from the values that it uses, so do not edit it by hand:
change `src/knobs.jl` or `src/assumptions.jl`, and run `sidewalk-sim --assumptions > ASSUMPTIONS.md`. A test compares the two.

| Kind | Meaning |
| --- | --- |
| **measured** | from records of real projects or an official index |
| **estimate** | calculated from few or indirect records |
| **guess** | no record found, or nobody looked yet |
| **choice** | a decision about the question, not a fact |

The real projects behind these numbers, with links, are in [data/evidence.json](data/evidence.json).

## Settings that a visitor can change

| Setting | Usual value | Kind | Basis |
| --- | --- | --- | --- |
| City money for new sidewalks (`budget`) | 1,600,000 dollars a year | estimate | Estimate: 3.2 miles were planned for fiscal 2025, at the price of the 2023 contract. The city does not publish the sidewalk part. In fiscal 2027, greenways and sidewalks together are 15 million. |
| Growth of that money (`budget_growth`) | 5 percent a year | guess | Assumption: it keeps up with prices. |
| Chance that a city project is in this neighborhood (`neighborhood_share`) | not set | estimate | Not set: from the record, 1 of 26 known projects, see NEIGHBORHOOD_CHANCE. |
| Extra money for this neighborhood only (`neighborhood_fund`) | 0 dollars a year | choice | None today. |
| What the extra money pays for (`plan`) | sidewalks | choice | sidewalks: only concrete. paint: only painted walkways. paint_first: paint all gaps, then replace the paint with concrete. split: both at the same time. |
| Part of the extra money for paint, in the plan split (`paint_share`) | 50 percent | choice | Half and half. |
| Average price of a sidewalk (`price_per_foot`) | not set | measured | Not set: each run draws it between 65 and 140, most likely 88. The three bids of 2023 are 91, 110 and 139 in dollars of 2026. |
| Survey, design and inspection (`soft_costs`) | 15 percent of construction | guess | Assumption, usual for small projects. |
| Growth of construction prices (`inflation`) | 5 percent a year | measured | FHWA index, 2003 to 2026: 5.1 percent a year. |
| Sides of the street (`sides`) | 1 | choice | One side is enough to walk, also with 2: the second side only adds cost and time. The city's rules for new streets ask for two. |
| Which project goes first (`policy`) | city_score | choice | The city's score of 2020. What it needs and nobody published is random. |
| Street that goes before the others (`first_street`) | none | choice | None today. |
| Crews that build sidewalks for the city (`crews`) | not set | guess | Not set: as many as the money pays for. One contractor does one project at a time (contract of 2023), but the city can sign more contracts. |
| Price of a painted walkway with posts (`quick_build_price`) | not set | estimate | Not set: each run draws it between 14 and 140, most likely 50. Yachats, Oregon estimated 14. Three projects in Seattle are 94, 99 and 138 in dollars of 2026, and its usual range is 50 to 100. |
| Streets that are wide enough for a painted walkway (`quick_build_fits`) | 100 percent | guess | Assumption: nobody measured all the streets. A street that is too narrow waits for concrete. |
| Upkeep of a painted walkway (`quick_build_upkeep`) | 1.5 dollars a foot each year | estimate | New posts: 0.36 to 0.87 in Virginia (Virginia Transportation Research Council, 2026). Posts and curbs: about 1 Canadian dollar, material only, in a plan of Halifax (2018). The rest is for paint, about each second year. |
| Years to look ahead (`years`) | 60 years | choice | Long enough for most plans. |
| Number of runs (`runs`) | 300 | choice | More runs give smoother results and take longer. |
| Start of the random numbers (`seed`) | 1 | choice | The same number gives the same results. |

## Concrete sidewalks

| Assumption | Value | Kind | Basis |
| --- | --- | --- | --- |
| Average price | 65 to 140, most likely 88 dollars a foot | measured | Three bids of the 2023 contract are 91, 110 and 139 in dollars of 2026. The knob price_per_foot replaces it. |
| Difference between projects | 0.41 to 1.8 in 8 of 10 cases times the average | measured | Scatter of 16 projects of 2018 and 2019. |
| From money to construction | 4 to 18, most likely 9 months | estimate | One contract: approved in 2022, work began in spring 2023. |
| Speed of a crew | 1,200 to 2,300 in 8 of 10 cases feet a month | estimate | One contract: 16,393 feet in about ten months. |
| Longest project | 1,500 feet of street | estimate | Most projects of the city are shorter. The longest are 3,136 and 4,521 feet. |
| Projects that one crew can have waiting | 24 | guess | About two years of work. Has an effect only with the knob crews. |
| Chance that a city project is here | 0.01 to 0.11 in 8 of 10 cases | estimate | One of 26 known projects. The knob neighborhood_share replaces it. |

## Painted walkways

| Assumption | Value | Kind | Basis |
| --- | --- | --- | --- |
| Price | 14 to 140, most likely 50 dollars a foot | estimate | Four projects in Seattle and Oregon, none in Huntsville. The knob quick_build_price replaces it. |
| From money to finished | 6 to 15, most likely 12 months | estimate | Seattle: 6, 12 and 12 months from planning to the end. |
| Which block goes first | most homes helped for each foot | choice | Homes that can walk now and could not before, and homes that get a way to a shop. After the street of the knob first_street. |
| Upkeep | while the block has no sidewalk | choice | The upkeep comes before new paint and new sidewalks. When the block gets its sidewalk, the upkeep ends. |
| Removal of old paint | 0 dollars | guess | Not in the model. |
| Which streets fit | at random, in the share of quick_build_fits | guess | The widths of the streets are not measured. Slope, drainage and parking are not in the model. |
| A painted walkway counts like a sidewalk | yes | choice | Only in the results with "any space". It is not as safe or as durable as a raised sidewalk. |

## The map

| Assumption | Value | Kind | Basis |
| --- | --- | --- | --- |
| A block has a sidewalk | 0.9 of one side | choice | 38 feet of a usual block can be missing. |
| Corners | always passable | guess | Crosswalks and ramps are not in the data. |
| A home is connected | a sidewalk next to it, or across one street, leads to a block with a shop, restaurant or pharmacy | choice | The destinations are in data/network.json, from Overture Maps, without places that closed. |
| A home on a corner | counts on each street that meets there | choice | Also when the sidewalk is around the corner. Shops on a corner count the same way. tools/make_network.py finds the corners. |
| One corner | ends of streets less than 60 feet apart | estimate | Divided streets, and the traffic circles on Oshaughnessy Avenue. |
| A home | each address in a residential building, at most 130 feet from a street | estimate | Houses, duplexes, townhomes and row houses. Some sheds and shops count too. tools/make_network.py. |
| Large apartment buildings | on the map, but not in any total | choice | Stella at Five Points (352 apartments) and The Lofts at Dallas Mill (148). They would move the percentages too much. They also do not change which street goes first. |
| Sidewalks of today | map of the city of 2018, OpenStreetMap, and 29 corrected blocks | estimate | A sidewalk that was built later and that nobody corrected is missing. |
| Shops near a project | 1,320 feet | measured | The city's sidewalk score of 2020 uses a quarter of a mile. |

## The city

| Assumption | Value | Kind | Basis |
| --- | --- | --- | --- |
| First money | October 2026 | choice | The start of fiscal 2027. Then each October. |
| Unknown parts of the city's score | random | guess | Property, utilities and slope of each street are not published. |
| Projects in other neighborhoods | cost and size like the known projects | estimate | 26 projects of 2018, 2019 and 2023. |
| Other builders | none | guess | Sidewalks of developers and of street resurfacing are not in the model. They can make it faster. |
| Shops and homes | stay as they are | guess | No new homes or shops in all the years. |
