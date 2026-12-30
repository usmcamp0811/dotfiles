# The settings that a visitor can change. The website makes its controls from KNOBS, so a new knob needs a line here only.

struct Knob
    name::String
    label::String
    unit::String
    default::Any
    range::Any  # (lowest, highest) or a list of choices
    basis::String  # where the default comes from
end

const POLICIES = ["city_score", "homes_per_dollar", "random"]

const KNOBS = [
    Knob("budget", "City money for new sidewalks", "dollars a year", 1.6e6, (2e5, 1.5e7),
        "Estimate: 3.2 miles were planned for fiscal 2025, at the price of the 2023 contract. The city does not publish the sidewalk part. In fiscal 2027, greenways and sidewalks together are 15 million."),
    Knob("budget_growth", "Growth of that money", "percent a year", 5.0, (0.0, 15.0), "Assumption: it keeps up with prices."),
    Knob("neighborhood_share", "Chance that a city project is in this neighborhood", "percent", nothing, (0.0, 100.0),
        "Not set: from the record, 1 of 26 known projects, see NEIGHBORHOOD_CHANCE."),
    Knob("neighborhood_fund", "Extra money for this neighborhood only", "dollars a year", 0.0, (0.0, 5e6), "None today."),
    Knob("price_per_foot", "Average price of a sidewalk", "dollars a foot", nothing, (30.0, 300.0),
        "Not set: each run draws it between 65 and 140, most likely 88. The three bids of 2023 are 91, 110 and 139 in dollars of 2026."),
    Knob("soft_costs", "Survey, design and inspection", "percent of construction", 15.0, (0.0, 50.0), "Assumption, usual for small projects."),
    Knob("inflation", "Growth of construction prices", "percent a year", 5.0, (0.0, 12.0), "FHWA index, 2003 to 2026: 5.1 percent a year."),
    Knob("sides", "Sides of the street", "", 1, [1, 2], "One side is enough to walk. The city's rules for new streets ask for two."),
    Knob("policy", "Which project goes first", "", "city_score", POLICIES, "The city's score of 2020. What it needs and nobody published is random."),
    Knob("first_street", "Street that goes before the others", "", "", ["", "Dement Street Northeast"], "None today."),
    Knob("crews", "Crews that build sidewalks for the city", "", nothing, (1, 10),
        "Not set: as many as the money pays for. One contractor does one project at a time (contract of 2023), but the city can sign more contracts."),
    Knob("quick_build_fund", "Money for painted walkways with posts", "dollars a year", 0.0, (0.0, 1e6), "None today."),
    Knob("quick_build_price", "Price of a painted walkway with posts", "dollars a foot", 80.0, (10.0, 600.0),
        "The lane of 26,000 dollars on one block of NE 110th Street, Seattle. Seattle's average is 100,000 to 200,000 dollars a block of 330 feet (2023)."),
    Knob("quick_build_upkeep", "Upkeep of a painted walkway", "percent of its price a year", 15.0, (0.0, 50.0),
        "Virginia Transportation Research Council, 2026: 3 to 27 percent in the first year."),
    Knob("years", "Years to look ahead", "years", 60, (10, 100), ""),
    Knob("runs", "Number of runs", "", 300, (20, 2000), "More runs give smoother results and take longer."),
    Knob("seed", "Start of the random numbers", "", 1, (1, 1_000_000), "The same number gives the same results."),
]

const MAY_BE_UNSET = ("neighborhood_share", "price_per_foot", "crews")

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
