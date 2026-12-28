# The average rating fell 4%. Are people less happy?

**Short answer: most people aren't, but the most active ones did get harsher.** From 2013 to 2022 the overall average rating fell from 3.65 to 3.50 stars, but
the average *per person* rose from 3.72 to 3.77. Two-thirds of the fall came from 272 very active
users, under 3% of everyone who rated in 2022.

![Overall average vs average per person, 2010 to 2022](img/rating_drop.svg)

## What happened

The overall average counts every rating once, so a person who rates 1,000 movies counts 1,000 times.
Splitting the 0.146-star fall by how active each user was that year:

| Ratings in the year | Users 2013 → 2022 | Share of ratings | Their average | Mix effect | Rate effect | Part of the fall |
|---|---:|---:|---:|---:|---:|---:|
| Under 100 | 6,432 → 7,584 | 39.1% → 26.3% | 3.73 → 3.78 | -0.023 | +0.016 | 4% |
| 100 to 499 | 1,389 → 2,006 | 46.3% → 44.4% | 3.67 → 3.58 | -0.001 | -0.042 | 30% |
| **500 or more** | **104 → 272** | **14.7% → 29.3%** | **3.36 → 3.14** | **-0.048** | **-0.049** | **66%** |
| Total | 7,925 → 9,862 | 100% | 3.65 → 3.50 | -0.072 | -0.074 | 100% |

- **Mix effect:** the group became a bigger or smaller share of all ratings.
- **Rate effect:** the group itself started rating higher or lower.

The heaviest raters doubled their share *and* got harsher. Both mattered about equally.

A second split, by cause: 39% of the fall is lower-rated movies being rated, 49% is harsher people doing more
of the rating, and 12% is neither.

## Recommendation

1. **Don't read the 4% fall as every user being less satisfied.** Report the average per person next to the overall average.
2. **Limit each person's weight.** Counting at most 100 ratings per person per year shrinks the fall from 0.146 to 0.028 stars.
3. **Look at the 100-to-499 group next.** Their own average fell 0.09 stars, and there are 2,006 of them, so
   it is a good place to look for a real change in opinion.

## Where the finding holds, and where it doesn't

| Test | Result |
|---|---|
| Different line for "power user" (300 / 500 / 1,000 ratings) | They explain 75% / 66% / 49% of the fall |
| Different starting year (2010 to 2021) | Power users explain at least 40% of the fall from every start year |
| Per-person average from a later start | **Weaker.** Most of the rise is one jump in 2015, when active users doubled. From 2015 to 2022 it fell 0.03 |
| Only people with 20+ ratings that year | Holds: per-person average still rises 0.03 |
| Only people with 50+ ratings that year | **Breaks:** per-person average falls 0.07 |
| 2021 to 2022 only | **Breaks:** both averages fell (overall 0.083, per person 0.037) |

So the fair reading is: the *typical, lighter* user did not get harsher between 2013 and 2022, active users did, and 2022
was a weaker year for everyone.

## Limits

- This shows **where** the fall came from, not **why** heavy raters became harsher.
- 2013 was chosen because it is the peak year. The table above shows what changes with other years.
- About 80% of users were active in only one calendar year, so a changed opinion can't always be told apart from a new,
  harsher person. In the split by cause, that lands in "people".
- MovieLens users chose to join and rate. They don't represent all moviegoers.

## Method

The split is a **Kitagawa decomposition**, the same mix-versus-rate idea used in price-volume-mix analysis.
Weights are the midpoint of the two years, so the parts add up to the real change with nothing left over. The script
checks this for every pair of years and stops with an error if it is ever off.

- Query: [sql/09_rating_drop.sql](../sql/09_rating_drop.sql)
- Full output: [results/09_rating_drop_output.txt](results/09_rating_drop_output.txt)
- Chart: [scripts/make_rating_drop_chart.py](../scripts/make_rating_drop_chart.py)
