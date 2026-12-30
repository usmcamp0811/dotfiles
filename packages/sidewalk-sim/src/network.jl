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

const DATA = joinpath(@__DIR__, "..", "data")
# A sidewalk counts when no more than a tenth is missing: 38 feet of a usual block.
const COMPLETE = 0.9
# The city's plan of 2020 gives points for shops within a quarter of a mile.
const QUARTER_MILE = 1320.0

# Where the map of today is hidden, there is no sidewalk in the data. README.md, "Limits".
side_share(side) = something(side["share"], 0.0)

function load_blocks()
    map(JSON.parsefile(joinpath(DATA, "network.json"))["blocks"]) do b
        Block(b["street"], b["from"], b["to"], b["length_ft"], (side_share(b["left"]), side_share(b["right"])),
            b["homes_left"] + b["homes_right"], b["destinations"], b["near"])
    end
end

const BLOCKS = load_blocks()
const CORNERS = maximum(max(b.from, b.to) for b in BLOCKS)
const HOMES = sum(b.homes for b in BLOCKS)

"The blocks from which a walk along `walkable` blocks reaches a block with a shop. Corners count as passable."
function connected(walkable)
    corners = SimpleGraph(CORNERS)
    for (b, open) in zip(BLOCKS, walkable)
        open && add_edge!(corners, b.from, b.to)
    end
    group = zeros(Int, CORNERS)
    for (number, members) in enumerate(connected_components(corners))
        group[members] .= number
    end
    with_shop = Set(group[b.from] for (b, open) in zip(BLOCKS, walkable) if open && b.destinations > 0)
    return [open && group[b.from] in with_shop for (b, open) in zip(BLOCKS, walkable)]
end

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

homes_on(blocks) = sum(b.homes for (b, yes) in zip(BLOCKS, blocks) if yes; init = 0)
