-- 06b_bi_layer.sql
-- The layer a reporting tool connects to: a small star schema in the "bi" schema.
--   psql -d movielens -v ON_ERROR_STOP=1 -f sql/06b_bi_layer.sql
-- Run after 06_views.sql. Re-run after every reload.
--
-- Why a separate layer:
--   * Tools that browse information_schema list tables and plain views, but NOT materialized views
--     (they are missing from information_schema). So bi.* are plain views over the
--     materialized views: the tool sees them, and reading them is instant.
--   * A report only needs to know the bi schema. The base tables can change without breaking the report.
--
-- Why movie x year and user x year grains:
--   "Movies rated" and "active users" are DISTINCT counts. A user active in 2015 and 2016 must
--   count once for "2015-2016", so yearly distinct counts cannot be added up. At movie x year
--   (487,840 rows) and user x year (309,819 rows) grain, a distinct count is correct
--   for ANY year selection, and still reads about 0.8M rows instead of 32M.
--
-- Star schema:
--   fact_movie_year (movie_id, rating_year, rating_count, rating_sum)
--   fact_user_year  (user_id,  rating_year, rating_count)
--   dim_year        (rating_year, is_partial_year)       -> filters both facts
--   dim_movie       (movie_id, title, release_year, ...) -> filters fact_movie_year
--   dim_genre       (genre_name)  -> bridge_movie_genre (movie_id, genre_name) -> dim_movie
--   kpi_check       one row of SQL totals, used only to reconcile a report

SET search_path TO ref;
\timing on

DROP SCHEMA IF EXISTS bi CASCADE;
DROP MATERIALIZED VIEW IF EXISTS mv_movie_year, mv_user_year CASCADE;

CREATE MATERIALIZED VIEW mv_movie_year AS
SELECT movie_id,
       extract(year FROM rated_at AT TIME ZONE 'UTC')::int AS rating_year,
       count(*)                                            AS rating_count,
       sum(rating)                                         AS rating_sum
FROM ratings
GROUP BY 1, 2;
CREATE UNIQUE INDEX ON mv_movie_year (movie_id, rating_year);

CREATE MATERIALIZED VIEW mv_user_year AS
SELECT user_id,
       extract(year FROM rated_at AT TIME ZONE 'UTC')::int AS rating_year,
       count(*)                                            AS rating_count
FROM ratings
GROUP BY 1, 2;
CREATE UNIQUE INDEX ON mv_user_year (user_id, rating_year);

ANALYZE mv_movie_year, mv_user_year;

CREATE SCHEMA bi;

CREATE VIEW bi.fact_movie_year AS
SELECT movie_id, rating_year, rating_count, rating_sum FROM ref.mv_movie_year;

CREATE VIEW bi.fact_user_year AS
SELECT user_id, rating_year, rating_count FROM ref.mv_user_year;

CREATE VIEW bi.dim_year AS
SELECT rating_year, is_partial_year,
       CASE WHEN is_partial_year THEN 'Partial' ELSE 'Full' END AS year_coverage
FROM ref.mv_ratings_by_year;

CREATE VIEW bi.dim_movie AS
SELECT movie_id, title, release_year, genre_list,
       rating_count AS lifetime_rating_count       -- for the "minimum ratings" filter
FROM ref.mv_movie_stats;

CREATE VIEW bi.dim_genre AS
SELECT genre_name FROM ref.genres;

CREATE VIEW bi.bridge_movie_genre AS
SELECT movie_id, genre_name FROM ref.mv_movie_genre;

CREATE VIEW bi.kpi_check AS
SELECT total_ratings, round(rating_sum / total_ratings, 4) AS avg_rating,
       movies_rated, active_users
FROM ref.mv_kpi_overall;

\timing off
SELECT 'fact_movie_year' AS view_name, count(*) AS row_count FROM bi.fact_movie_year
UNION ALL SELECT 'fact_user_year',     count(*) FROM bi.fact_user_year
UNION ALL SELECT 'dim_year',           count(*) FROM bi.dim_year
UNION ALL SELECT 'dim_movie',          count(*) FROM bi.dim_movie
UNION ALL SELECT 'dim_genre',          count(*) FROM bi.dim_genre
UNION ALL SELECT 'bridge_movie_genre', count(*) FROM bi.bridge_movie_genre
UNION ALL SELECT 'kpi_check',          count(*) FROM bi.kpi_check;
