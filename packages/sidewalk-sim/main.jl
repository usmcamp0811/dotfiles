# The command line: one question as JSON on each line of the input, one answer as JSON on each line of the output.
# --knobs writes the settings that a question can have, and --assumptions writes the page ASSUMPTIONS.md.

push!(LOAD_PATH, joinpath(@__DIR__, "src"))
using JSON
using SidewalkSim

if ARGS == ["--knobs"]
    println(JSON.json([Dict(string(f) => getfield(k, f) for f in fieldnames(typeof(k))) for k in KNOBS]))
elseif ARGS == ["--assumptions"]
    print(assumptions_page())
elseif isempty(ARGS)
    for line in eachline()
        answer = try
            simulate(JSON.parse(line))
        catch problem
            problem isa ArgumentError || rethrow()
            Dict("error" => problem.msg)
        end
        println(JSON.json(answer))
        flush(stdout)
    end
else
    error("usage: sidewalk-sim [--knobs | --assumptions] < questions.jsonl")
end
