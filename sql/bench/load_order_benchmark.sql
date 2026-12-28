-- load_order_benchmark.sql
-- Measures: is it faster to load rows into a table that already has its PK, FKs and indexes,
-- or to load a bare table and add them afterwards?  Same 2,000,000 ratings both ways.
-- Uses a throwaway schema "bench" that is dropped at the end. Needs ref.users / ref.movies
-- loaded with their primary keys (run after 05_indexes.sql).
--   psql -d movielens -v ON_ERROR_STOP=1 -f sql/bench/load_order_benchmark.sql

DROP SCHEMA IF EXISTS bench CASCADE;
CREATE SCHEMA bench;
SET search_path TO bench;

-- Source rows, materialized once so both runs read identical, cached input.
CREATE TABLE src AS SELECT * FROM ref.ratings ORDER BY random() LIMIT 2000000;
ANALYZE src;

\timing on

-- A: constraints and indexes exist BEFORE the load (every row maintains them).
\echo '== A: indexes + FKs first, then load'
CREATE TABLE a (LIKE ref.ratings INCLUDING CONSTRAINTS);
ALTER TABLE a ADD PRIMARY KEY (user_id, movie_id),
  ADD FOREIGN KEY (user_id)  REFERENCES ref.users,
  ADD FOREIGN KEY (movie_id) REFERENCES ref.movies;
CREATE INDEX ON a (movie_id);
INSERT INTO a SELECT * FROM src;

-- B: load the bare table, THEN build constraints and indexes in one pass each.
\echo '== B: load first, then indexes + FKs'
CREATE TABLE b (LIKE ref.ratings INCLUDING CONSTRAINTS);
INSERT INTO b SELECT * FROM src;
ALTER TABLE b ADD PRIMARY KEY (user_id, movie_id);
ALTER TABLE b ADD FOREIGN KEY (user_id)  REFERENCES ref.users,
              ADD FOREIGN KEY (movie_id) REFERENCES ref.movies;
CREATE INDEX ON b (movie_id);

\timing off
SELECT (SELECT count(*) FROM a) AS rows_a, (SELECT count(*) FROM b) AS rows_b;
DROP SCHEMA bench CASCADE;
