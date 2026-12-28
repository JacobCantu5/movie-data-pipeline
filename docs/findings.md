# Findings

> The follow-up question, *why* the average fell from 2013 to 2022, is answered in [rating_drop.md](rating_drop.md).

Source: `sql/07_analysis.sql`, output saved in `docs/results/07_analysis_output.txt` (run 2026-12-23).
All averages are weighted by rating count. "Full years" = 1996-2022. 1995 (4 ratings) and
2023 (ends 13 Oct) are partial and excluded from trend conclusions.

## Retest of the resume claim: "average ratings declined over recent years"

**Verdict: partly supported. True from the 2013 peak to 2022, but not a steady decline and not a long-run trend.**

| Measure | Result |
|---|---|
| Peak full year | 2013: 3.6454 |
| Latest full year | 2022: 3.4997 |
| Peak to latest | **-0.146 stars (-4.0%)** |
| Lowest full year | 2004: 3.4307 (lower than 2022) |
| Slope, all full years 1996-2022 | +0.0019 stars/year, R² 0.07: **no long-run decline** |
| Slope, last 10 full years 2013-2022 | -0.0071 stars/year, R² 0.27 |
| Slope, last 5 full years 2018-2022 | -0.0138 stars/year, R² 0.32 |
| Weighted average by period | 1996-2002: 3.5584; 2003-2009: 3.4705; 2010-2016: 3.5659; **2017-2022: 3.5669 (highest)** |

The path is not one-directional:
- 2013 → 2016: fell from 3.6454 to 3.5364
- 2016 → 2020: **rose** to 3.5988
- 2020 → 2022: fell to 3.4997. **2022 had the largest single-year drop of any full year (-0.0831).**

What the data supports saying:
> Average ratings fell 0.15 stars (4%) from their 2013 peak (3.65) to 2022 (3.50), with the
> sharpest one-year drop in 2022. Over 1996-2022 as a whole there is no downward trend.

What it does **not** support: "ratings have been declining for years" as a general statement.

Context, not causes ([rating_drop.md](rating_drop.md) tests these):
- In 2015 volume tripled (518,537 → 1,743,866 ratings; active users 7,101 → 15,661), so the users
  doing the rating changed. The average fell in the two years after.
- Heavy raters rate lower: users with 1,000+ ratings average 3.23, users with 20-49 ratings average 3.76 (Q9).
  So any shift in the mix of light and heavy raters moves the yearly average.
- 2022 has fewer high ratings (46.8% at 4.0 or above, against 49.6-51.2% in 2019-2021) and more low ones (12.9% at 2.0 or below) (Q8).

## Other findings
- **Overall:** 32,000,204 ratings, average 3.5404, 84,432 movies rated, 200,948 active users.
  Averaging the yearly averages would wrongly give 3.5496.
- **Genres (overlapping counts):** Film-Noir (3.92), War (3.79) and Documentary (3.69) are rated
  highest but are among the smallest by volume. Drama has the most ratings and still ranks 5th (3.68).
  Horror (3.30), Comedy (3.43) and Children (3.44) are rated lowest. Genre counts sum to 87,063,720,
  which is 2.7× the real total, because movies have several genres.
- **Top movies** (minimum 9,263 ratings = 99th percentile): The Shawshank Redemption (4.40, 102,929 ratings),
  The Godfather (4.32), Parasite (4.31).
