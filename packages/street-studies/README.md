# Street studies

Statistical tests about the traffic on Dement Street in Huntsville, Alabama. Each study asks one question, and says before the data
comes in what would prove us wrong. Together they give the facts for a report, and for a simulation of the traffic that is planned.

## The studies

| Study | Question | Status | Answer so far |
| --- | --- | --- | --- |
| [credit-union](studies/credit-union/README.md) | Do many drivers use Dement Street to reach the credit union on McCullough Avenue? | Waits for a turn count | Not known. The camera has a weak hint. See [results](studies/credit-union/results.md). |

Keep this table up to date. A study that finds nothing stays in the table.

Questions for the next studies:

- Does the camera miss cars in the dark? The counts fall by about 80% at 5 pm, also on Sundays. A count by hand after dark, or the same
  hour in June, can tell. The simulation of the traffic needs this answer first.

## Files

| File | What it is |
| --- | --- |
| `studies/<name>/README.md` | The question, the hypotheses, the plan, the limits and the log. People write it. |
| `studies/<name>/study.jl` | The calculations. Its function `report(io)` writes `results.md`. |
| `studies/<name>/results.md` | The numbers. The program writes it. Do not edit it. |
| `data/days.json` | The counts of the camera, one entry for each day |
| `src/StreetStudies.jl` | What the studies share: the calendar, and the few methods that they use |
| `run.jl` | Writes each `results.md` |
| `test/runtests.jl` | Tests of the methods, with examples that you can check by hand |

## Run it

In a checkout of this repository:

```sh
cd packages/street-studies
nix shell ../..#street-studies.julia -c julia run.jl            # writes results.md of each study
nix shell ../..#street-studies.julia -c julia test/runtests.jl  # tests the methods
nix build ../..#street-studies                                  # runs the tests, and fails when a results.md is out of date
```

If it says that a package is not found, a setting of your shell for another Julia is in the way: run
`unset JULIA_LOAD_PATH JULIA_DEPOT_PATH` first.

## The data

`data/days.json` is a copy of the public counts of [dementstreet.com](https://dementstreet.com). To get new days:

```sh
# In packages/street-studies
curl -s https://dementstreet.com/api/history | nix run nixpkgs#jq -- '{source: "https://dementstreet.com/api/history", generated_at,
  incomplete, days: [.days[] | {date, car, person, bicycle, timed: {
    northbound: ([.speed.northbound // {} | .[]] | add // 0),
    southbound: ([.speed.southbound // {} | .[]] | add // 0)}}]}' > data/days.json
```

Then run the studies again and look at the changes with `git diff`.

| Field | Meaning |
| --- | --- |
| `car`, `person`, `bicycle` | 24 counts, from midnight, in street time |
| `timed` | Cars with a measured speed, by direction. The public counts have no direction for the other cars. |
| `incomplete` | Days that the camera saw only in part. The studies do not use them. |

What the camera cannot tell:

- It sees one place on Dement Street. It does not see where a car comes from or goes to.
- The counts of cars are low after 5 pm in December. It can be that the camera misses cars in the dark. Nobody checked this yet, so do
  not compare hours with daylight to hours without it.
- The first days are from a holiday season. They are not normal days.

## Add a study

1. Make `studies/<name>/` and copy `README.md` from [credit-union](studies/credit-union/README.md) as an example. Keep its headings.
2. Write the question, both hypotheses, the test, the amount of data and the rule for the decision. **Commit this before you look at
   the data.** The date of the commit is the proof.
3. Write `study.jl` with a function `report(io)`. Use the methods in `src/StreetStudies.jl`, or add one with a test.
4. Run `run.jl`, and add the study to the table above.

Rules for each study:

- One test decides. All other tests are exploratory: they give ideas and no proof. A test that someone thought of after seeing the data
  is always exploratory.
- Say how many observations are needed, and stop there. Do not stop early because the result looks good.
- Cars on the same day are not independent: weather, school and holidays change all of them. Compare days with days.
- Give the size of an effect with its interval, not only p. "Not rejected" does not mean "no effect". It can mean "too little data".
- Write down other explanations, also when they are bad for the campaign.
- No license plates, faces, names, or addresses of persons. This repository is public.

## Make the report

The report is not written yet. It can use these parts as they are: for each study the question and the plan from its `README.md`, the
numbers and tables from `results.md`, then the limits and the log. The table at the top of this page is the summary.

## Words

| Word | Meaning |
| --- | --- |
| Null hypothesis | The dull explanation that we try to reject |
| p | How often chance alone gives a result at least this strong, when the null hypothesis is true. Not the chance that the theory is true. |
| 95% interval | The sizes that fit the data. Of 100 such intervals, about 95 contain the true value. |
| Power | The chance that a test shows an effect that is really there |
| Exploratory | Made after seeing data. An idea to test, not a result. |
