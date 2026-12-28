-- 06_views.sql
-- Summary views for reporting and the analysis, built on the ref schema.
--   psql -d movielens -v ON_ERROR_STOP=1 -f sql/06_views.sql
-- Re-run after every reload (it drops and recreates the views), or refresh in place with:
--   REFRESH MATERIALIZED VIEW ref.mv_ratings_by_year;   (etc.)
--
-- Design rules:
--   * MATERIALIZED views: a report reads a few thousand pre-aggregated rows instead of
--     scanning 32M ratings on every refresh. The trade-off: they are a snapshot and must be
--     refreshed after the base tables change.
--   * Every view carries rating_count AND rating_sum, not only the average, so any
--     roll-up (all years, several genres, a slicer selection) can be computed as a WEIGHTED
--     average: sum(rating_sum) / sum(rating_count). Never average the averages.
--   * Years are calendar years in UTC: extract(year FROM rated_at AT TIME ZONE 'UTC').
--     Without AT TIME ZONE the result depends on the session time zone, and a rating made at
--     2016-01-01 03:00 UTC would land in 2015 for a viewer in Chicago.
--   * is_partial_year flags the first and last year of the data: 1995 holds only 4 ratings
--     (MovieLens test period) and 2023 stops on 13 October. Trend analysis excludes them.
--   * GENRE TOTALS OVERLAP: a movie with 3 genres counts in all 3, so the genre rows add up to
--     MORE than the overall total. Overall numbers always come from the non-genre views.

SET search_path TO ref;
\timing on

DROP MATERIALIZED VIEW IF EXISTS mv_kpi_overall, mv_ratings_by_year, mv_genre_year,
                                 mv_movie_stats, mv_movie_genre CASCADE;

-- 1. One row: the headline KPIs.
CREATE MATERIALIZED VIEW mv_kpi_overall AS
SELECT
    count(*)                              AS total_ratings,
    sum(rating)                           AS rating_sum,
    round(avg(rating), 4)                 AS avg_rating,
    count(DISTINCT movie_id)              AS movies_rated,
    count(DISTINCT user_id)               AS active_users,       -- users with >= 1 rating
    min(rated_at)                         AS first_rated_at,
    max(rated_at)                         AS last_rated_at
FROM ratings;

-- 2. One row per calendar year (UTC).
--    active_users and movies_rated are DISTINCT counts: they cannot be summed across years
--    (a user active in 2015 and 2016 would be counted twice). Use mv_kpi_overall for totals.
CREATE MATERIALIZED VIEW mv_ratings_by_year AS
WITH yearly AS (
    SELECT
        extract(year FROM rated_at AT TIME ZONE 'UTC')::int  AS rating_year,
        count(*)                                             AS rating_count,
        sum(rating)                                          AS rating_sum,
        count(DISTINCT user_id)                              AS active_users,
        count(DISTINCT movie_id)                             AS movies_rated,
        min(rated_at)                                        AS first_rated_at,
        max(rated_at)                                        AS last_rated_at
    FROM ratings
    GROUP BY 1
)
SELECT
    rating_year,
    rating_count,
    rating_sum,
    round(rating_sum / rating_count, 4)                      AS avg_rating,
    active_users,
    movies_rated,
    first_rated_at,
    last_rated_at,
    rating_year IN ((SELECT min(rating_year) FROM yearly),
                    (SELECT max(rating_year) FROM yearly))   AS is_partial_year
FROM yearly;

-- 3. One row per genre per year. Overlapping: see the header note.
--    The partial-year flag is taken from mv_ratings_by_year so both views always agree.
CREATE MATERIALIZED VIEW mv_genre_year AS
WITH genre_year AS (
    SELECT
        g.genre_name,
        extract(year FROM r.rated_at AT TIME ZONE 'UTC')::int AS rating_year,
        count(*)                                             AS rating_count,
        sum(r.rating)                                        AS rating_sum,
        count(DISTINCT r.movie_id)                           AS movies_rated
    FROM ratings r
    JOIN movie_genres mg ON mg.movie_id = r.movie_id
    JOIN genres g        ON g.genre_id  = mg.genre_id
    GROUP BY 1, 2
)
SELECT
    gy.genre_name,
    gy.rating_year,
    gy.rating_count,
    gy.rating_sum,
    round(gy.rating_sum / gy.rating_count, 4)                AS avg_rating,
    gy.movies_rated,
    y.is_partial_year
FROM genre_year gy
JOIN mv_ratings_by_year y USING (rating_year);

-- 4. One row per movie that has at least one rating: for "top movies" tables.
--    Reports apply a minimum rating_count so a film with 3 ratings cannot top the list.
CREATE MATERIALIZED VIEW mv_movie_stats AS
SELECT
    m.movie_id,
    m.title,
    m.release_year,
    s.rating_count,
    s.rating_sum,
    round(s.rating_sum / s.rating_count, 4)                  AS avg_rating,
    s.first_rated_at,
    s.last_rated_at,
    coalesce(gl.genre_list, '(no genres listed)')            AS genre_list
FROM (
    SELECT movie_id, count(*) AS rating_count, sum(rating) AS rating_sum,
           min(rated_at) AS first_rated_at, max(rated_at) AS last_rated_at
    FROM ratings
    GROUP BY movie_id
) s
JOIN movies m USING (movie_id)
LEFT JOIN (
    SELECT mg.movie_id, string_agg(g.genre_name, ', ' ORDER BY g.genre_name) AS genre_list
    FROM movie_genres mg JOIN genres g USING (genre_id)
    GROUP BY mg.movie_id
) gl USING (movie_id);

-- 5. Movie-to-genre bridge with names, so a genre filter can filter mv_movie_stats.
CREATE MATERIALIZED VIEW mv_movie_genre AS
SELECT mg.movie_id, g.genre_name
FROM movie_genres mg
JOIN genres g USING (genre_id);

-- Unique indexes: they document the grain of each view, speed up report queries,
-- and make REFRESH MATERIALIZED VIEW CONCURRENTLY possible (readers are not blocked).
CREATE UNIQUE INDEX ON mv_ratings_by_year (rating_year);
CREATE UNIQUE INDEX ON mv_genre_year (genre_name, rating_year);
CREATE UNIQUE INDEX ON mv_movie_stats (movie_id);
CREATE UNIQUE INDEX ON mv_movie_genre (movie_id, genre_name);

\timing off
ANALYZE mv_kpi_overall, mv_ratings_by_year, mv_genre_year, mv_movie_stats, mv_movie_genre;

SELECT 'mv_kpi_overall' AS view_name, count(*) AS row_count FROM mv_kpi_overall
UNION ALL SELECT 'mv_ratings_by_year', count(*) FROM mv_ratings_by_year
UNION ALL SELECT 'mv_genre_year',      count(*) FROM mv_genre_year
UNION ALL SELECT 'mv_movie_stats',     count(*) FROM mv_movie_stats
UNION ALL SELECT 'mv_movie_genre',     count(*) FROM mv_movie_genre;
