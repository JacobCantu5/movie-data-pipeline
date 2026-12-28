# Movie Data Pipeline: MovieLens 32M in PostgreSQL

An end-to-end analytics pipeline over **32,000,204 movie ratings**. It bulk-loads the raw files,
transforms them into a validated 3NF PostgreSQL database, analyzes them in SQL, and publishes a small
star schema of summary views ready for a BI tool.

> **Data:** [MovieLens 32M](https://grouplens.org/datasets/movielens/32m/) from GroupLens Research. The files
> are not stored in this repository; download them from that page (239 MB zip, about 1 GB unzipped).

## Key finding: the average rating fell, but the typical user didn't get harsher

![Overall average vs average per person, 2010 to 2022](docs/img/rating_drop.svg)

The overall average rating fell 4% from 2013 to 2022 (3.65 to 3.50), while the average *per person* rose
slightly (3.72 to 3.77). **Two-thirds of the fall came from 272 very active users, under 3% of the total**, who
doubled their share of all ratings and rated more harshly. Counting at most 100 ratings per person shrinks the
fall from 0.146 to 0.028 stars.

**Recommendation:** report the average per person next to the overall average, and limit how much one user can count.
The full write-up includes the tests where this finding weakens or breaks: [docs/rating_drop.md](docs/rating_drop.md).

## Architecture

```mermaid
flowchart LR
    A[MovieLens 32M CSVs<br/>MD5-verified] -->|\copy bulk load| B[staging.*<br/>raw text, unlogged]
    B -->|03_transform.sql<br/>clean + cast, 1 transaction| C[ref.*<br/>3NF tables]
    C -->|05_indexes.sql<br/>PK, FK, indexes after load| C
    C --> V{04_validation.sql<br/>40 checks}
    C -->|06_views.sql| M[materialized views<br/>pre-aggregated]
    M -->|06b_bi_layer.sql| BI[bi.* star schema<br/>~0.8M rows]
    C -->|07_analysis.sql<br/>09_rating_drop.sql| F[findings]
```

| Layer | What it holds | Built by |
|---|---|---|
| `staging` | The 4 CSVs exactly as in the files, every column as text | `sql/01_staging.sql` |
| `ref` | The 3NF model | `sql/02_schema.sql`, `03_transform.sql`, `05_indexes.sql` |
| `ref.mv_*` | Pre-aggregated materialized views (year, genre × year, movie, ...) | `sql/06_views.sql` |
| `bi` | Plain views forming a star schema for reporting tools | `sql/06b_bi_layer.sql` |

Data model: see the ERD in [docs/erd.md](docs/erd.md). Seven tables: `users`, `movies`, `genres`,
`movie_genres`, `ratings`, `tags`, `movie_links`.

## Results

**Data quality** ([docs/validation.md](docs/validation.md)): 40 checks, **39 PASS, 1 WARN, 0 FAIL**.
- Every row count matches the published GroupLens totals: 32,000,204 ratings, 2,000,072 tags, 87,585 movies, 200,948 users.
- 0 duplicate keys, 0 orphaned foreign keys, 0 out-of-range ratings, 0 impossible dates.
- The WARN: 1,014 ratings (0.003%) are dated before the movie's release year. These are real pre-release and
  festival ratings, so they were kept and documented, not deleted.

**Findings** ([docs/findings.md](docs/findings.md)). All averages are weighted by rating count; partial years 1995 and 2023 are excluded.
- Average ratings **fell 0.15 stars (4.0%) from a 2013 peak (3.65) to 2022 (3.50)**, with the sharpest
  one-year drop in 2022. Across 1996–2022 there is **no long-run decline** (trend +0.002 stars/year),
  and ratings rose between 2016 and 2020.
- Heavy raters are harsher: users with 1,000+ ratings average 3.23, against 3.76 for users with 20–49.
- Film-Noir (3.92) and War (3.79) are rated highest but are small genres. Horror (3.30) and Comedy (3.43) are rated lowest.
- Top movie among those with at least 9,263 ratings (the 99th percentile): *The Shawshank Redemption*, 4.40 from 102,929 ratings.

**Pipeline** ([docs/timings.md](docs/timings.md)): a clean clone rebuilds everything from the raw files in **32 min** following only this README (measured before `09_rating_drop.sql` was added; it takes about 75 s more). A benchmark showed that loading first and building keys and indexes afterwards was **8.6× faster** than loading into an indexed table (12.1 s vs 104.6 s for 2M rows).

## How to run it

Tested on Windows 11 (ARM64) with Git Bash, PostgreSQL 18.6 and Python 3.15. About 7 GB of free disk space is needed (5.5 GB database + 1.2 GB downloaded files).

### 1. Prerequisites
- PostgreSQL 16 or newer (the transform uses `pg_input_is_valid()`), with `psql`
- Git Bash (Windows) or any POSIX shell; Python 3 (only for the data profile)

### 2. Database role (once, as the postgres superuser, e.g. in pgAdmin's Query Tool)
```sql
CREATE ROLE movielens_app LOGIN CREATEDB PASSWORD 'choose-a-password';
```
The pipeline runs as this role. It can create and own its own database but is not a superuser.

### 3. Configure
```bash
cp .env.example .env      # then put your password (and psql path if needed) in .env
set -a; source .env; set +a
"$PSQL" -d postgres -v ON_ERROR_STOP=1 -f sql/00_setup.sql    # creates database + schemas
```

### 4. Get the data
Download `ml-32m.zip` from https://grouplens.org/datasets/movielens/32m/ and unzip it into `data/raw/`,
so that `data/raw/ml-32m/ratings.csv` exists. Verify it:
```bash
md5sum data/raw/ml-32m/*.csv       # must match the checksums in the README and in checksums.txt
python -I scripts/profile_raw.py data/raw/ml-32m    # optional: profile of the raw files (~2.5 min)
```
On some Windows machines `curl` rejects files.grouplens.org's certificate, because its root CA
(emSign Root CA – G1) is missing from the Windows store. Pass Git's CA bundle instead of disabling
verification: `curl --cacert "C:/Program Files/Git/clangarm64/etc/ssl/certs/ca-bundle.crt" -O <url>`
(on x64 Git the path uses `mingw64`).

### 5. Run the pipeline
```bash
bash scripts/make_sample.sh                 # small test set in data/sample
bash scripts/run_pipeline.sh data/sample    # quick test run (count checks FAIL by design on the sample)
bash scripts/run_pipeline.sh                # full run on data/raw/ml-32m
```
The script runs `01` to `07` and then `09` in order, logs each step to `logs/`, stops on the first error, and fails
if validation has a FAIL. Each run rebuilds `staging` and `ref` from scratch.

## Repository layout
```
sql/00_setup.sql            database + schemas
sql/01_staging.sql          raw CSVs -> staging (\copy)
sql/02_schema.sql           3NF tables (types, NOT NULL, CHECK)
sql/03_transform.sql        staging -> ref (one transaction, pre-flight cast check)
sql/04_validation.sql       40 PASS/FAIL/WARN checks
sql/05_indexes.sql          PKs, unique keys, FKs, secondary indexes (after load)
sql/06_views.sql            materialized summary views
sql/06b_bi_layer.sql        bi star schema for reporting tools
sql/07_analysis.sql         9 business questions (CTEs, window functions, joins, subqueries, CASE)
sql/09_rating_drop.sql      why the average fell: mix vs rate split, robustness tests, self-checks
sql/bench/                  load-order benchmark (indexes before vs after load)
scripts/                    profile, sample builder, pipeline runner, chart
docs/                       rating-drop write-up, ERD, data profile, validation, findings, timings, query output
```

## Limitations
- **MovieLens users are not a random sample of moviegoers.** They are enthusiasts who chose to rate, and
  every user in the dataset rated at least 20 movies. Results describe this community, not audiences in general.
- **Rating year is when the rating was made**, not when the film was released. A change in yearly
  averages can come from who is rating, or which films they rate, rather than from opinions changing.
  [docs/rating_drop.md](docs/rating_drop.md) separates
  these for 2013 to 2022, but shows where the change came from, not why.
- 1995 (4 ratings) and 2023 (data ends 13 October) are partial years and excluded from trends.
- 617 movies have no release year (no trailing "(YYYY)" in the title), and 7,080 movies have no genre.
- Genres overlap: a movie with three genres counts in all three, so genre totals exceed the overall total.

## Data source and license
This project uses the **MovieLens 32M** dataset from GroupLens Research, University of Minnesota.
The raw data is not included in this repository. Download it from GroupLens.

> F. Maxwell Harper and Joseph A. Konstan. 2015. The MovieLens Datasets: History and Context.
> ACM Transactions on Interactive Intelligent Systems (TiiS) 5, 4: 19:1–19:19. https://doi.org/10.1145/2827872

Use follows the GroupLens usage license: research and educational use only, no commercial use without
permission, and no endorsement by the University of Minnesota or GroupLens is stated or implied.
