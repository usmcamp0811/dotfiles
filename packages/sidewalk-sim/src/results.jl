# Many runs, and what they say together.

const START = 2026.75  # October 2026

spread(values) = Dict("low" => quantile(values, 0.1), "middle" => quantile(values, 0.5), "high" => quantile(values, 0.9))

"Like spread, for years: null when the runs did not get there in the time we look at."
function spread_of_years(months)
    at(q) = (m = sort(months)[clamp(ceil(Int, q * length(months)), 1, length(months))]; isfinite(m) ? round(START + m / 12; digits = 1) : nothing)
    return Dict("low" => at(0.1), "middle" => at(0.5), "high" => at(0.9), "share_finished" => count(isfinite, months) / length(months))
end

"The share of homes at the end of each year whose block has its month before that."
progress(months, years) = [homes_on(months .<= 12.0 * year) / HOMES for year in 0:years]

"The number of the run that is nearest to the middle of all runs, in all years together."
function most_typical(lines)
    middle = [median(line[year] for line in lines) for year in eachindex(lines[1])]
    return argmin([sum(abs2, line .- middle) for line in lines])
end

"The dollars of 2026 that were paid in this neighborhood until the end of each year, for these purposes."
paid_until(run, purposes, years) = [sum((p.dollars for p in run.paid if p.what in purposes && p.month <= 12.0 * year); init = 0.0) for year in 0:years]

"The month in which this share of the `possible` homes is connected."
function month_reached(months, share, possible)
    homes = 0
    for i in sortperm(months)
        homes += BLOCKS[i].homes
        homes >= share * possible && return months[i]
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
    runs = [f.run for f in futures]

    possible = homes_on(connected(trues(length(BLOCKS))))
    today = [is_complete(b, 1) for b in BLOCKS]
    sidewalk = [r.sidewalk for r in runs]
    any_space = [min.(r.sidewalk, r.walkway) for r in runs]
    sidewalk_way = month_of_connection.(sidewalk)
    any_space_way = month_of_connection.(any_space)
    typical = most_typical([progress(months, s.years) for months in any_space_way])
    year_of(month) = isfinite(month) ? round(START + month / 12; digits = 1) : nothing
    by_year(lines) = [spread([line[year] for line in lines]) for year in 1:s.years+1]
    homes_by_year(futures) = by_year([progress(months, s.years) for months in futures])
    # One number for a whole plan: each home counts one for each year in which it is connected.
    connected_years(futures) = spread([sum(b.homes * max(0.0, s.years - m / 12) for (b, m) in zip(BLOCKS, months)) for months in futures])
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
        "cost_of_all" => spread([f.total for f in futures]),  # dollars of 2026, as all money here
        "cost_of_all_walkways" => spread([f.walkway_total for f in futures]),  # to paint all gaps once, without upkeep
        "years" => [START + year for year in 0:s.years],
        "homes_with_sidewalk" => homes_by_year(sidewalk),
        "homes_connected" => homes_by_year(sidewalk_way),
        "homes_with_any_space" => homes_by_year(any_space),
        "homes_connected_by_any_space" => homes_by_year(any_space_way),
        "paid" => Dict(
            (string(what) => by_year([paid_until(r, (what,), s.years) for r in runs]) for what in PAYMENTS)...,
            "extra_total" => by_year([paid_until(r, (:extra_sidewalks, :paint, :paint_upkeep), s.years) for r in runs]),
            "total" => by_year([paid_until(r, PAYMENTS, s.years) for r in runs]),
        ),
        "finished" => Dict(
            "half_connected" => spread_of_years([month_reached(m, 0.5, possible) for m in sidewalk_way]),
            "all_connected" => spread_of_years([month_reached(m, 1.0, possible) for m in sidewalk_way]),
            "half_connected_by_any_space" => spread_of_years([month_reached(m, 0.5, possible) for m in any_space_way]),
            "all_connected_by_any_space" => spread_of_years([month_reached(m, 1.0, possible) for m in any_space_way]),
            "all_built" => spread_of_years([maximum(r.built) for r in runs]),
        ),
        "home_years_without_sidewalk" => spread(waiting),
        "home_years_connected" => connected_years(sidewalk_way),
        "home_years_connected_by_any_space" => connected_years(any_space_way),
        "citywide_feet_per_year" => spread([r.citywide_feet / s.years for r in runs]),
        "blocks" => [
            Dict(
                "sidewalk" => spread_of_years([r.sidewalk[i] for r in runs]),
                "any_space" => spread_of_years([min(r.sidewalk[i], r.walkway[i]) for r in runs]),
                "connected" => spread_of_years([m[i] for m in any_space_way]),
                "typical" => Dict("sidewalk" => year_of(sidewalk[typical][i]), "any_space" => year_of(any_space[typical][i]),
                    "connected" => year_of(any_space_way[typical][i])),
            ) for i in eachindex(BLOCKS)
        ],  # in the order of data/network.json
    )
end
