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

const NETWORK = JSON.parsefile(joinpath(DATA, "network.json"))

function load_blocks()
    map(NETWORK["blocks"]) do b
        Block(b["street"], b["from"], b["to"], b["length_ft"], (b["left"], b["right"]),
            b["homes_left"] + b["homes_right"], b["destinations"], b["near"])
    end
end

const BLOCKS = load_blocks()
const CORNERS = maximum(max(b.from, b.to) for b in BLOCKS)

"For each home, the blocks where a person who leaves it can start to walk. A home on a corner has more than one."
const HOME_BLOCKS = [Int.(home[4]) for home in NETWORK["homes"]]
const HOMES = length(HOME_BLOCKS)

"""
The month from which each block has an unbroken way to a block with a shop, when `opened` is the month in which each block gets its
sidewalk. Corners count as passable. A way is as late as its latest block, and each corner takes the earliest way.
"""
function month_of_connection(opened)
    corner = fill(Inf, CORNERS)
    for (b, month) in zip(BLOCKS, opened)
        b.destinations > 0 || continue
        corner[b.from] = min(corner[b.from], month)
        corner[b.to] = min(corner[b.to], month)
    end
    changed = true
    while changed
        changed = false
        for (b, month) in zip(BLOCKS, opened)
            way = max(month, min(corner[b.from], corner[b.to]))
            for c in (b.from, b.to)
                way < corner[c] && (corner[c] = way; changed = true)
            end
        end
    end
    return [max(month, min(corner[b.from], corner[b.to])) for (b, month) in zip(BLOCKS, opened)]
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

"The number of homes that can start on one of these blocks."
homes_on(blocks) = count(home -> any(i -> blocks[i], home), HOME_BLOCKS)

"The month of each home, from the months of the blocks: the earliest block where it can start."
of_homes(months) = [minimum(months[i] for i in home) for home in HOME_BLOCKS]
