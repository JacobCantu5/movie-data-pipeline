# Pipeline timings (clean run)

Measured on 2026-12-23, 21:19–21:55, during the clean-clone test: a fresh copy of the repository
(only the files Git would hold), followed step by step from the README into a new database
`movielens_cleantest`. Machine: Windows 11 ARM64, Snapdragon X2 Elite, 24 GB RAM, PostgreSQL 18.6, local SSD.

**Why only these times count:** earlier the same day the laptop went into Modern Standby several times
mid-query, and those runs show inflated times (e.g. 12 min 44 s for the transform). For this run a
keep-awake request was active, and the Windows System log shows **0 standby events (Kernel-Power 506/507)
between 21:19 and 21:55**. Earlier timings are not used anywhere.

## Full pipeline: `bash scripts/run_pipeline.sh` (32,000,204 ratings)

| Step | Script | Time |
|---|---|---:|
| Bulk load 4 CSVs into staging (`\copy`) | 01_staging.sql | 52 s |
| Create 3NF tables | 02_schema.sql | 0 s |
| Transform staging → ref (pre-flight cast check + inserts, 1 transaction) | 03_transform.sql | 4 min 1 s |
| 40 validation checks | 04_validation.sql | 5 min 52 s |
| 7 PKs, 2 unique keys, 7 FKs, 4 indexes | 05_indexes.sql | 1 min 49 s |
| 5 materialized summary views | 06_views.sql | 16 min 29 s |
| BI star schema | 06b_bi_layer.sql | 1 min 50 s |
| 9 analysis queries | 07_analysis.sql | 1 min 8 s |
| **Total** | | **32 min 1 s** |

Added later and not in the total: `09_rating_drop.sql` took 73 s and 79 s in two separate runs on 2026-12-28.

Results of this run: validation 39 PASS / 1 WARN / 0 FAIL, and the analysis output is identical, line for line,
to `docs/results/07_analysis_output.txt` from the original build (ignoring timing lines).
Database size after the full build: 5,460 MB (plus about 1.2 GB for the zip and the extracted CSVs).

The sample run (`data/sample`, 100k ratings) took 23 s end to end.

## Benchmark: build keys before or after the bulk load?

`sql/bench/load_order_benchmark.sql`: the same 2,000,000 randomly ordered ratings loaded two ways, with
a primary key (user_id, movie_id), 2 foreign keys and 1 secondary index. Run 21:51–21:55, 0 standby events.

| Variant | Insert | Build PK | Build FKs | Build index | **Total** |
|---|---:|---:|---:|---:|---:|
| A: keys + index exist, then load | 104.5 s | (during load) | (during load) | (during load) | **104.6 s** |
| B: load bare table, then build | 5.4 s | 2.7 s | 2.0 s | 2.0 s | **12.1 s** |

**Loading first and building afterwards was 8.6× faster.** In A, each of the 2M inserts updates two
B-trees at a random position and runs two foreign-key lookups. In B, each index is built in one sorted
pass and each foreign key is checked with one set-based join.

## Where to look next (Phase 2 performance work)
- `06_views.sql` takes half the runtime. `mv_kpi_overall` runs two `count(DISTINCT)` over 32M rows, and
  several views re-scan `ratings`. Candidates: one shared aggregation pass, or deriving
  the KPI distinct counts from the smaller `mv_movie_year` / `mv_user_year`.
- `04_validation.sql` (5 min 52 s) re-scans `ratings` for each check. Many checks could share one pass.
