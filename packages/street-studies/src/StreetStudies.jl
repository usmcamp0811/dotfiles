"What the studies share: the counts of the camera, the calendar, and the few statistical methods that they use."
module StreetStudies

using Combinatorics, Dates, Distributions, HypothesisTests, JSON, Statistics

export Day, load_days, is_closed, north_share, permutation_test, share_interval, smallest_count_that_rejects, chance_to_reject, cars_needed
export percent, points, p_value

const DATA = joinpath(@__DIR__, "..", "data")

"One full day of the camera. `north` and `south` count only the cars with a measured speed, so they add up to less than `cars`."
struct Day
    date::Date
    cars_by_hour::Vector{Int}
    people_by_hour::Vector{Int}
    north::Int
    south::Int
end

"The full days in the saved counts. Days that the camera saw only in part are left out."
function load_days(path = joinpath(DATA, "days.json"))
    saved = JSON.parsefile(path)
    [Day(Date(d["date"]), d["car"], d["person"], d["timed"]["northbound"], d["timed"]["southbound"])
     for d in saved["days"] if !(d["date"] in saved["incomplete"])]
end

north_share(day::Day) = day.north / (day.north + day.south)

"Federal holidays in the time of the studies. Add the next ones here."
const HOLIDAYS = [Date(2026, 12, 25), Date(2027, 1, 1), Date(2027, 1, 18), Date(2027, 2, 15), Date(2027, 5, 31)]

is_closed(date::Date) = dayofweek(date) == Sunday || date in HOLIDAYS

"""
How often is the difference between the means of two groups at least this large by chance? Each value is one day. All ways to divide
the days into the two groups are tried, so this needs no assumption about the shape of the data. One-sided: `first` larger.
"""
function permutation_test(first, second)
    values = [first; second]
    difference(chosen) = sum(values[chosen]) / length(chosen) - (sum(values) - sum(values[chosen])) / (length(values) - length(chosen))
    observed = difference(eachindex(first))
    all_ways = [difference(chosen) for chosen in combinations(eachindex(values), length(first))]
    (difference = observed, p = count(>=(observed - 1e-12), all_ways) / length(all_ways), ways = length(all_ways))
end

"The 95% interval of a share (Wilson)."
share_interval(hits, total) = confint(BinomialTest(hits, total); method = :wilson)

"The smallest number of hits out of `total` that is too many to be chance, when the true share is at most `null`. One-sided, 5%."
smallest_count_that_rejects(total, null) = findfirst(hits -> ccdf(Binomial(total, null), hits - 1) <= 0.05, 0:total) - 1

"The chance that a count of `total` cars shows the effect, when the true share is `truth`."
chance_to_reject(total, null, truth) = ccdf(Binomial(total, truth), smallest_count_that_rejects(total, null) - 1)

"The number of cars from which the chance to show the effect is at least 80%, and stays there."
cars_needed(null, truth) = findfirst(n -> all(m -> chance_to_reject(m, null, truth) >= 0.8, n:n+10), 5:2000) + 4

percent(x) = "$(round(Int, 100x))%"
points(x) = "$(round(100x; digits = 1)) points"
p_value(p) = p < 0.001 ? "less than 0.001" : string(round(p; digits = 3))

end
