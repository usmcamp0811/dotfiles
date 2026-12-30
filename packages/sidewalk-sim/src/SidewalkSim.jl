"""
How long it takes to give every home in Five Points and the Mill District a sidewalk that leads somewhere.

A discrete-event simulation of the city's sidewalk program, repeated many times because costs, delays and the choice of projects are
uncertain. README.md explains the method, the evidence and the limits.

    simulate(Dict("budget" => 3e6, "runs" => 200))   one question; the names are those of KNOBS
"""
module SidewalkSim

using ConcurrentSim, Distributions, Graphs, JSON, Random, ResumableFunctions, StableRNGs, Statistics

export KNOBS, assumptions_page, simulate

const DATA = joinpath(@__DIR__, "..", "data")

include("evidence.jl")
include("knobs.jl")
include("assumptions.jl")
include("network.jl")
include("program.jl")
include("results.jl")

end
