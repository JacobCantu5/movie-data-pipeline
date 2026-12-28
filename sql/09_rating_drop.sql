-- 09_rating_drop.sql
-- Business question: the average rating fell 4% from 2013 to 2022. Are people less happy, or did
-- WHO is rating (and how much) change?
--   psql -d movielens -f sql/09_rating_drop.sql
--
-- Needs: ref.ratings, ref.mv_movie_stats, ref.mv_ratings_by_year (06_views.sql).
-- Reads ref only. Everything it creates is temporary and disappears when the session ends.
--
-- Two averages are compared throughout:
--   overall_avg    = all stars / all ratings       -> someone with 1,000 ratings counts 1,000 times
--   per_person_avg = average of each user's average -> every user counts once
--
-- Method for the split (R2): Kitagawa decomposition, the same idea as mix vs rate in a
-- price-volume-mix bridge. For each group of users:
--   mix effect  = change in the group's SHARE of ratings x how far the group sits from the overall average
--   rate effect = the group's average share x change in the group's OWN average rating
-- Midpoint (average of both years) weights are used, so there is no unexplained leftover.

SET search_path TO ref;
SET TIME ZONE 'UTC';
SET work_mem = '256MB';
\pset footer off

-- One scan of the 32M ratings, reduced to one row per user per year. Every query below uses this.
-- movie_stars = the stars this user would have given by rating every movie at its all-time average.
CREATE TEMP TABLE user_year AS
WITH movie_avg AS MATERIALIZED (
    SELECT movie_id, (rating_sum / rating_count)::float8 AS avg_rating FROM mv_movie_stats
)
SELECT
    r.user_id,
    extract(year FROM r.rated_at)::int AS yr,
    count(*)::int                      AS n,
    sum(r.rating::float8)              AS stars,
    sum(m.avg_rating)                  AS movie_stars
FROM ratings r
JOIN movie_avg m USING (movie_id)
GROUP BY 1, 2;
ANALYZE user_year;

-- ===========================================================================
-- The core query: split the change in the overall average between two years into a
-- mix effect and a rate effect, by how active each user was that year.
--   light = under lo ratings, regular = lo to hi-1, power = hi or more
-- FULL JOIN + coalesce: a group that exists in only one of the years is still counted.
-- ===========================================================================
CREATE FUNCTION pg_temp.mix_rate(y0 int, y1 int, lo int DEFAULT 100, hi int DEFAULT 500)
RETURNS TABLE (band text, users0 bigint, users1 bigint, share0 float8, share1 float8,
               avg0 float8, avg1 float8, mix_effect float8, rate_effect float8, total_change float8)
LANGUAGE sql AS $$
    WITH banded AS (
        SELECT
            yr,
            CASE WHEN n < lo THEN '1 light' WHEN n < hi THEN '2 regular' ELSE '3 power' END AS band,
            count(*)                                                           AS users,
            sum(n)::float8 / sum(sum(n)) OVER (PARTITION BY yr)::float8        AS share,
            sum(stars) / sum(n)                                                AS avg_rating,
            sum(sum(stars)) OVER (PARTITION BY yr)
                / sum(sum(n)) OVER (PARTITION BY yr)::float8                   AS overall
        FROM user_year
        WHERE yr IN (y0, y1)
        GROUP BY 1, 2
    ),
    overall AS (
        SELECT max(overall) FILTER (WHERE yr = y0) AS o0,
               max(overall) FILTER (WHERE yr = y1) AS o1
        FROM banded
    ),
    paired AS (
        SELECT
            band,
            coalesce(a.users, 0) AS u0, coalesce(b.users, 0) AS u1,
            coalesce(a.share, 0) AS s0, coalesce(b.share, 0) AS s1,
            coalesce(a.avg_rating, b.avg_rating) AS r0,
            coalesce(b.avg_rating, a.avg_rating) AS r1
        FROM (SELECT * FROM banded WHERE yr = y0) a
        FULL JOIN (SELECT * FROM banded WHERE yr = y1) b USING (band)
    )
    SELECT band, u0, u1, s0, s1, r0, r1,
           (s1 - s0) * ((r0 + r1) / 2 - (o0 + o1) / 2),
           (s0 + s1) / 2 * (r1 - r0),
           o1 - o0
    FROM paired CROSS JOIN overall
$$;

-- ===========================================================================
\echo '== R1. Two averages by year: every rating counts once vs every person counts once'
-- ===========================================================================
SELECT
    yr                                                              AS rating_year,
    count(*)                                                        AS users,
    sum(n)                                                          AS ratings,
    round((sum(stars) / sum(n))::numeric, 4)                        AS overall_avg,
    round(avg(stars / n)::numeric, 4)                               AS per_person_avg,
    round((stddev(stars / n) / sqrt(count(*)))::numeric, 4)         AS per_person_std_error
FROM user_year
WHERE yr BETWEEN 2010 AND 2022
GROUP BY yr
ORDER BY yr;

-- ===========================================================================
\echo '== R2. Who caused the 2013 to 2022 drop? Mix vs rate by user activity (light <100, regular 100-499, power 500+ ratings that year)'
-- ===========================================================================
SELECT
    coalesce(band, 'TOTAL')                                                AS band,
    sum(users0)                                                            AS users_2013,
    sum(users1)                                                            AS users_2022,
    round(100 * sum(share0)::numeric, 1)                                   AS share_2013,
    round(100 * sum(share1)::numeric, 1)                                   AS share_2022,
    round((sum(share0 * avg0) / nullif(sum(share0), 0))::numeric, 3)       AS avg_2013,
    round((sum(share1 * avg1) / nullif(sum(share1), 0))::numeric, 3)       AS avg_2022,
    round(sum(mix_effect)::numeric, 4)                                     AS mix_effect,
    round(sum(rate_effect)::numeric, 4)                                    AS rate_effect,
    round(sum(mix_effect + rate_effect)::numeric, 4)                       AS total_effect,
    round((100 * sum(mix_effect + rate_effect) / max(total_change))::numeric, 1) AS pct_of_drop
FROM pg_temp.mix_rate(2013, 2022)
GROUP BY ROLLUP (band)
ORDER BY band NULLS LAST;

-- ===========================================================================
\echo '== R3. Which movies, which people, or changing opinions?'
-- Each rating = movie's all-time average + the user's usual gap from that average + what is left.
-- Averaging each part per year gives three pieces that add up to the overall average.
-- Limit: about 80% of users are active in only one year, so for them a changed opinion cannot be told
-- apart from being a harsher person. It lands in "people".
-- ===========================================================================
WITH user_gap AS (
    SELECT user_id, sum(stars - movie_stars) / sum(n) AS gap FROM user_year GROUP BY 1
), yearly AS (
    SELECT yr,
           sum(stars) / sum(n)                             AS overall,
           sum(movie_stars) / sum(n)                       AS movies,
           sum(n * gap) / sum(n)                           AS people,
           sum(stars - movie_stars - n * gap) / sum(n)     AS leftover
    FROM user_year JOIN user_gap USING (user_id)
    WHERE yr IN (2013, 2022)
    GROUP BY yr
), delta AS (
    SELECT b.overall - a.overall AS total, b.movies - a.movies AS movies,
           b.people - a.people AS people, b.leftover - a.leftover AS leftover
    FROM yearly a JOIN yearly b ON a.yr = 2013 AND b.yr = 2022
)
SELECT cause, round(effect::numeric, 4) AS effect, round((100 * effect / total)::numeric, 1) AS pct_of_drop
FROM delta
CROSS JOIN LATERAL (VALUES
    (1, 'movies: lower-rated movies were being rated', movies),
    (2, 'people: harsher raters did more of the rating', people),
    (3, 'leftover: same person, same movies, lower score', leftover),
    (4, 'TOTAL', movies + people + leftover)
) AS parts(ord, cause, effect)
ORDER BY ord;

-- ===========================================================================
\echo '== R4. The fix: limit how many ratings one person can count for'
-- ===========================================================================
SELECT
    coalesce(cap::text, 'no limit')                                        AS max_ratings_counted,
    round(max(a) FILTER (WHERE yr = 2013)::numeric, 4)                     AS avg_2013,
    round(max(a) FILTER (WHERE yr = 2022)::numeric, 4)                     AS avg_2022,
    round((max(a) FILTER (WHERE yr = 2022)
         - max(a) FILTER (WHERE yr = 2013))::numeric, 4)                   AS change
FROM (
    -- least() ignores NULL, so cap = NULL means no limit
    SELECT cap, yr, sum(stars / n * least(n, cap)) / sum(least(n, cap)) AS a
    FROM user_year CROSS JOIN (VALUES (NULL::int), (500), (100), (20)) c(cap)
    WHERE yr IN (2013, 2022)
    GROUP BY cap, yr
) capped
GROUP BY cap
ORDER BY cap DESC NULLS FIRST;

-- ===========================================================================
\echo '== R5. Does it hold if we ignore barely active users? (the finding breaks at 50+)'
-- ===========================================================================
SELECT
    k                                                                      AS min_ratings_in_year,
    count(*) FILTER (WHERE yr = 2013)                                      AS users_2013,
    count(*) FILTER (WHERE yr = 2022)                                      AS users_2022,
    round((avg(stars / n) FILTER (WHERE yr = 2013))::numeric, 4)           AS per_person_2013,
    round((avg(stars / n) FILTER (WHERE yr = 2022))::numeric, 4)           AS per_person_2022,
    round((avg(stars / n) FILTER (WHERE yr = 2022)
         - avg(stars / n) FILTER (WHERE yr = 2013))::numeric, 4)           AS change
FROM user_year CROSS JOIN (VALUES (1), (5), (20), (50), (100)) c(k)
WHERE yr IN (2013, 2022) AND n >= k
GROUP BY k
ORDER BY k;

-- ===========================================================================
\echo '== R6. Does it depend on where we draw the "power user" line?'
-- ===========================================================================
SELECT
    hi                                                                     AS power_user_means_at_least,
    users1                                                                 AS power_users_2022,
    round((100.0 * users1 / sum(users1) OVER (PARTITION BY hi)), 1)        AS pct_of_users_2022,
    band,
    round((100 * (mix_effect + rate_effect) / total_change)::numeric, 1)   AS pct_of_drop
FROM (VALUES (300), (500), (1000)) t(hi)
CROSS JOIN LATERAL pg_temp.mix_rate(2013, 2022, 100, hi)
ORDER BY hi, band;

-- ===========================================================================
\echo '== R7. Does it depend on the starting year? (2013 is the peak, so it could flatter the story)'
-- ===========================================================================
WITH y AS (
    SELECT yr, sum(stars) / sum(n) AS overall, avg(stars / n) AS per_person FROM user_year GROUP BY yr
)
SELECT
    a.yr                                                                   AS start_year,
    round((b.overall - a.overall)::numeric, 4)                             AS overall_change_to_2022,
    round((b.per_person - a.per_person)::numeric, 4)                       AS per_person_change_to_2022,
    round((100 * p.share0)::numeric, 1)                                    AS power_share_start,
    round((100 * p.share1)::numeric, 1)                                    AS power_share_2022,
    round((100 * (p.mix_effect + p.rate_effect) / p.total_change)::numeric, 1) AS power_pct_of_drop
FROM y a JOIN y b ON b.yr = 2022
CROSS JOIN LATERAL (SELECT * FROM pg_temp.mix_rate(a.yr, 2022) WHERE band = '3 power') p
WHERE a.yr BETWEEN 2010 AND 2021
ORDER BY a.yr;

-- ===========================================================================
\echo '== R8. Checks (the script stops with an error if one fails)'
-- ===========================================================================
DO $$
DECLARE bad int; leftover float8;
BEGIN
    -- Every rating is in user_year, for every year.
    SELECT count(*) INTO bad
    FROM (SELECT yr, sum(n) AS n, sum(stars) AS stars FROM user_year GROUP BY yr) u
    FULL JOIN mv_ratings_by_year v ON v.rating_year = u.yr
    WHERE u.n IS DISTINCT FROM v.rating_count
       OR abs(u.stars / u.n - v.avg_rating::float8) > 0.0001;
    IF bad > 0 THEN RAISE EXCEPTION 'user_year does not match mv_ratings_by_year in % year(s)', bad; END IF;

    -- Mix + rate must equal the real change, for every pair of consecutive years and for 2013-2022.
    SELECT max(abs(d.gap)) INTO leftover
    FROM (
        SELECT sum(mix_effect + rate_effect) - max(total_change) AS gap
        FROM (SELECT yr AS a, lead(yr) OVER (ORDER BY yr) AS b FROM (SELECT DISTINCT yr FROM user_year) q
              UNION ALL SELECT 2013, 2022) p
        CROSS JOIN LATERAL pg_temp.mix_rate(p.a, p.b)
        WHERE p.b IS NOT NULL
        GROUP BY p.a, p.b
    ) d;
    IF leftover > 1e-9 THEN RAISE EXCEPTION 'mix + rate does not add up: off by %', leftover; END IF;
END $$;
SELECT 'PASS' AS status, 'user_year matches mv_ratings_by_year in every year' AS check
UNION ALL
SELECT 'PASS', 'mix + rate = real change, for every consecutive year pair and 2013-2022';
