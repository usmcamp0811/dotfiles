# Each assumption of the model that is not a knob. The model uses the constants of this file. ASSUMPTIONS.md shows them together with
# the knobs. After a change, write that file again: sidewalk-sim --assumptions > ASSUMPTIONS.md

const KINDS = [
    "measured" => "from records of real projects or an official index",
    "estimate" => "calculated from few or indirect records",
    "guess" => "no record found, or nobody looked yet",
    "choice" => "a decision about the question, not a fact",
]

const DESIGN_MONTHS = TriangularDist(4, 18, 9)
const CREW_FEET_PER_MONTH = LogNormal(log(1640), 0.25)
const PRICE_PER_FOOT = TriangularDist(65, 140, 88)
const QUICK_BUILD_MONTHS = TriangularDist(6, 15, 12)
const QUICK_BUILD_PRICE = TriangularDist(14, 140, 50)
const PROJECTS_PER_CREW = 24
const LONGEST_PROJECT = 1500.0
const COMPLETE = 0.9
const QUARTER_MILE = 1320.0

struct Assumption
    name::String
    value::Any
    unit::String
    kind::String
    basis::String
end

const ASSUMPTIONS = [
    "Concrete sidewalks" => [
        Assumption("Average price", PRICE_PER_FOOT, "dollars a foot", "measured", "Three bids of the 2023 contract are 91, 110 and 139 in dollars of 2026. The knob price_per_foot replaces it."),
        Assumption("Difference between projects", PROJECT_SCATTER, "times the average", "measured", "Scatter of 16 projects of 2018 and 2019."),
        Assumption("From money to construction", DESIGN_MONTHS, "months", "estimate", "One contract: approved in 2022, work began in spring 2023."),
        Assumption("Speed of a crew", CREW_FEET_PER_MONTH, "feet a month", "estimate", "One contract: 16,393 feet in about ten months."),
        Assumption("Longest project", LONGEST_PROJECT, "feet of street", "estimate", "Most projects of the city are shorter. The longest are 3,136 and 4,521 feet."),
        Assumption("Projects that one crew can have waiting", PROJECTS_PER_CREW, "", "guess", "About two years of work. Has an effect only with the knob crews."),
        Assumption("Chance that a city project is here", NEIGHBORHOOD_CHANCE, "", "estimate", "One of 26 known projects. The knob neighborhood_share replaces it."),
    ],
    "Painted walkways" => [
        Assumption("Price", QUICK_BUILD_PRICE, "dollars a foot", "estimate", "Four projects in Seattle and Oregon, none in Huntsville. The knob quick_build_price replaces it."),
        Assumption("From money to finished", QUICK_BUILD_MONTHS, "months", "estimate", "Seattle: 6, 12 and 12 months from planning to the end."),
        Assumption("Which block goes first", "most homes helped for each foot", "", "choice", "Homes that can walk now and could not before, and homes that get a way to a shop. After the street of the knob first_street."),
        Assumption("Upkeep", "while the block has no sidewalk", "", "choice", "The upkeep comes before new paint and new sidewalks. When the block gets its sidewalk, the upkeep ends."),
        Assumption("Removal of old paint", 0.0, "dollars", "guess", "Not in the model."),
        Assumption("Which streets fit", "at random, in the share of quick_build_fits", "", "guess", "The widths of the streets are not measured. Slope, drainage and parking are not in the model."),
        Assumption("A painted walkway counts like a sidewalk", "yes", "", "choice", "Only in the results with \"any space\". It is not as safe or as durable as a raised sidewalk."),
    ],
    "The map" => [
        Assumption("A block has a sidewalk", COMPLETE, "of one side", "choice", "38 feet of a usual block can be missing."),
        Assumption("Corners", "always passable", "", "guess", "Crosswalks and ramps are not in the data."),
        Assumption("A home is connected", "a sidewalk next to it, or across one street, leads to a block with a shop, restaurant or pharmacy", "", "choice", "The destinations are in data/network.json, from Overture Maps, without places that closed."),
        Assumption("A home on a corner", "counts on each street that meets there", "", "choice", "Also when the sidewalk is around the corner. Shops on a corner count the same way. tools/make_network.py finds the corners."),
        Assumption("One corner", "ends of streets less than 60 feet apart", "", "estimate", "Divided streets, and the traffic circles on Oshaughnessy Avenue."),
        Assumption("A home", "each address in a residential building, at most 130 feet from a street", "", "estimate", "Houses, duplexes, townhomes and row houses. Some sheds and shops count too. tools/make_network.py."),
        Assumption("Large apartment buildings", "on the map, but not in any total", "", "choice", "Stella at Five Points (352 apartments) and The Lofts at Dallas Mill (148). They would move the percentages too much. They also do not change which street goes first."),
        Assumption("Sidewalks of today", "map of the city of 2018, OpenStreetMap, and 29 corrected blocks", "", "estimate", "A sidewalk that was built later and that nobody corrected is missing."),
        Assumption("Shops near a project", QUARTER_MILE, "feet", "measured", "The city's sidewalk score of 2020 uses a quarter of a mile."),
    ],
    "The city" => [
        Assumption("First money", "October 2026", "", "choice", "The start of fiscal 2027. Then each October."),
        Assumption("Unknown parts of the city's score", "random", "", "guess", "Property, utilities and slope of each street are not published."),
        Assumption("Projects in other neighborhoods", "cost and size like the known projects", "", "estimate", "26 projects of 2018, 2019 and 2023."),
        Assumption("Other builders", "none", "", "guess", "Sidewalks of developers and of street resurfacing are not in the model. They can make it faster."),
        Assumption("Shops and homes", "stay as they are", "", "guess", "No new homes or shops in all the years."),
    ],
]

number(x) = isinteger(x) ? replace(string(round(Int, x)), r"(?<=\d)(?=(\d{3})+$)" => ",") : string(round(x; digits = 2))
describe(x::Real) = number(x)
describe(x::AbstractString) = x
describe(::Nothing) = "not set"
describe(d::TriangularDist) = "$(number(minimum(d))) to $(number(maximum(d))), most likely $(number(mode(d)))"
describe(d::Distribution) = "$(number(round(quantile(d, 0.1); sigdigits = 2))) to $(number(round(quantile(d, 0.9); sigdigits = 2))) in 8 of 10 cases"

"The page ASSUMPTIONS.md: all knobs and all fixed assumptions, with their basis."
function assumptions_page()
    row(cells...) = "| " * join(cells, " | ") * " |"
    value(x, unit) = strip(describe(x) * " " * unit)
    lines = [
        "# Assumptions of the sidewalk simulation", "",
        "All assumptions in one place. The program writes this page from the values that it uses, so do not edit it by hand:",
        "change `src/knobs.jl` or `src/assumptions.jl`, and run `sidewalk-sim --assumptions > ASSUMPTIONS.md`. A test compares the two.", "",
        "| Kind | Meaning |", "| --- | --- |",
    ]
    append!(lines, [row("**$kind**", meaning) for (kind, meaning) in KINDS])
    append!(lines, ["", "The real projects behind these numbers, with links, are in [data/evidence.json](data/evidence.json).", "",
        "## Settings that a visitor can change", "", "| Setting | Usual value | Kind | Basis |", "| --- | --- | --- | --- |"])
    append!(lines, [row("$(k.label) (`$(k.name)`)", value(k.default == "" ? "none" : k.default, k.default === nothing ? "" : k.unit), k.kind, k.basis) for k in KNOBS])
    for (title, assumptions) in ASSUMPTIONS
        append!(lines, ["", "## $title", "", "| Assumption | Value | Kind | Basis |", "| --- | --- | --- | --- |"])
        append!(lines, [row(a.name, value(a.value, a.unit), a.kind, a.basis) for a in assumptions])
    end
    return join(lines, "\n") * "\n"
end
