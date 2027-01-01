# Results: the credit union

<!-- Made by `street-studies`. Do not edit: change study.jl or the data, and run it again. -->

The plan, the reasons and the limits are in [README.md](README.md). Camera data: 11 full days, 2026-12-20 to 2026-12-30.

## Test 1: turn counts at McCullough Avenue (decides)

**Not done yet.** `turn-counts.csv` has no counts.

What a count can show, when "at most 10%" is the null hypothesis:

| True share that goes to the credit union | Cars needed for an 80% chance to show it | Chance with 100 cars |
| --- | --- | --- |
| 15% | 299 | 43% |
| 20% | 89 | 87% |
| 25% | 44 | 99% |
| 30% | 29 | 100% |
| 40% | 16 | 100% |

With 100 cars, 16 or more must enter the credit union. About 15 northbound cars with a measured speed pass the camera in an hour on a weekday, so 100 cars take about 6 hours.

## Test 2: open days against closed days (exploratory)

| Day | | Cars | Measured north | Measured south | North share | Group |
| --- | --- | --- | --- | --- | --- | --- |
| 2026-12-20 | Sun | 143 | 73 | 68 | 52% | closed |
| 2026-12-21 | Mon | 292 | 164 | 124 | 57% | open |
| 2026-12-22 | Tue | 314 | 185 | 125 | 60% | open |
| 2026-12-23 | Wed | 252 | 134 | 97 | 58% | open |
| 2026-12-24 | Thu | 164 | 84 | 56 | 60% | not used: open for a part of the day |
| 2026-12-25 | Fri | 66 | 32 | 25 | 56% | closed |
| 2026-12-26 | Sat | 147 | 72 | 63 | 53% | not used: open for a part of the day |
| 2026-12-27 | Sun | 146 | 60 | 49 | 55% | closed |
| 2026-12-28 | Mon | 247 | 122 | 102 | 54% | open |
| 2026-12-29 | Tue | 279 | 155 | 110 | 58% | open |
| 2026-12-30 | Wed | 271 | 166 | 100 | 62% | open |

- North share of all cars together: 58% on 6 open days, 54% on 3 closed days
- Each day as one value: 4.0 points more to the north on open days, one-sided p = 0.036 (84 ways to divide the days)
- With the days that were open for a part of the day as open days: 3.6 points, p = 0.048
- Each car as one value (Fisher, two-sided): p = 0.143

The chance that this comparison shows an effect of 5 points, with the scatter of the open days (2.7 points):

| Open days | Closed days | Chance |
| --- | --- | --- |
| 6 | 3 | 34% |
| 10 | 5 | 49% |
| 20 | 6 | 61% |
| 30 | 8 | 69% |

## Test 3: does the traffic fall when the tellers close at 5 pm? (exploratory)

| Group | Cars from 4 to 5 pm | Cars from 5 to 6 pm | Left |
| --- | --- | --- | --- |
| open | 174 | 36 | 21% |
| closed | 33 | 6 | 18% |

The fall is about the same on days when the credit union is closed (Fisher, two-sided: p = 1.0). So the closing time does not explain it.
