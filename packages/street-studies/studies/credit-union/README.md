# Do many drivers use Dement Street to reach the credit union?

Numbers: [results.md](results.md). Calculations: [study.jl](study.jl).

## Background

Redstone Federal Credit Union has a drive-through teller station at 511 Andrew Jackson Way, near McCullough Avenue. A neighbor thinks
that many cars on Dement Street only use it to get there: north on Dement from Pratt Avenue, then right on McCullough.

It matters for the plans. If it is true, a one-way street to the south would block this route, and some of the traffic would leave
Dement. If it is false, a one-way street mostly makes the trips of neighbors longer.

Facts that we have:

- The tellers work Monday to Friday 9 am to 5 pm and Saturday 9 am to 1 pm. The ATM works all day, every day.
  ([Redstone](https://redfcu.org/location), read on December 31, 2026)
- On federal holidays the branches are closed. On Christmas Eve 2026 they closed at 1 pm.

## Hypotheses

| | |
| --- | --- |
| Null hypothesis | At most **10%** of the northbound cars that drive through on Dement go to the credit union. |
| Theory | More than 10% do. We take "a lot" as 25% or more. |

10% is a choice, not a measurement: 1 car in 10 is too few to call "a lot", and too few to notice if they were gone. Change it only
before the first count.

## Test 1: turn counts. This test decides.

Planned on December 31, 2026, before any count.

A person stands where both the corner of Dement and McCullough and the entrance of the credit union are in view, and follows each
northbound car. If one person cannot see both, two people count together, or count from a video of their own.

1. Count on at least **3 different normal weekdays**, from January 4, 2027, between 9 am and 5 pm. Not on a federal holiday.
2. Count both in the morning and in the afternoon, in sessions of 1 to 2 hours. Choose the times before you go.
3. Write one row for each session in [`turn-counts.csv`](turn-counts.csv).
4. Stop after the session in which you have both 3 days and **100** cars that drove through. Do not stop earlier, and do not look at the
   test before that.
5. Run `run.jl` as in the [main page](../../README.md#run-it).

| Column | What to write |
| --- | --- |
| `date`, `start`, `end` | `2027-01-05`, `09:00`, `10:30` |
| `observer` | Initials, or `A` and `B`. Commas are not allowed. |
| `northbound` | All cars that come north on Dement to McCullough |
| `started_on_dement` | Those that came out of a driveway or a parking place on Dement. They live or visit here and do not cut through. |
| `entered_credit_union` | Cars that drove through and entered the credit union |
| `turned_toward_jackson_only` | Turned right to Andrew Jackson and did not enter |
| `went_straight`, `turned_left` | The others |
| `note` | Weather, or anything unusual. No plates and no names. |

`entered_credit_union`, `turned_toward_jackson_only`, `went_straight` and `turned_left` count only cars that drove through, so they add
up to `northbound` minus `started_on_dement`.

Test: exact binomial, one-sided, 5%. Decision:

| Result | What we may say |
| --- | --- |
| Rejected, and the low end of the interval is 25% or more | "At least a quarter of the cars that drive north through Dement go to the credit union." |
| Rejected | "More than 10% do", with the interval |
| Not rejected | "We could not show it." If the high end of the interval is below 25%: "It is less than a quarter." |

## Test 2: open days against closed days. Exploratory.

If the theory is true, a larger share of the cars goes north on days when the tellers work. Each day is one value, because the cars of a
day are not independent. The test tries all ways to divide the days into two groups.

This test was made after we saw that more cars go north, and with holiday weeks. So it cannot prove the theory. Other reasons for the
same result:

- Work, school, deliveries and other shops are also different on a Sunday or a holiday.
- Drivers who come back the same way add a southbound car. Then the theory can be true and the test shows nothing.
- It uses only cars with a measured speed. If the camera measures one direction better, the share is wrong. This matters less for the
  difference between days.

## Test 3: closing time. Exploratory.

If the theory is true, traffic falls when the tellers close at 5 pm. But in December it is also dark then. So the same hour on closed
days is the comparison.

## Better data for tests 2 and 3

The database has the direction and the time of each car. This gives all cars by hour and direction. It only reads:

```sh
# Run on: reckless
sudo -u frigate_events psql frigate_events --csv <<'SQL' > hourly-direction.csv
SET TIME ZONE 'America/Chicago';
SELECT start_time::date AS date, extract(hour FROM start_time)::int AS hour, direction, count(*) AS cars
FROM reporting.observations
WHERE camera = 'driveway' AND label = 'car' AND direction IS NOT NULL
GROUP BY 1, 2, 3 ORDER BY 1, 2, 3;
SQL
```

The first line of the file is `SET`. `study.jl` does not read this file yet. Ideas for its use, written before anyone looked at it:

- On open weekdays, is the north share from 9 am to 5 pm larger than on closed days in the same hours?
- On Saturdays, does the north share fall after 1 pm, and not on Sundays?
- January 18 and February 15, 2027 are federal holidays on a Monday. Is the north share lower than on the Mondays before and after?

## Limits

- The count shows where cars go, not why. A driver to the credit union can have another stop on the way.
- It does not show where the cars come from, or which street they would use if Dement were one-way. That needs a count at Pratt Avenue.
- It says nothing about southbound cars.
- People who are seen counting can change how drivers behave. They hardly change where drivers go.

## Log

| Date | What happened |
| --- | --- |
| 2026-12-31 | Looked at the counts of 11 days and saw more cars to the north. Made tests 2 and 3 with these days. Wrote the plan for test 1. |
