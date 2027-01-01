# Writes studies/*/results.md from the data. With --check: says which results.md is out of date, and fails.
push!(LOAD_PATH, joinpath(@__DIR__, "src"))

const STUDIES = joinpath(@__DIR__, "studies")

function results_of(study)
    space = Module()
    Core.eval(space, :(include(path) = Base.include($space, path)))
    Base.include(space, joinpath(STUDIES, study, "study.jl"))
    Base.invokelatest(() -> sprint(io -> Base.invokelatest(getglobal(space, :report), io)))
end

function main(arguments)
    out_of_date = String[]
    for study in readdir(STUDIES)
        path = joinpath(STUDIES, study, "results.md")
        text = results_of(study)
        if !("--check" in arguments)
            write(path, text)
            println("wrote ", relpath(path))
        elseif !isfile(path) || read(path, String) != text
            push!(out_of_date, study)
        end
    end
    isempty(out_of_date) || error("results.md is out of date: ", join(out_of_date, ", "), ". Run run.jl without --check.")
end

main(ARGS)
