push!(LOAD_PATH, joinpath(@__DIR__, "..", "src"))
using SidewalkSim, Test, Graphs, JSON, Random, StableRNGs, Statistics
using SidewalkSim: BLOCKS, HOMES, PAST_PROJECTS, BIDS_PER_FOOT, PROJECT_SCATTER, NEIGHBORHOOD_CHANCE
using SidewalkSim: connected, homes_on, is_complete, missing_feet, missing_projects, near_shops, one_run, settings

ask(; changes...) = simulate(Dict{String,Any}("runs" => 60, (string(k) => v for (k, v) in changes)...))
middle(line) = [year["middle"] for year in line]

@testset "the map" begin
    # Stevens Avenue has a sidewalk from Schiffman Street to the east.
    @test count(b -> b.street == "Stevens Avenue Northeast" && b.share == (1.0, 1.0), BLOCKS) == 6
    # The poster "We live on islands" measured Dement north of Pratt from the city's data: 2,610 feet, 120 of them with a sidewalk.
    dement = [b for b in BLOCKS if b.street == "Dement Street Northeast" && b.feet > 300]
    @test sum(b.feet for b in dement) ≈ 2610 rtol = 0.02
    @test sum(b.feet * max(b.share...) for b in dement) < 0.15 * 2610
    @test HOMES > 800 && any(b.destinations > 0 for b in BLOCKS)
end

@testset "a home on a corner counts on each street there" begin
    network = SidewalkSim.NETWORK
    @test all(home[3] == home[4][1] && allunique(home[4]) for home in network["homes"])
    @test sum(b.homes for b in BLOCKS) == HOMES == sum(home[5] for home in network["homes"])
    # The large apartment buildings are on the map, and not in the totals.
    @test length(network["apartments"]) == 2 && isempty(intersect([h[1:2] for h in network["apartments"]], [h[1:2] for h in network["homes"]]))
    # On the corner of Stevens Avenue and Coleman Street: Coleman has no sidewalk, Stevens has two.
    corner = argmin(home -> hypot(home[1] + 86.57396, home[2] - 34.744688), network["homes"])
    streets(home) = Set(BLOCKS[i].street for i in home[4])
    @test streets(corner) == Set(["Coleman Street Northeast", "Stevens Avenue Northeast"])
    today = connected([is_complete(b, 1) for b in BLOCKS])
    @test !today[corner[3]] && any(today[corner[4]])
    @test 0.5 < count(home -> length(home[4]) == 1, network["homes"]) / length(network["homes"]) < 0.8
    # Every block with a gap gets paint once, and never one without a gap.
    for order in values(SidewalkSim.PAINT_ORDER)
        @test sort(order) == [i for (i, b) in enumerate(BLOCKS) if !is_complete(b, 1)]
    end
end

@testset "a home is connected only by an unbroken way" begin
    @test homes_on(connected(falses(length(BLOCKS)))) == 0
    alone = findfirst(b -> b.homes > 0 && b.destinations == 0, BLOCKS)
    @test !any(connected(eachindex(BLOCKS) .== alone))
    # The month of connection must agree with a separate search for connected streets, month by month.
    opened = rand(StableRNG(1), 1.0:20.0, length(BLOCKS))
    months = SidewalkSim.month_of_connection(opened)
    for month in 1:20
        streets = SimpleGraph(SidewalkSim.CORNERS)
        foreach(b -> add_edge!(streets, b.from, b.to), BLOCKS[opened .<= month])
        shops = [b.from for (b, m) in zip(BLOCKS, opened) if m <= month && b.destinations > 0]
        reached = [m <= month && any(has_path(streets, b.from, shop) for shop in shops) for (b, m) in zip(BLOCKS, opened)]
        @test (months .<= month) == reached
    end
    everything = homes_on(connected(trues(length(BLOCKS))))
    @test 0.9HOMES < everything <= HOMES
end

@testset "the evidence" begin
    @test length(PAST_PROJECTS) == 16
    @test 90 < BIDS_PER_FOOT[1] < 91  # 82.15 dollars of 2023
    @test mean(PROJECT_SCATTER) ≈ 1
    @test mean(NEIGHBORHOOD_CHANCE) ≈ 1.5 / 27
end

@testset "ASSUMPTIONS.md shows what the model uses" begin
    # After a change: sidewalk-sim --assumptions > ASSUMPTIONS.md
    @test read(joinpath(@__DIR__, "..", "ASSUMPTIONS.md"), String) == assumptions_page()
    @test all(k.kind in first.(SidewalkSim.KINDS) && k.basis != "" for k in KNOBS)
end

@testset "projects contain each gap once" begin
    for sides in (1, 2)
        s = settings(Dict("sides" => sides))
        projects = missing_projects(s, StableRNG(1))
        blocks = sort(vcat((p.blocks for p in projects)...))
        gaps = [i for (i, b) in enumerate(BLOCKS) if !is_complete(b, sides)]
        @test blocks == gaps
        @test sum(p.feet for p in projects) ≈ sum(missing_feet(BLOCKS[i], sides) for i in gaps)
    end
end

@testset "money and time in one run" begin
    s = settings(Dict("budget" => 2e6, "neighborhood_share" => 100, "price_per_foot" => 100, "budget_growth" => 5, "inflation" => 5))
    (; run, total) = one_run(s, 1, near_shops())
    @test sum(p.dollars for p in run.paid) ≈ total  # all is built, at the calculated price
    for year in 0:20  # never more than the budget until then
        @test sum((p.dollars for p in run.paid if p.month <= 12year); init = 0.0) <= 2e6 * (year + 1) + 1
    end
    first_award = minimum(p.month for p in run.paid)
    @test minimum(m for m in run.sidewalk if m > 0) >= first_award + 4  # not before the shortest design time
end

@testset "a check by hand" begin
    # All the money goes here: the time is about the cost divided by the budget, plus the last design and construction.
    answer = ask(budget = 1e6, neighborhood_share = 100, price_per_foot = 100, crews = 10)
    cost = answer["cost_of_all"]["middle"]
    @test cost ≈ answer["today"]["feet_missing"] * 100 * 1.15 rtol = 0.15
    @test answer["finished"]["all_built"]["middle"] - 2026.75 ≈ cost / 1e6 atol = 3
end

@testset "the city builds about as much as its records say" begin
    # 2018: 14,842 feet. 2023: 16,393. Planned for 2025: 3.2 miles.
    @test 11_000 < ask()["citywide_feet_per_year"]["middle"] < 19_000
end

@testset "knobs push the right way" begin
    usual = ask()
    for better in (ask(budget = 5e6), ask(neighborhood_share = 40), ask(neighborhood_fund = 3e5), ask(price_per_foot = 40))
        @test better["home_years_without_sidewalk"]["middle"] < usual["home_years_without_sidewalk"]["middle"]
    end
    # A single crew cannot spend five million dollars a year.
    @test ask(budget = 5e6, crews = 1)["citywide_feet_per_year"]["middle"] < 0.6ask(budget = 5e6)["citywide_feet_per_year"]["middle"]
    @test ask(sides = 2)["cost_of_all"]["middle"] > 1.5usual["cost_of_all"]["middle"]
    @test all(diff(middle(usual["homes_connected"])) .>= 0)
    painted = ask(neighborhood_fund = 1e5, plan = "paint")
    @test middle(painted["homes_with_any_space"])[11] > middle(usual["homes_with_any_space"])[11]
    @test painted["homes_with_sidewalk"] == usual["homes_with_sidewalk"]  # paint does not take money from concrete here
    @test middle(usual["homes_with_any_space"]) == middle(usual["homes_with_sidewalk"])
    first = ask(first_street = "Dement Street Northeast")
    dement = [i for (i, b) in enumerate(BLOCKS) if b.street == "Dement Street Northeast"]
    finished(a) = mean(a["blocks"][i]["sidewalk"]["share_finished"] for i in dement)
    @test finished(first) > finished(usual)
end

@testset "painted walkways and mixed plans" begin
    paint(; more...) = ask(; neighborhood_fund = 1e6, quick_build_price = 50, more...)
    last_paid(a, what) = a["paid"][what][end]["middle"]
    only_paint = paint(plan = "paint", quick_build_upkeep = 0)
    @test only_paint["cost_of_all_walkways"]["middle"] ≈ only_paint["today"]["feet_missing"] * 50 rtol = 0.01
    @test last_paid(only_paint, "paint") <= only_paint["cost_of_all_walkways"]["middle"] + 1
    @test last_paid(only_paint, "paint_upkeep") == last_paid(only_paint, "extra_sidewalks") == 0
    # Two million dollars of paint, one million a year: the last money comes in October 2027, and construction ends 6 to 15 months later.
    @test 2027.75 + 0.5 <= only_paint["finished"]["all_connected_by_any_space"]["middle"] <= 2027.75 + 1.3
    @test paint(plan = "paint", quick_build_fits = 0)["homes_connected_by_any_space"] == ask()["homes_connected"]

    only_concrete, first, half = (paint(plan = plan) for plan in ("sidewalks", "paint_first", "split"))
    finished(a, what) = a["finished"][what]["middle"]
    @test last_paid(only_concrete, "paint") == 0
    # Paint first connects the homes earlier. Its price and upkeep make the sidewalks later. Half and half is between the two.
    @test finished(first, "all_connected_by_any_space") < finished(half, "all_connected_by_any_space") < finished(only_concrete, "all_connected_by_any_space")
    @test finished(only_concrete, "all_connected") < finished(first, "all_connected")
    # No plan spends more than the extra money, in any run of 8 in 10.
    for a in (only_paint, only_concrete, first, half), year in 1:20
        @test a["paid"]["extra_total"][year]["high"] <= 1e6 * year + 1
        @test a["paid"]["extra_total"][year]["high"] <= a["paid"]["total"][year]["high"]
    end
end

@testset "two sides" begin
    one, two = (ask(sides = sides, neighborhood_fund = 1e6, quick_build_price = 50, plan = "paint_first") for sides in (1, 2))
    # A block with one sidewalk is walkable, and it needs no paint. The second side makes the work longer.
    @test two["today"]["homes_connected"] == one["today"]["homes_connected"]
    @test two["cost_of_all_walkways"] == one["cost_of_all_walkways"]
    # The city's own projects are other ones, so the two are not exactly equal.
    @test two["homes_connected_by_any_space"][3]["middle"] ≈ one["homes_connected_by_any_space"][3]["middle"] atol = 0.02
    @test two["finished"]["all_built"]["middle"] > one["finished"]["all_built"]["middle"]
end

@testset "a map of the typical future agrees with the middle line" begin
    for plan in ("sidewalks", "paint", "paint_first", "split")
        a = simulate(Dict{String,Any}("neighborhood_fund" => 3e5, "plan" => plan))
        for year in 0:5:30
            opened = [(m = b["typical"]["connected"]; m !== nothing && m <= 2026.75 + year + 0.05) for b in a["blocks"]]
            @test homes_on(opened) / HOMES ≈ a["homes_connected_by_any_space"][year+1]["middle"] atol = 0.08
        end
    end
end

@testset "answers" begin
    @test ask() == ask()
    @test ask() != ask(seed = 2)
    @test JSON.parse(JSON.json(ask()))["today"]["homes"] == HOMES
    @test_throws ArgumentError simulate(Dict("bugdet" => 1))
    for (name, wrong) in ("budget" => -1, "budget" => "a lot", "runs" => 1e9, "years" => 20.5, "policy" => "best", "budget" => nothing, "sides" => true)
        @test_throws ArgumentError simulate(Dict{String,Any}(name => wrong))
    end
end
