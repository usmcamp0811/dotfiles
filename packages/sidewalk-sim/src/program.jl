# One run: the years of the city's sidewalk program as events. Time is in months. Month 0 is October 2026, the start of fiscal 2027.

# From the award of money to the first concrete: survey, design, property lines, utilities and the bid. The council approved
# the projects of the last contract in 2022, and work began in spring 2023.
const DESIGN_MONTHS = TriangularDist(4, 18, 9)
# One crew: the 16,393 feet of the 2023 contract took about ten months.
const CREW_FEET_PER_MONTH = LogNormal(log(1640), 0.25)
# Average price of one foot in dollars of 2026: see the knob price_per_foot.
const PRICE_PER_FOOT = TriangularDist(65, 140, 88)
# No design by an outside engineer and no concrete. An assumption.
const QUICK_BUILD_MONTHS = TriangularDist(2, 9, 4)
# The city gives no crew more than this many projects at once, about two years of work. The money waits instead.
const PROJECTS_PER_CREW = 24
# The usual size of a city project. Longer gaps become more than one.
const LONGEST_PROJECT = 1500.0

struct Project
    street::String
    blocks::Vector{Int}
    feet::Float64  # of new sidewalk
    scatter::Float64  # price of this project, compared with the average
    luck::Float64  # the part of the city's score that nobody published: property, utilities, slope
end

"What happened in one run. Months are Inf when it did not happen."
mutable struct Run
    sidewalk::Vector{Float64}  # month when each block has its sidewalk
    walkway::Vector{Float64}  # month when each block has a painted walkway
    spent::Vector{Tuple{Float64,Float64}}  # month, dollars of 2026, for concrete in the neighborhood
    citywide_feet::Float64
    under_way::Int  # projects in design, waiting for a crew or in construction
end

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
    corners = Set(c for b in blocks for c in (b.from, b.to))
    closes_gap = any(open && (b.from in corners || b.to in corners) for (b, open) in zip(BLOCKS, has_sidewalk))
    price = p.scatter < 0.8 ? 20 : p.scatter < 1.25 ? 10 : 0
    return 25near("school") + 25near("health") + 10near("park") + 10any(near_shop[p.blocks]) + 10closes_gap + price + p.luck
end

"Homes that get a sidewalk, and homes that get a way to a shop, for each dollar."
function homes_per_dollar(p::Project, has_sidewalk)
    after = copy(has_sidewalk)
    after[p.blocks] .= true
    served = homes_on(after) - homes_on(has_sidewalk)
    joined = homes_on(connected(after)) - homes_on(connected(has_sidewalk))
    return (served + joined) / (p.feet * p.scatter)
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
        [homes_per_dollar(waiting[i], planned) for i in choice]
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
    run.under_way -= 1
end

"Each October the city spends its money on the next projects, here or elsewhere. What is left waits for the next year."
@resumable function city_program(env::Environment, crews::Resource, run::Run, s::NamedTuple, waiting::Vector{Project}, planned::Vector{Bool}, near_shop::Vector{Bool}, price::Float64, rng::AbstractRNG)
    chance = s.neighborhood_share === nothing ? rand(rng, NEIGHBORHOOD_CHANCE) : s.neighborhood_share / 100
    city = fund = 0.0
    next_here = nothing
    elsewhere = (feet = rand(rng, PROJECT_FEET), scatter = rand(rng, PROJECT_SCATTER))
    here = rand(rng) < chance
    while true
        year = now(env) / 12
        inflation = (1 + s.inflation / 100)^year
        foot = price * (1 + s.soft_costs / 100)  # dollars of 2026
        city += s.budget * (1 + s.budget_growth / 100)^year / inflation
        fund += s.neighborhood_fund  # already in dollars of 2026
        awards = s.crews === nothing ? typemax(Int) : PROJECTS_PER_CREW * s.crews - run.under_way
        while awards > 0
            awards -= 1
            next_here === nothing && (next_here = next_project!(waiting, s, rng, near_shop, planned))
            next_here === nothing && (here = false)
            if next_here !== nothing && fund >= next_here.feet * next_here.scatter * foot
                cost = next_here.feet * next_here.scatter * foot
                fund -= cost
            elseif here && city >= next_here.feet * next_here.scatter * foot
                cost = next_here.feet * next_here.scatter * foot
                city -= cost
                here = rand(rng) < chance
            elseif !here && city >= elsewhere.feet * elsewhere.scatter * foot
                city -= elsewhere.feet * elsewhere.scatter * foot
                run.citywide_feet += elsewhere.feet
                @process build(env, crews, run, Int[], elsewhere.feet, rng)
                elsewhere = (feet = rand(rng, PROJECT_FEET), scatter = rand(rng, PROJECT_SCATTER))
                here = rand(rng) < chance
                continue
            else
                break
            end
            push!(run.spent, (now(env), cost))
            run.citywide_feet += next_here.feet
            @process build(env, crews, run, next_here.blocks, next_here.feet, rng)
            next_here = nothing
        end
        @yield timeout(env, 12.0)
    end
end

"Each October the money for painted walkways pays the upkeep first, and then new ones: the blocks with most homes for each foot."
@resumable function quick_build_program(env::Environment, run::Run, s::NamedTuple, rng::AbstractRNG)
    waiting = sort([i for (i, b) in enumerate(BLOCKS) if !is_complete(b, 1)]; by = i -> (BLOCKS[i].street != s.first_street, -BLOCKS[i].homes / BLOCKS[i].feet))
    painted = Int[]
    money = 0.0
    while true
        filter!(i -> run.sidewalk[i] > now(env), painted)
        filter!(i -> run.sidewalk[i] > now(env), waiting)
        money += s.quick_build_fund
        money = max(0.0, money - sum(BLOCKS[i].feet for i in painted; init = 0.0) * s.quick_build_price * s.quick_build_upkeep / 100)
        while !isempty(waiting) && money >= BLOCKS[waiting[1]].feet * s.quick_build_price
            i = popfirst!(waiting)
            money -= BLOCKS[i].feet * s.quick_build_price
            run.walkway[i] = now(env) + rand(rng, QUICK_BUILD_MONTHS)
            push!(painted, i)
        end
        @yield timeout(env, 12.0)
    end
end

"One possible future."
function one_run(s, number, near_shop)
    # Each part has its own random numbers, so that changing one knob does not change the luck of the others.
    rng(part) = StableRNG(1_000_003 * s.seed + 10 * number + part)
    price = something(s.price_per_foot, rand(rng(1), PRICE_PER_FOOT))
    done = [is_complete(b, s.sides) for b in BLOCKS]
    run = Run([d ? 0.0 : Inf for d in done], fill(Inf, length(BLOCKS)), [], 0.0, 0)
    waiting = missing_projects(s, rng(2))
    total = sum(p.feet * p.scatter for p in waiting) * price * (1 + s.soft_costs / 100)
    env = Simulation()
    crews = Resource(env, something(s.crews, typemax(Int)))
    @process city_program(env, crews, run, s, waiting, copy(done), near_shop, price, rng(3))
    s.quick_build_fund > 0 && @process quick_build_program(env, run, s, rng(4))
    ConcurrentSim.run(env, 12.0 * s.years)
    return run, total
end
