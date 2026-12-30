# The blocks of data/network.json, and which homes can walk to a shop.

struct Block
    street::String
    from::Int
    to::Int
    feet::Float64
    share::NTuple{2,Float64}  # of each side that has a sidewalk today: left, right
    homes::Int
    destinations::Int
    near::Vector{String}
end

include_dependency(joinpath(DATA, "network.json"))  # compile again when the file changes
const NETWORK = JSON.parsefile(joinpath(DATA, "network.json"))

function load_blocks()
    map(NETWORK["blocks"]) do b
        Block(b["street"], b["from"], b["to"], b["length_ft"], (b["left"], b["right"]),
            b["homes_left"] + b["homes_right"], b["destinations"], b["near"])
    end
end

const BLOCKS = load_blocks()
const CORNERS = maximum(max(b.from, b.to) for b in BLOCKS)

const ENDS = [(b.from, b.to) for b in BLOCKS]
const HAS_SHOP = [b.destinations > 0 for b in BLOCKS]

"For each block, the blocks that meet it at a corner, and itself."
const NEIGHBORS = [[j for (j, c) in enumerate(BLOCKS) if c.from in (b.from, b.to) || c.to in (b.from, b.to)] for b in BLOCKS]

"For each home, the blocks where a person who leaves it can start to walk. A home on a corner has more than one."
const HOME_BLOCKS = [Int.(home[4]) for home in NETWORK["homes"] for _ in 1:home[5]]  # a building can have several homes
const HOMES = length(HOME_BLOCKS)

"""
The month from which each block has an unbroken way to a block with a shop, when `opened` is the month in which each block gets its
sidewalk. Corners count as passable. A way is as late as its latest block, and each corner takes the earliest way.
"""
function month_of_connection(opened)
    corner = fill(Inf, CORNERS)
    for i in findall(HAS_SHOP), c in ENDS[i]
        corner[c] = min(corner[c], opened[i])
    end
    open = [i for i in eachindex(ENDS) if isfinite(opened[i])]
    changed = true
    while changed
        changed = false
        for i in open
            from, to = ENDS[i]
            way = max(opened[i], min(corner[from], corner[to]))
            way < corner[from] && (corner[from] = way; changed = true)
            way < corner[to] && (corner[to] = way; changed = true)
        end
        reverse!(open)  # from the other end: a way in the opposite direction then needs fewer rounds
    end
    return [max(month, min(corner[from], corner[to])) for ((from, to), month) in zip(ENDS, opened)]
end

"The blocks from which a walk along `walkable` blocks reaches a block with a shop."
connected(walkable) = isfinite.(month_of_connection([open ? 0.0 : Inf for open in walkable]))

"The blocks with a shop within a quarter of a mile of walking, on any street."
function near_shops()
    corners = SimpleGraph(CORNERS)
    lengths = fill(Inf, CORNERS, CORNERS)
    for b in BLOCKS
        add_edge!(corners, b.from, b.to)
        lengths[b.from, b.to] = lengths[b.to, b.from] = min(lengths[b.from, b.to], b.feet)
    end
    starts = unique(corner for b in BLOCKS if b.destinations > 0 for corner in (b.from, b.to))
    distance = dijkstra_shortest_paths(corners, starts, lengths).dists
    return [b.destinations > 0 || min(distance[b.from], distance[b.to]) <= QUARTER_MILE for b in BLOCKS]
end

"The homes that start on the same blocks, as one entry with their number: many homes have the same blocks."
const HOME_GROUPS = [(blocks, count(==(blocks), HOME_BLOCKS)) for blocks in unique(HOME_BLOCKS)]

"The number of homes that can start on one of these blocks."
homes_on(blocks) = sum(number for (home, number) in HOME_GROUPS if any(i -> blocks[i], home); init = 0)

"The month of each home, from the months of the blocks: the earliest block where it can start."
of_homes(months) = [minimum(months[i] for i in home) for home in HOME_BLOCKS]
