# Many runs, and what they say together.

const START = 2026.75  # October 2026

spread(values) = Dict("low" => quantile(values, 0.1), "middle" => quantile(values, 0.5), "high" => quantile(values, 0.9))

"Like spread, for years: null when the runs did not get there in the time we look at."
function spread_of_years(months)
    at(q) = (m = sort(months)[clamp(ceil(Int, q * length(months)), 1, length(months))]; isfinite(m) ? round(START + m / 12; digits = 1) : nothing)
    return Dict("low" => at(0.1), "middle" => at(0.5), "high" => at(0.9), "share_finished" => count(isfinite, months) / length(months))
end

"The share of homes at the end of each year with something in front of the door, and with a way to a shop."
function progress(opened, years)
    states = [opened .<= 12.0 * year for year in 0:years]
    return [homes_on(open) / HOMES for open in states], [homes_on(connected(open)) / HOMES for open in states]
end

"The month in which the last home of those that can be connected is connected."
function month_connected(opened, share, possible)
    for month in sort(unique(filter(isfinite, opened)))
        homes_on(connected(opened .<= month)) >= share * possible && return month
    end
    return Inf
end

"""
    simulate(settings)

Answers one question. The result has only numbers, texts, lists and Dicts, so it can be written as JSON.
"""
function simulate(chosen::AbstractDict = Dict{String,Any}())
    s = settings(chosen)
    near_shop = near_shops()
    futures = [one_run(s, number, near_shop) for number in 1:s.runs]
    runs = first.(futures)

    possible = homes_on(connected(trues(length(BLOCKS))))
    today = [is_complete(b, s.sides) for b in BLOCKS]
    concrete = [progress(r.sidewalk, s.years) for r in runs]
    any_space = [progress(min.(r.sidewalk, r.walkway), s.years) for r in runs]
    by_year(lines) = [spread([line[year] for line in lines]) for year in 1:s.years+1]
    waiting = [sum(b.homes * min(m, 12.0 * s.years) / 12 for (b, m) in zip(BLOCKS, r.sidewalk)) for r in runs]

    return Dict(
        "settings" => Dict(string(k) => v for (k, v) in pairs(s)),
        "today" => Dict(
            "homes" => HOMES,
            "homes_with_sidewalk" => homes_on(today),
            "homes_connected" => homes_on(connected(today)),
            "homes_that_can_be_connected" => possible,
            "feet_missing" => round(Int, sum(missing_feet(b, s.sides) for b in BLOCKS if !is_complete(b, s.sides))),
        ),
        "cost_of_all" => spread(last.(futures)),  # dollars of 2026
        "years" => [START + year for year in 0:s.years],
        "homes_with_sidewalk" => by_year(first.(concrete)),
        "homes_connected" => by_year(last.(concrete)),
        "homes_with_any_space" => by_year(first.(any_space)),
        "homes_connected_by_any_space" => by_year(last.(any_space)),
        "finished" => Dict(
            "half_connected" => spread_of_years([month_connected(r.sidewalk, 0.5, possible) for r in runs]),
            "all_connected" => spread_of_years([month_connected(r.sidewalk, 1.0, possible) for r in runs]),
            "all_built" => spread_of_years([maximum(r.sidewalk) for r in runs]),
        ),
        "home_years_without_sidewalk" => spread(waiting),
        "citywide_feet_per_year" => spread([r.citywide_feet / s.years for r in runs]),
        "blocks" => [
            Dict(
                "sidewalk" => spread_of_years([r.sidewalk[i] for r in runs]),
                "any_space" => spread_of_years([min(r.sidewalk[i], r.walkway[i]) for r in runs]),
            ) for i in eachindex(BLOCKS)
        ],  # in the order of data/network.json
    )
end
