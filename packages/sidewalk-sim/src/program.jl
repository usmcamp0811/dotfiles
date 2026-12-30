# One run: the years of the city's sidewalk program as events. Time is in months. Month 0 is October 2026, the start of fiscal 2027.

struct Project
    street::String
    blocks::Vector{Int}
    feet::Float64  # of new sidewalk
    scatter::Float64  # price of this project, compared with the average
    luck::Float64  # the part of the city's score that nobody published: property, utilities, slope
end

"What happened in one run. Months are Inf when it did not happen."
mutable struct Run
    sidewalk::Vector{Float64}  # month when each block has a sidewalk on one side at least
    built::Vector{Float64}  # month when each block has a sidewalk on as many sides as the knob asks
    walkway::Vector{Float64}  # month when each block has a painted walkway
    awarded::Vector{Bool}  # blocks with a sidewalk, or with money for one
    paid::Vector{@NamedTuple{month::Float64, dollars::Float64, what::Symbol}}  # here, in dollars of 2026. See PAYMENTS.
    citywide_feet::Float64
    under_way::Int  # projects in design, waiting for a crew or in construction
end

# Sidewalks that the city's program pays, sidewalks that the extra money pays, and painted walkways.
const PAYMENTS = (:city_sidewalks, :extra_sidewalks, :paint, :paint_upkeep)

is_complete(b::Block, sides) = count(>=(COMPLETE), b.share) >= sides

"The missing sidewalks as projects: neighboring blocks of the same street, on the side that has more already."
function missing_projects(s, rng)
    projects = Project[]
    todo = Set(i for (i, b) in enumerate(BLOCKS) if !is_complete(b, s.sides))
    for street in unique(b.street for b in BLOCKS)
        on_street = [i for i in 1:length(BLOCKS) if i in todo && BLOCKS[i].street == street]
        while !isempty(on_street)
            chain = [popfirst!(on_street)]
            feet = missing_feet(BLOCKS[chain[1]], s.sides)
            while true
                corners = Set(c for i in chain for c in (BLOCKS[i].from, BLOCKS[i].to))
                next = findfirst(on_street) do i
                    (BLOCKS[i].from in corners || BLOCKS[i].to in corners) && feet + missing_feet(BLOCKS[i], s.sides) <= LONGEST_PROJECT * s.sides
                end
                next === nothing && break
                feet += missing_feet(BLOCKS[on_street[next]], s.sides)
                push!(chain, on_street[next])
                deleteat!(on_street, next)
            end
            push!(projects, Project(street, chain, feet, rand(rng, PROJECT_SCATTER), 10 * sum(rand(rng, 0:2, 3))))
        end
    end
    return projects
end

function missing_feet(b::Block, sides)
    gaps = [share >= COMPLETE ? 0.0 : 1 - share for share in b.share]
    return b.feet * (sides == 1 ? minimum(gaps) : sum(gaps))
end

"The points of the city's 2020 sidewalk score that differ between projects here. Every block gets the same for the rest."
function city_score(p::Project, near_shop, has_sidewalk)
    blocks = BLOCKS[p.blocks]
    near(kind) = any(kind in b.near for b in blocks)
    closes_gap = any(has_sidewalk[j] for i in p.blocks for j in NEIGHBORS[i])
    price = p.scatter < 0.8 ? 20 : p.scatter < 1.25 ? 10 : 0
    return 25near("school") + 25near("health") + 10near("park") + 10any(near_shop[p.blocks]) + 10closes_gap + price + p.luck
end

"Homes that can start on a walkable block, and homes that have a way to a shop. A home can count for both."
homes_served(walkable) = homes_on(walkable) + homes_on(connected(walkable))

"For each list of blocks, how many homes it helps: the change of `homes_served` when these blocks get a sidewalk or a walkway."
function homes_helped(lists, walkable)
    before = homes_served(walkable)
    return map(lists) do blocks
        after = copy(walkable)
        after[blocks] .= true
        homes_served(after) - before
    end
end

"Takes the next project of the neighborhood from the list, or nothing when all are done."
function next_project!(waiting, s, rng, near_shop, planned)
    isempty(waiting) && return nothing
    first = [i for (i, p) in enumerate(waiting) if p.street == s.first_street]
    choice = isempty(first) ? collect(eachindex(waiting)) : first
    value = if s.policy == "random"
        rand(rng, length(choice))
    elseif s.policy == "city_score"
        [city_score(waiting[i], near_shop, planned) for i in choice]
    else
        homes_helped([waiting[i].blocks for i in choice], planned) ./ [waiting[i].feet * waiting[i].scatter for i in choice]
    end
    project = popat!(waiting, choice[argmax(value)])
    planned[project.blocks] .= true
    return project
end

"Design, wait for a crew, build. An empty list of blocks is a project somewhere else in the city."
@resumable function build(env::Environment, crews::Resource, run::Run, blocks::Vector{Int}, feet::Float64, rng::AbstractRNG)
    run.under_way += 1
    @yield timeout(env, rand(rng, DESIGN_MONTHS))
    @yield request(crews)
    @yield timeout(env, feet / rand(rng, CREW_FEET_PER_MONTH))
    @yield release(crews)
    run.sidewalk[blocks] .= min.(run.sidewalk[blocks], now(env))
    run.built[blocks] .= min.(run.built[blocks], now(env))
    run.under_way -= 1
end

"""
Pays the upkeep of the painted walkways and then new ones, and returns the money that is left. No new paint where a sidewalk has its
money already.
"""
function paint!(run, s, walkways, money, month)
    painted = [i for i in eachindex(BLOCKS) if isfinite(run.walkway[i]) && run.sidewalk[i] > month]
    upkeep = min(money, sum(missing_feet(BLOCKS[i], 1) for i in painted; init = 0.0) * s.quick_build_upkeep)
    upkeep > 0 && push!(run.paid, (; month, dollars = upkeep, what = :paint_upkeep))
    money -= upkeep
    filter!(i -> !run.awarded[i], walkways.waiting)
    while !isempty(walkways.waiting)
        dollars = missing_feet(BLOCKS[walkways.waiting[1]], 1) * walkways.price
        dollars <= money || break
        money -= dollars
        push!(run.paid, (; month, dollars, what = :paint))
        run.walkway[popfirst!(walkways.waiting)] = month + rand(walkways.rng, QUICK_BUILD_MONTHS)
    end
    return money
end

"Each October the city spends its money on the next projects, here or elsewhere. What is left waits for the next year."
@resumable function city_program(env::Environment, crews::Resource, run::Run, s::NamedTuple, waiting::Vector{Project}, planned::Vector{Bool}, near_shop::Vector{Bool}, price::Float64, walkways::NamedTuple, rng::AbstractRNG)
    chance = s.neighborhood_share === nothing ? rand(rng, NEIGHBORHOOD_CHANCE) : s.neighborhood_share / 100
    city = fund = paint = 0.0
    paint_part = s.plan == "sidewalks" ? 0.0 : s.plan == "split" ? s.paint_share / 100 : 1.0
    next_here = nothing
    elsewhere = (feet = rand(rng, PROJECT_FEET), scatter = rand(rng, PROJECT_SCATTER))
    here = rand(rng) < chance
    while true
        year = now(env) / 12
        inflation = (1 + s.inflation / 100)^year
        foot = price * (1 + s.soft_costs / 100)  # dollars of 2026
        city += s.budget * (1 + s.budget_growth / 100)^year / inflation
        fund += (1 - paint_part) * s.neighborhood_fund  # already in dollars of 2026
        if paint_part > 0
            paint = paint!(run, s, walkways, paint + paint_part * s.neighborhood_fund, now(env))
            if isempty(walkways.waiting) && s.plan != "paint"  # all is painted: the rest is for concrete
                fund += paint
                paint = 0.0
            end
        end
        awards = s.crews === nothing ? typemax(Int) : PROJECTS_PER_CREW * s.crews - run.under_way
        while awards > 0
            awards -= 1
            next_here === nothing && (next_here = next_project!(waiting, s, rng, near_shop, planned))
            next_here === nothing && (here = false)
            if next_here !== nothing && fund >= next_here.feet * next_here.scatter * foot
                cost = next_here.feet * next_here.scatter * foot
                fund -= cost
                what = :extra_sidewalks
            elseif here && city >= next_here.feet * next_here.scatter * foot
                cost = next_here.feet * next_here.scatter * foot
                city -= cost
                what = :city_sidewalks
                here = rand(rng) < chance
            elseif !here && city >= elsewhere.feet * elsewhere.scatter * foot
                city -= elsewhere.feet * elsewhere.scatter * foot
                run.citywide_feet += elsewhere.feet
                # Projects elsewhere matter here only when they keep a limited number of crews busy.
                s.crews === nothing || @process build(env, crews, run, Int[], elsewhere.feet, rng)
                elsewhere = (feet = rand(rng, PROJECT_FEET), scatter = rand(rng, PROJECT_SCATTER))
                here = rand(rng) < chance
                continue
            else
                break
            end
            push!(run.paid, (month = now(env), dollars = cost, what = what))
            run.awarded[next_here.blocks] .= true
            run.citywide_feet += next_here.feet
            @process build(env, crews, run, next_here.blocks, next_here.feet, rng)
            next_here = nothing
        end
        @yield timeout(env, 12.0)
    end
end

"The blocks that can get a painted walkway, best first. Streets that are too narrow are left out."
function walkway_blocks(s, rng)
    fits = rand(rng, length(BLOCKS)) .< s.quick_build_fits / 100
    return filter(i -> fits[i], PAINT_ORDER[s.first_street])
end

"All blocks with a gap. The next one is always the one that helps the most homes for each foot, after the ones before it."
function paint_order(first_street)
    has_walkway = [is_complete(b, 1) for b in BLOCKS]
    gaps = findall(!, has_walkway)
    order = Int[]
    while !isempty(gaps)
        value = homes_helped([[i] for i in gaps], has_walkway) ./ [missing_feet(BLOCKS[i], 1) for i in gaps]
        next = gaps[argmax([(BLOCKS[i].street == first_street, v) for (i, v) in zip(gaps, value)])]
        push!(order, next)
        has_walkway[next] = true
        filter!(!=(next), gaps)
    end
    return order
end

const PAINT_ORDER = Dict(street => paint_order(street) for street in only(k.range for k in KNOBS if k.name == "first_street"))

"One possible future."
function one_run(s, number, near_shop)
    # Each part has its own random numbers, so that changing one knob does not change the luck of the others.
    rng(part) = StableRNG(1_000_003 * s.seed + 10 * number + part)
    price = something(s.price_per_foot, rand(rng(1), PRICE_PER_FOOT))
    done = [is_complete(b, s.sides) for b in BLOCKS]
    has_sidewalk = [is_complete(b, 1) for b in BLOCKS]
    months(ready) = [r ? 0.0 : Inf for r in ready]
    run = Run(months(has_sidewalk), months(done), fill(Inf, length(BLOCKS)), copy(done), [], 0.0, 0)
    waiting = missing_projects(s, rng(2))
    total = sum(p.feet * p.scatter for p in waiting) * price * (1 + s.soft_costs / 100)
    env = Simulation()
    crews = Resource(env, something(s.crews, typemax(Int)))
    walkways = (waiting = walkway_blocks(s, rng(6)), price = something(s.quick_build_price, rand(rng(5), QUICK_BUILD_PRICE)), rng = rng(4))
    walkway_total = sum(missing_feet(BLOCKS[i], 1) for i in walkways.waiting; init = 0.0) * walkways.price
    @process city_program(env, crews, run, s, waiting, copy(has_sidewalk), near_shop, price, walkways, rng(3))
    ConcurrentSim.run(env, 12.0 * s.years)
    return (; run, total, walkway_total)
end
