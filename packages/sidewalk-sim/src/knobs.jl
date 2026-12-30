# The settings that a visitor can change. The website makes its controls from KNOBS, so a new knob needs a line here only.

struct Knob
    name::String
    label::String
    unit::String
    default::Any
    range::Any  # (lowest, highest) or a list of choices
    kind::String  # measured, estimate, guess or choice: see KINDS in assumptions.jl
    basis::String  # where the default comes from
end

const POLICIES = ["city_score", "homes_per_dollar", "random"]

const PLANS = ["sidewalks", "paint", "paint_first", "split"]

const KNOBS = [
    Knob("budget", "City money for new sidewalks", "dollars a year", 1.6e6, (2e5, 1.5e7),
        "estimate", "Estimate: 3.2 miles were planned for fiscal 2025, at the price of the 2023 contract. The city does not publish the sidewalk part. In fiscal 2027, greenways and sidewalks together are 15 million."),
    Knob("budget_growth", "Growth of that money", "percent a year", 5.0, (0.0, 15.0), "guess", "Assumption: it keeps up with prices."),
    Knob("neighborhood_share", "Chance that a city project is in this neighborhood", "percent", nothing, (0.0, 100.0),
        "estimate", "Not set: from the record, 1 of 26 known projects, see NEIGHBORHOOD_CHANCE."),
    Knob("neighborhood_fund", "Extra money for this neighborhood only", "dollars a year", 0.0, (0.0, 5e6), "choice", "None today."),
    Knob("plan", "What the extra money pays for", "", "sidewalks", PLANS, "choice",
        "sidewalks: only concrete. paint: only painted walkways. paint_first: paint all gaps, then replace the paint with concrete. split: both at the same time."),
    Knob("paint_share", "Part of the extra money for paint, in the plan split", "percent", 50.0, (0.0, 100.0), "choice", "Half and half."),
    Knob("price_per_foot", "Average price of a sidewalk", "dollars a foot", nothing, (30.0, 300.0),
        "measured", "Not set: each run draws it between 65 and 140, most likely 88. The three bids of 2023 are 91, 110 and 139 in dollars of 2026."),
    Knob("soft_costs", "Survey, design and inspection", "percent of construction", 15.0, (0.0, 50.0), "guess", "Assumption, usual for small projects."),
    Knob("inflation", "Growth of construction prices", "percent a year", 5.0, (0.0, 12.0), "measured", "FHWA index, 2003 to 2026: 5.1 percent a year."),
    Knob("sides", "Sides of the street", "", 1, [1, 2], "choice", "One side is enough to walk, also with 2: the second side only adds cost and time. The city's rules for new streets ask for two."),
    Knob("policy", "Which project goes first", "", "city_score", POLICIES, "choice", "The city's score of 2020. What it needs and nobody published is random."),
    Knob("first_street", "Street that goes before the others", "", "", ["", "Dement Street Northeast"], "choice", "None today."),
    Knob("crews", "Crews that build sidewalks for the city", "", nothing, (1, 10),
        "guess", "Not set: as many as the money pays for. One contractor does one project at a time (contract of 2023), but the city can sign more contracts."),
    Knob("quick_build_price", "Price of a painted walkway with posts", "dollars a foot", nothing, (5.0, 600.0),
        "estimate", "Not set: each run draws it between 14 and 140, most likely 50. Yachats, Oregon estimated 14. Three projects in Seattle are 94, 99 and 138 in dollars of 2026, and its usual range is 50 to 100."),
    Knob("quick_build_fits", "Streets that are wide enough for a painted walkway", "percent", 100.0, (0.0, 100.0),
        "guess", "Assumption: nobody measured all the streets. A street that is too narrow waits for concrete."),
    Knob("quick_build_upkeep", "Upkeep of a painted walkway", "dollars a foot each year", 1.5, (0.0, 20.0), "estimate",
        "New posts: 0.36 to 0.87 in Virginia (Virginia Transportation Research Council, 2026). Posts and curbs: about 1 Canadian dollar, material only, in a plan of Halifax (2018). The rest is for paint, about each second year."),
    Knob("years", "Years to look ahead", "years", 60, (10, 100), "choice", "Long enough for most plans."),
    Knob("runs", "Number of runs", "", 300, (20, 2000), "choice", "More runs give smoother results and take longer."),
    Knob("seed", "Start of the random numbers", "", 1, (1, 1_000_000), "choice", "The same number gives the same results."),
]

const MAY_BE_UNSET = ("neighborhood_share", "price_per_foot", "crews", "quick_build_price")

function check(knob::Knob, value)
    if value === nothing && knob.name in MAY_BE_UNSET
        return nothing
    elseif knob.range isa Vector
        value in knob.range && !(value isa Bool) && return value  # true == 1 in Julia
        throw(ArgumentError("$(knob.name) must be one of $(join(repr.(knob.range), ", ")), not $(repr(value))"))
    elseif !(value isa Real) || value isa Bool || !(knob.range[1] <= value <= knob.range[2])
        throw(ArgumentError("$(knob.name) must be a number from $(knob.range[1]) to $(knob.range[2]), not $(repr(value))"))
    elseif knob.range[1] isa Int
        isinteger(value) || throw(ArgumentError("$(knob.name) must be a whole number, not $value"))
        return Int(value)
    end
    return Float64(value)
end

"The settings of one question as a NamedTuple. An unknown name or a wrong value is an ArgumentError."
function settings(chosen::AbstractDict)
    unknown = setdiff(string.(keys(chosen)), [k.name for k in KNOBS])
    isempty(unknown) || throw(ArgumentError("unknown setting: $(join(sort(unknown), ", "))"))
    return NamedTuple(Symbol(k.name) => check(k, get(chosen, k.name, k.default)) for k in KNOBS)
end
