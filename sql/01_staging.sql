-- 01_staging.sql
-- Create the staging tables and bulk-load the raw CSVs into them.
--
-- Run from the repo root, pointing datadir at the folder holding the 4 CSVs:
--   psql -d movielens -v ON_ERROR_STOP=1 -v datadir=data/raw/ml-32m -f sql/01_staging.sql
-- (use data/sample for the small test set)
--
-- Design choices:
--   * Every column is TEXT. COPY is all-or-nothing, so one malformed value in a typed column
--     would abort a 32M-row load. Text never fails; type problems are found and counted in SQL
--     during the transform (03_transform.sql) instead.
--   * Tables are UNLOGGED: no write-ahead log, so loading is faster. If the server crashes the
--     tables are emptied, which is fine because staging is always rebuilt from the CSVs.
--   * No keys or indexes here: staging is a faithful copy of the file, including any duplicates,
--     so validation can see them.
--   * Re-running this script drops and reloads staging. It never touches ref.
--   * \copy (client-side) instead of COPY (server-side): the server process does not need
--     filesystem access to the CSVs and the role does not need superuser rights.

\timing on

DROP TABLE IF EXISTS staging.ratings_raw, staging.tags_raw, staging.movies_raw, staging.links_raw;

CREATE UNLOGGED TABLE staging.movies_raw (
    movie_id  text,
    title     text,
    genres    text
);

CREATE UNLOGGED TABLE staging.links_raw (
    movie_id  text,
    imdb_id   text,
    tmdb_id   text
);

CREATE UNLOGGED TABLE staging.ratings_raw (
    user_id   text,
    movie_id  text,
    rating    text,
    ts        text
);

CREATE UNLOGGED TABLE staging.tags_raw (
    user_id   text,
    movie_id  text,
    tag       text,
    ts        text
);

-- psql does not expand variables inside \copy, but it does inside \cd,
-- so move into the data folder and load by file name.
\cd :datadir

-- HEADER skips the header row. CSV mode handles the quoted titles/tags and the CRLF line endings.
\copy staging.movies_raw  FROM 'movies.csv'  WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy staging.links_raw   FROM 'links.csv'   WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy staging.ratings_raw FROM 'ratings.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy staging.tags_raw    FROM 'tags.csv'    WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')

-- Refresh planner statistics for the freshly loaded tables.
ANALYZE staging.movies_raw, staging.links_raw, staging.ratings_raw, staging.tags_raw;

\timing off

SELECT 'movies_raw'  AS table_name, count(*) AS row_count FROM staging.movies_raw
UNION ALL SELECT 'links_raw',   count(*) FROM staging.links_raw
UNION ALL SELECT 'ratings_raw', count(*) FROM staging.ratings_raw
UNION ALL SELECT 'tags_raw',    count(*) FROM staging.tags_raw;
