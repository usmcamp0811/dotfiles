# What the records of the city say, from data/evidence.json. Money is in dollars of 2026 unless a name says otherwise.

include_dependency(joinpath(DATA, "evidence.json"))  # compile again when the file changes
const EVIDENCE = JSON.parsefile(joinpath(DATA, "evidence.json"))

"Prices of this year in dollars of 2026."
to_2026(year) = EVIDENCE["price_index"]["2026"] / EVIDENCE["price_index"][string(year)]

const PAST_PROJECTS = [(feet = Float64(p["feet"]), per_foot = p["cost"] / p["feet"] * to_2026(p["year"])) for p in EVIDENCE["projects"]]

const CONTRACT = EVIDENCE["contract_2023"]
const CONTRACT_FEET = Float64.(CONTRACT["feet"])
const BIDS_PER_FOOT = [bid / sum(CONTRACT_FEET) * to_2026(2023) for bid in CONTRACT["bids"]]

"How much one project differs from the average price: the scatter of the projects of 2018 and 2019, with a mean of 1."
const PROJECT_SCATTER = let logs = log.([p.per_foot for p in PAST_PROJECTS])
    LogNormal(-var(logs) / 2, std(logs))
end

"Lengths of the city's projects, for the projects in other neighborhoods."
const PROJECT_FEET = [[p.feet for p in PAST_PROJECTS]; CONTRACT_FEET]

"""
The chance that the city's next project is in this neighborhood. One of the 26 projects whose place we know (12 in 2018, 4 in 2019, 10
in 2023) was: Stevens Avenue. One in 26 is little evidence, so each run draws the chance from a Beta distribution (Jeffreys prior).
"""
const NEIGHBORHOOD_CHANCE = let ours = CONTRACT["in_neighborhood"], all = length(PROJECT_FEET)
    Beta(ours + 0.5, all - ours + 0.5)
end
