# Raw data profile: MovieLens 32M

Measured on 2026-12-23 with `python -I scripts/profile_raw.py data/raw/ml-32m` (runtime 2 min 25 s).
Every number below comes from that run, not from the published totals.

## Integrity
- `ml-32m.zip` MD5 `d472be332d4daa821edc399621853b57` matches GroupLens' published `ml-32m.zip.md5`.
- All four CSV MD5s match the README (`links 8f0338…`, `movies 0df908…`, `ratings cf12b7…`, `tags 963bf4…`).
- Files: UTF-8, no BOM, **CRLF** line endings, one header row, quoted fields where needed.
  Every row has the expected field count. No title contains an embedded newline.

## Record counts vs published totals
| File | Records | Published | Match |
|---|---:|---:|---|
| ratings.csv | 32,000,204 | 32,000,204 | yes |
| tags.csv | 2,000,072 | 2,000,072 | yes |
| movies.csv | 87,585 | 87,585 | yes |
| links.csv | 87,585 | n/a | one per movie |
| distinct users (ratings ∪ tags) | 200,948 | 200,948 | yes |

## Findings that drive the schema
- **Ratings key:** 0 duplicate (userId, movieId) pairs, and the file is sorted as documented.
  So `(user_id, movie_id)` works as the composite PK.
- **Rating values:** exactly the 10 half-star values 0.5–5.0, with no blanks. That supports `CHECK (rating BETWEEN 0.5 AND 5.0 AND rating*2 = floor(rating*2))`.
- **Tags:** a user often tags the same movie several times (1,650,030 adjacent same-pair rows),
  so tags need a surrogate `tag_id`, not a (user, movie) key. Exact duplicate rows are checked in staging.
- **Users:** all 15,848 tagging users also rated something (0 tag-only users), so `users` = 200,948.
- **Movies rated:** 84,432 of 87,585 movies have a rating. The other 3,153 appear only through tags.
- **Orphans:** 0 movieIds in ratings, tags or links are missing from movies.csv.
- **links:** imdbId is never blank, and 46,596 values have leading zeros (lengths 7 and 8), so store it as **text**.
  124 tmdbIds are blank, so the column is **nullable**.
- **Genres:** 20 tokens. The README's list is out of date: the data uses `Children` (not `Children's`)
  and also contains `IMAX`. 7,080 movies carry the placeholder `(no genres listed)`.
- **Release year:** 86,968 titles end in `(YYYY)` (range 1874–2023). 614 have no year.
  3 are irregular: `…(1983))`, `The Naked Truth (1957) (Your Past Is Showing)`, `Death Note … (2006–2007)`.
- **Time range (UTC):** ratings run 1995-01-09 → 2023-10-13 and tags run 2005-12-24 → 2023-10-12.
  The README's "October 12" is probably US local time.
- **Partial years:** 1995 has only **4** ratings, and 2023 stops in mid-October. Both must be flagged or
  excluded from trend analysis. 2015 jumps from 518,537 to 1,743,866 ratings, which is worth investigating before drawing trends.

## Ratings per UTC year
1995=4, 1996=1,571,368, 1997=685,388, 1998=301,691, 1999=1,174,629, 2000=1,912,322, 2001=1,160,098,
2002=849,762, 2003=1,011,000, 2004=1,139,068, 2005=1,752,573, 2006=1,141,704, 2007=1,023,813,
2008=1,117,071, 2009=890,696, 2010=860,073, 2011=729,301, 2012=695,493, 2013=563,301, 2014=518,537,
2015=1,743,866, 2016=1,918,739, 2017=1,827,953, 2018=1,391,057, 2019=1,385,467, 2020=1,688,159,
2021=1,239,912, 2022=913,105, 2023=794,054

## Staging load (Step 2, 2026-12-23)
`psql -v datadir=data/raw/ml-32m -f sql/01_staging.sql`, unlogged all-text tables, client-side `\copy`:

Load times from this first run are **not reliable** (the laptop went into standby during the session);
see `docs/timings.md` for the clean run (whole staging step: 52 s).

| Table | Rows loaded | Load time (unreliable) | Size |
|---|---:|---:|---:|
| staging.movies_raw | 87,585 | 0.23 s | 7.3 MB |
| staging.links_raw | 87,585 | 0.15 s | 4.5 MB |
| staging.ratings_raw | 32,000,204 | 66.9 s (~478k rows/s) | 1,822 MB |
| staging.tags_raw | 2,000,072 | 3.9 s | 128 MB |

File counts = staging counts for all four tables.
Spot checks: no trailing carriage returns from CRLF, 124 blank tmdbIds loaded as NULL, UTF-8 intact
(`é` = bytes `c3a9`), titles containing commas parsed as one field.
Tags: 0 exact duplicate rows and 0 repeated (userId, movieId, tag) triples, so that triple is unique
and can be enforced with a UNIQUE constraint alongside the surrogate `tag_id`.
