-- 07_analysis.sql
-- Nine business questions answered in SQL, on the ref schema and the 06_views.sql views.
--   psql -d movielens -f sql/07_analysis.sql
--
-- Conventions used throughout:
--   * Years are calendar years in UTC (AT TIME ZONE 'UTC').
--   * "Full years" = 1996-2022. 1995 (4 ratings, test period) and 2023 (ends 13 Oct) are
--     partial and are flagged or excluded from trend conclusions.
--   * Averages are always weighted by rating count: sum(rating_sum) / sum(rating_count).
--   * GENRE TOTALS OVERLAP: a movie in 3 genres counts in all 3. Genre rows must never be
--     summed to get an overall total.
--
-- SQL features demonstrated (question numbers):
--   CTEs 2,3,5,6,7,8,9 | window functions 2,3,5,6,7 | joins 4,5,6,7,8 | subqueries 3,6,9 | CASE 1,3,8,9

SET search_path TO ref;
SET TIME ZONE 'UTC';
\pset footer off

-- ===========================================================================
-- Q1. How many ratings were made each year, and what was the average rating?
--     (CASE labels the partial years so nobody reads them as real trends.)
-- ===========================================================================
\echo '== Q1. Rating volume and average rating by year'
SELECT
    rating_year,
    rating_count,
    avg_rating,
    active_users,
    CASE WHEN is_partial_year THEN 'partial year - exclude from trends' ELSE 'full year' END AS coverage
FROM mv_ratings_by_year
ORDER BY rating_year;

-- ===========================================================================
-- Q2. How did the average rating change year over year, and what is the smoothed trend?
--     LAG() gives the previous year's value. The 3-year rolling average is WEIGHTED:
--     sum of rating_sum over the window / sum of rating_count over the window.
-- ===========================================================================
\echo '== Q2. Year-over-year change and 3-year rolling average (full years only)'
WITH full_years AS (
    SELECT rating_year, rating_count, rating_sum, avg_rating
    FROM mv_ratings_by_year
    WHERE NOT is_partial_year
)
SELECT
    rating_year,
    rating_count,
    avg_rating,
    round(avg_rating - lag(avg_rating) OVER w, 4)                          AS yoy_change,
    round(100.0 * (rating_count - lag(rating_count) OVER w)
                / lag(rating_count) OVER w, 1)                             AS yoy_volume_pct,
    round(sum(rating_sum)   OVER (w ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)
        / sum(rating_count) OVER (w ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 4) AS rolling_3yr_avg
FROM full_years
WINDOW w AS (ORDER BY rating_year)
ORDER BY rating_year;

-- ===========================================================================
-- Q3. RETEST OF THE RESUME CLAIM: did average ratings decline over recent years?
--     Compares weighted averages of period blocks, finds the peak year, and fits a
--     least-squares slope (regr_slope) to the yearly averages. Full years only.
-- ===========================================================================
\echo '== Q3a. Peak and latest full year'
WITH full_years AS (
    SELECT * FROM mv_ratings_by_year WHERE NOT is_partial_year
),
ranked AS (
    SELECT rating_year, avg_rating, rating_count,
           rank() OVER (ORDER BY avg_rating DESC) AS rank_high,
           rank() OVER (ORDER BY avg_rating ASC)  AS rank_low
    FROM full_years
)
SELECT
    (SELECT rating_year FROM ranked WHERE rank_high = 1)              AS peak_year,
    (SELECT avg_rating  FROM ranked WHERE rank_high = 1)              AS peak_avg,
    (SELECT rating_year FROM ranked WHERE rank_low = 1)               AS lowest_year,
    (SELECT avg_rating  FROM ranked WHERE rank_low = 1)               AS lowest_avg,
    (SELECT max(rating_year) FROM full_years)                         AS latest_full_year,
    (SELECT avg_rating FROM full_years
      WHERE rating_year = (SELECT max(rating_year) FROM full_years))  AS latest_avg;

\echo '== Q3b. Weighted average by period'
SELECT
    CASE
        WHEN rating_year BETWEEN 1996 AND 2002 THEN '1 1996-2002'
        WHEN rating_year BETWEEN 2003 AND 2009 THEN '2 2003-2009'
        WHEN rating_year BETWEEN 2010 AND 2016 THEN '3 2010-2016'
        WHEN rating_year BETWEEN 2017 AND 2022 THEN '4 2017-2022'
    END                                                    AS period,
    sum(rating_count)                                      AS ratings,
    round(sum(rating_sum) / sum(rating_count), 4)          AS weighted_avg
FROM mv_ratings_by_year
WHERE NOT is_partial_year
GROUP BY 1
ORDER BY 1;

\echo '== Q3c. Linear trend of the yearly average (stars per year)'
SELECT
    window_label,
    round(regr_slope(avg_rating, rating_year)::numeric, 5)  AS slope_stars_per_year,
    round(regr_r2(avg_rating, rating_year)::numeric, 3)     AS r_squared,
    count(*)                                               AS years
FROM (
    SELECT 'all full years 1996-2022' AS window_label, rating_year, avg_rating FROM mv_ratings_by_year WHERE NOT is_partial_year
    UNION ALL
    SELECT 'last 10 full years 2013-2022', rating_year, avg_rating FROM mv_ratings_by_year WHERE rating_year BETWEEN 2013 AND 2022
    UNION ALL
    SELECT 'last 5 full years 2018-2022',  rating_year, avg_rating FROM mv_ratings_by_year WHERE rating_year BETWEEN 2018 AND 2022
) t
GROUP BY window_label
ORDER BY window_label;

-- ===========================================================================
-- Q4. How do genres compare on volume and average rating, year by year?
--     OVERLAPPING: genre counts sum to more than the overall total.
-- ===========================================================================
\echo '== Q4. Average rating and volume by genre and year (overlapping counts; first 40 rows)'
SELECT gy.genre_name, gy.rating_year, gy.rating_count, gy.avg_rating,
       round(100.0 * gy.rating_count / y.rating_count, 1) AS pct_of_year_ratings  -- shares overlap too
FROM mv_genre_year gy
JOIN mv_ratings_by_year y USING (rating_year)
WHERE NOT gy.is_partial_year
ORDER BY gy.genre_name, gy.rating_year
LIMIT 40;

-- ===========================================================================
-- Q5. Which genres are rated highest overall, and how big is each?
--     Joins ratings -> movie_genres -> genres; RANK() orders by weighted average.
-- ===========================================================================
\echo '== Q5. Genre ranking by average rating, full years (overlapping counts)'
WITH genre_totals AS (
    SELECT genre_name,
           sum(rating_count)                          AS ratings,
           sum(rating_sum) / sum(rating_count)        AS avg_rating,
           sum(movies_rated)                          AS movie_years   -- not distinct movies
    FROM mv_genre_year
    WHERE NOT is_partial_year
    GROUP BY genre_name
)
SELECT
    rank() OVER (ORDER BY avg_rating DESC)            AS rank_by_avg,
    genre_name,
    ratings,
    round(avg_rating, 4)                              AS avg_rating,
    rank() OVER (ORDER BY ratings DESC)               AS rank_by_volume
FROM genre_totals
ORDER BY rank_by_avg;

-- ===========================================================================
-- Q6. What are the best-rated movies with enough ratings to be trustworthy?
--     The threshold is the 99th percentile of rating counts (a subquery), so a film
--     with 3 ratings cannot win. DENSE_RANK handles ties.
-- ===========================================================================
\echo '== Q6. Top 15 movies by average rating, minimum = 99th percentile of rating count'
WITH threshold AS (
    SELECT percentile_cont(0.99) WITHIN GROUP (ORDER BY rating_count)::int AS min_ratings
    FROM mv_movie_stats
)
SELECT
    dense_rank() OVER (ORDER BY ms.avg_rating DESC)   AS rnk,
    ms.title, ms.release_year, ms.rating_count, ms.avg_rating, t.min_ratings
FROM mv_movie_stats ms
CROSS JOIN threshold t
WHERE ms.rating_count >= t.min_ratings
ORDER BY ms.avg_rating DESC, ms.rating_count DESC
LIMIT 15;

-- ===========================================================================
-- Q7. What is the single best-rated movie in each genre (minimum 1,000 ratings)?
--     ROW_NUMBER() OVER (PARTITION BY genre) picks one winner per genre.
-- ===========================================================================
\echo '== Q7. Best-rated movie per genre (>= 1,000 ratings)'
WITH per_genre AS (
    SELECT mg.genre_name, ms.title, ms.release_year, ms.rating_count, ms.avg_rating,
           row_number() OVER (PARTITION BY mg.genre_name
                              ORDER BY ms.avg_rating DESC, ms.rating_count DESC) AS rn
    FROM mv_movie_stats ms
    JOIN mv_movie_genre mg USING (movie_id)
    WHERE ms.rating_count >= 1000
)
SELECT genre_name, title, release_year, rating_count, avg_rating
FROM per_genre
WHERE rn = 1
ORDER BY avg_rating DESC;

-- ===========================================================================
-- Q8. Is the change in the average driven by fewer high ratings or more low ones?
--     CASE buckets each rating; shares are computed per year from the base table.
-- ===========================================================================
\echo '== Q8. Share of low (<=2.0), mid (2.5-3.5) and high (>=4.0) ratings by year'
WITH bucketed AS (
    SELECT extract(year FROM rated_at AT TIME ZONE 'UTC')::int AS rating_year,
           CASE WHEN rating <= 2.0 THEN 'low'
                WHEN rating <= 3.5 THEN 'mid'
                ELSE 'high' END                                AS bucket
    FROM ratings
)
SELECT b.rating_year,
       round(100.0 * count(*) FILTER (WHERE bucket = 'low')  / count(*), 1) AS pct_low,
       round(100.0 * count(*) FILTER (WHERE bucket = 'mid')  / count(*), 1) AS pct_mid,
       round(100.0 * count(*) FILTER (WHERE bucket = 'high') / count(*), 1) AS pct_high
FROM bucketed b
JOIN mv_ratings_by_year y USING (rating_year)
WHERE NOT y.is_partial_year
GROUP BY b.rating_year
ORDER BY b.rating_year;

-- ===========================================================================
-- Q9. Do heavy raters rate differently from light raters?
--     A subquery counts ratings per user; CASE groups users into activity segments.
-- ===========================================================================
\echo '== Q9. Average rating by user activity segment'
WITH per_user AS (
    SELECT user_id, count(*) AS n, sum(rating) AS s
    FROM ratings
    GROUP BY user_id
)
SELECT
    CASE WHEN n < 50   THEN '1: 20-49 ratings'
         WHEN n < 200  THEN '2: 50-199'
         WHEN n < 1000 THEN '3: 200-999'
         ELSE               '4: 1,000+' END                AS segment,
    count(*)                                               AS users,
    sum(n)                                                 AS ratings,
    round(100.0 * sum(n) / (SELECT count(*) FROM ratings), 1) AS pct_of_all_ratings,
    round(sum(s) / sum(n), 4)                              AS weighted_avg_rating
FROM per_user
GROUP BY 1
ORDER BY 1;
