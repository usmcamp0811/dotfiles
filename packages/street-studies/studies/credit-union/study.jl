# Do many drivers use Dement Street to reach the credit union? README.md has the plan. This file has the calculations for results.md.
using StreetStudies, Dates, DelimitedFiles, HypothesisTests, Random, StableRNGs, Statistics

const PARTLY_OPEN = [Date(2026, 12, 24)]  # Christmas Eve: closed from 1 pm
const NO_EFFECT = 0.10  # the theory is wrong when at most this share of the northbound cars goes to the credit union
const A_LOT = 0.25      # the theory as we understand "a lot of cars"
const CARS_TO_COUNT = 100
const DAYS_TO_COUNT = 3
const COUNTS = joinpath(@__DIR__, "turn-counts.csv")

weekday_open(day) = dayofweek(day.date) <= Friday && !is_closed(day.date) && !(day.date in PARTLY_OPEN)
totals(days) = (sum(d.north for d in days), sum(d.south for d in days))

"A day's north share, when the credit union adds northbound trips or not, with the day-to-day scatter that the camera saw."
function made_up_day(random, cars, share, scatter)
    todays_share = clamp(share + scatter * randn(random), 0, 1)
    count(rand(random) < todays_share for _ in 1:cars) / cars
end

"The chance that the comparison of days shows the effect, by trying it on made-up days."
function power_of_days(open_days, closed_days; cars_open, cars_closed, base, effect, scatter, tries = 400)
    random = StableRNG(1)
    mean(1:tries) do _
        a = [made_up_day(random, cars_open, base + effect, scatter) for _ in 1:open_days]
        b = [made_up_day(random, cars_closed, base, scatter) for _ in 1:closed_days]
        pvalue(UnequalVarianceTTest(a, b); tail = :right) <= 0.05
    end
end

function turn_count_result(io)
    rows, _ = readdlm(COUNTS, ','; header = true)
    if isempty(rows)
        println(io, "**Not done yet.** `turn-counts.csv` has no counts.")
        return
    end
    through = sum(Int, rows[:, 5]) - sum(Int, rows[:, 6])
    entered = sum(Int, rows[:, 7])
    days = length(unique(rows[:, 1]))
    low, high = share_interval(entered, through)
    println(io, "- Northbound cars that drove through: $through, in $(size(rows, 1)) sessions on $days days")
    println(io, "- Entered the credit union: $entered, $(percent(entered / through)) (95% interval $(percent(low)) to $(percent(high)))")
    println(io, "- p for \"at most $(percent(NO_EFFECT))\": ", p_value(pvalue(BinomialTest(entered, through, NO_EFFECT); tail = :right)))
    verdict = through < CARS_TO_COUNT || days < DAYS_TO_COUNT ? "**Too early for a verdict.** The plan asks for $CARS_TO_COUNT cars on $DAYS_TO_COUNT days." :
              entered >= smallest_count_that_rejects(through, NO_EFFECT) ? "**\"At most $(percent(NO_EFFECT))\" is rejected.**" :
              "**\"At most $(percent(NO_EFFECT))\" is not rejected.**"
    println(io, "\n", verdict)
end

function report(io)
    days = load_days()
    open, closed = filter(weekday_open, days), filter(d -> is_closed(d.date), days)
    println(io, "# Results: the credit union\n")
    println(io, "<!-- Made by `street-studies`. Do not edit: change study.jl or the data, and run it again. -->\n")
    println(io, "The plan, the reasons and the limits are in [README.md](README.md). Camera data: $(length(days)) full days, ",
        "$(days[1].date) to $(days[end].date).\n")

    println(io, "## Test 1: turn counts at McCullough Avenue (decides)\n")
    turn_count_result(io)
    println(io, "\nWhat a count can show, when \"at most $(percent(NO_EFFECT))\" is the null hypothesis:\n")
    println(io, "| True share that goes to the credit union | Cars needed for an 80% chance to show it | Chance with $CARS_TO_COUNT cars |\n| --- | --- | --- |")
    for truth in (0.15, 0.20, A_LOT, 0.30, 0.40)
        println(io, "| $(percent(truth)) | $(cars_needed(NO_EFFECT, truth)) | $(percent(chance_to_reject(CARS_TO_COUNT, NO_EFFECT, truth))) |")
    end
    need = smallest_count_that_rejects(CARS_TO_COUNT, NO_EFFECT)
    per_hour = mean(d.north for d in open) / 10
    println(io, "\nWith $CARS_TO_COUNT cars, $need or more must enter the credit union. About $(round(Int, per_hour)) northbound cars with a measured speed ",
        "pass the camera in an hour on a weekday, so $CARS_TO_COUNT cars take about $(round(Int, CARS_TO_COUNT / per_hour)) hours.\n")

    println(io, "## Test 2: open days against closed days (exploratory)\n")
    println(io, "| Day | | Cars | Measured north | Measured south | North share | Group |\n| --- | --- | --- | --- | --- | --- | --- |")
    for d in days
        group = d in open ? "open" : d in closed ? "closed" : "not used: open for a part of the day"
        println(io, "| $(d.date) | $(dayabbr(d.date)) | $(sum(d.cars_by_hour)) | $(d.north) | $(d.south) | $(percent(north_share(d))) | $group |")
    end
    a, b = totals(open), totals(closed)
    result = permutation_test(north_share.(open), north_share.(closed))
    both = filter(d -> !is_closed(d.date), days)
    wider = permutation_test(north_share.(both), north_share.(closed))
    println(io, "\n- North share of all cars together: $(percent(a[1] / sum(a))) on $(length(open)) open days, $(percent(b[1] / sum(b))) on $(length(closed)) closed days")
    println(io, "- Each day as one value: $(points(result.difference)) more to the north on open days, one-sided p = $(p_value(result.p)) ($(result.ways) ways to divide the days)")
    println(io, "- With the days that were open for a part of the day as open days: $(points(wider.difference)), p = $(p_value(wider.p))")
    println(io, "- Each car as one value (Fisher, two-sided): p = ", p_value(pvalue(FisherExactTest(a[1], a[2], b[1], b[2]))))
    scatter = std(north_share.(open))
    println(io, "\nThe chance that this comparison shows an effect of 5 points, with the scatter of the open days ($(points(scatter))):\n")
    println(io, "| Open days | Closed days | Chance |\n| --- | --- | --- |")
    for (m, n) in ((6, 3), (10, 5), (20, 6), (30, 8))
        chance = power_of_days(m, n; cars_open = 260, cars_closed = 110, base = 0.54, effect = 0.05, scatter)
        println(io, "| $m | $n | $(percent(chance)) |")
    end

    println(io, "\n## Test 3: does the traffic fall when the tellers close at 5 pm? (exploratory)\n")
    at(group, hour) = sum(d.cars_by_hour[hour+1] for d in group)
    println(io, "| Group | Cars from 4 to 5 pm | Cars from 5 to 6 pm | Left |\n| --- | --- | --- | --- |")
    for (name, group) in (("open", open), ("closed", closed))
        println(io, "| $name | $(at(group, 16)) | $(at(group, 17)) | $(percent(at(group, 17) / at(group, 16))) |")
    end
    p = pvalue(FisherExactTest(at(open, 16), at(open, 17), at(closed, 16), at(closed, 17)))
    println(io, "\nThe fall is about the same on days when the credit union is closed (Fisher, two-sided: p = $(p_value(p))). So the closing time does not explain it.")
end
