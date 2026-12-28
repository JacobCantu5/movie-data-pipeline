# Validation results: ref schema

Run: `psql -d movielens -v ON_ERROR_STOP=1 -f sql/04_validation.sql` on 2026-12-23, against the full load.
**Result: 39 PASS, 1 WARN, 0 FAIL.**

The file -> staging step was verified in Step 2: the record counts from `scripts/profile_raw.py`
equal the `COPY` row counts (see `docs/data_profile.md`). Checks 1-4 then tie staging to the
published GroupLens totals, and checks 5-12 tie the final tables to staging.

| # | Category | Check | Expected | Actual | Status |
|--:|---|---|--:|--:|---|
| 1 | row count | staging ratings = published | 32,000,204 | 32,000,204 | PASS |
| 2 | row count | staging tags = published | 2,000,072 | 2,000,072 | PASS |
| 3 | row count | staging movies = published | 87,585 | 87,585 | PASS |
| 4 | row count | staging links = staging movies | 87,585 | 87,585 | PASS |
| 5 | row count | final ratings = staging | 32,000,204 | 32,000,204 | PASS |
| 6 | row count | final tags = staging | 2,000,072 | 2,000,072 | PASS |
| 7 | row count | final movies = staging | 87,585 | 87,585 | PASS |
| 8 | row count | final movie_links = staging | 87,585 | 87,585 | PASS |
| 9 | row count | final users = published | 200,948 | 200,948 | PASS |
| 10 | row count | final users = distinct users in staging ratings + tags | 200,948 | 200,948 | PASS |
| 11 | row count | genres = distinct tokens minus placeholder | 19 | 19 | PASS |
| 12 | row count | movie_genres = tokens minus placeholder | 147,090 | 147,090 | PASS |
| 13-20 | duplicates | every primary and unique key (8 checks) | 0 | 0 | PASS |
| 21-24 | nulls | required columns in movies, ratings, tags, links | 0 | 0 | PASS |
| 25 | nulls | release_year null (614 no year + 3 irregular titles) | 617 | 617 | PASS |
| 26 | nulls | tmdb_id null = blank in source | 124 | 124 | PASS |
| 27-33 | orphans | every foreign key (7 checks) | 0 | 0 | PASS |
| 34 | orphans | users with no ratings and no tags | 0 | 0 | PASS |
| 35 | range | rating outside 0.5-5.0 or not a half star | 0 | 0 | PASS |
| 36 | range | release_year outside 1870-2023 | 0 | 0 | PASS |
| 37 | range | imdb_id not 7-8 digits | 0 | 0 | PASS |
| 38 | dates | rated_at outside 1995-01-01 .. 2023-10-13 UTC | 0 | 0 | PASS |
| 39 | dates | tagged_at outside 1995-01-01 .. 2023-10-13 UTC | 0 | 0 | PASS |
| 40 | dates | ratings dated before the movie's release year | 0 | 1,014 | **WARN** |

## Explanation of the WARN (check 40)
1,014 ratings (0.003% of 32,000,204) on 119 movies are dated earlier than the release year in the title:

| Years early | Ratings | Movies |
|--:|--:|--:|
| 1 | 796 | 98 |
| 2 | 168 | 14 |
| 3 | 35 | 6 |
| 4 | 15 | 1 |

Two real-world causes, neither of them a load error:
- **One year early (79%)**: films shown at festivals or abroad late in year X, whose title carries
  the year of wider release, X+1 (e.g. *Nightwatch (1997)* rated in 1996).
- **Announced films rated in advance**: in 2015 MovieLens listed upcoming blockbusters (movieIds 1229xx)
  and some users rated them before release, e.g. *Avengers: Infinity War - Part II (2019)* (Endgame's
  announced working title), *Pirates of the Caribbean: Dead Men Tell No Tales (2017)*, both first rated in 2015.

Decision: rows are kept unchanged (they are what users actually entered). The check stays as WARN so
any change in the count is noticed. It is far too small to affect yearly or genre averages.
