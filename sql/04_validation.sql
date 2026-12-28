-- 04_validation.sql
-- Data-quality checks with a PASS / FAIL / WARN verdict per check.
--   psql -d movielens -v ON_ERROR_STOP=1 -f sql/04_validation.sql                 -- checks ref.*
--   psql -d movielens -v ON_ERROR_STOP=1 -v target=other -f sql/04_validation.sql -- checks other.*
--
-- Every check is written so it does NOT rely on the constraints from 05_indexes.sql:
-- it runs the same before or after keys exist, and works on any schema with the same tables.
-- Nothing here changes data. A FAIL means: investigate and explain, never adjust to match.
--
-- Expected values come from three places:
--   published  : totals stated in the GroupLens README (ml-32m)
--   staging    : the raw rows as loaded from the files (staging = file, checked in Step 2)
--   derived    : what the cleaning rules must produce from staging (e.g. genre tokens)

\if :{?target}
\else
  \set target ref
\endif

SET search_path TO :"target";
SET TIME ZONE 'UTC';

DROP TABLE IF EXISTS pg_temp.checks;
CREATE TEMP TABLE checks (
    check_no   serial,
    category   text,
    check_name text,
    expected   numeric,
    actual     numeric,
    status     text          -- filled in below
);

-- ---------------------------------------------------------------------------
-- 1. Row counts: published -> staging -> final
-- ---------------------------------------------------------------------------
INSERT INTO checks (category, check_name, expected, actual)
SELECT 'row count', 'staging ratings = published 32,000,204', 32000204, count(*) FROM staging.ratings_raw
UNION ALL SELECT 'row count', 'staging tags = published 2,000,072', 2000072, count(*) FROM staging.tags_raw
UNION ALL SELECT 'row count', 'staging movies = published 87,585', 87585, count(*) FROM staging.movies_raw
UNION ALL SELECT 'row count', 'staging links = staging movies',
                 (SELECT count(*) FROM staging.movies_raw), count(*) FROM staging.links_raw
UNION ALL SELECT 'row count', 'final ratings = staging ratings',
                 (SELECT count(*) FROM staging.ratings_raw), count(*) FROM ratings
UNION ALL SELECT 'row count', 'final tags = staging tags',
                 (SELECT count(*) FROM staging.tags_raw), count(*) FROM tags
UNION ALL SELECT 'row count', 'final movies = staging movies',
                 (SELECT count(*) FROM staging.movies_raw), count(*) FROM movies
UNION ALL SELECT 'row count', 'final movie_links = staging links',
                 (SELECT count(*) FROM staging.links_raw), count(*) FROM movie_links
UNION ALL SELECT 'row count', 'final users = published 200,948', 200948, count(*) FROM users
UNION ALL SELECT 'row count', 'final users = distinct users in staging ratings+tags',
                 (SELECT count(*) FROM (SELECT user_id FROM staging.ratings_raw
                                        UNION SELECT user_id FROM staging.tags_raw) u),
                 count(*) FROM users
UNION ALL SELECT 'row count', 'final genres = distinct genre tokens minus placeholder',
                 (SELECT count(DISTINCT t) FROM staging.movies_raw, unnest(string_to_array(genres, '|')) t
                  WHERE t <> '(no genres listed)'),
                 count(*) FROM genres
UNION ALL SELECT 'row count', 'final movie_genres = genre tokens minus placeholder',
                 (SELECT count(*) FROM staging.movies_raw, unnest(string_to_array(genres, '|')) t
                  WHERE t <> '(no genres listed)'),
                 count(*) FROM movie_genres;

-- ---------------------------------------------------------------------------
-- 2. Duplicate keys (count of key values that appear more than once)
-- ---------------------------------------------------------------------------
INSERT INTO checks (category, check_name, expected, actual)
SELECT 'duplicates', 'users.user_id', 0, count(*) FROM (SELECT user_id FROM users GROUP BY 1 HAVING count(*) > 1) d
UNION ALL SELECT 'duplicates', 'movies.movie_id', 0, count(*) FROM (SELECT movie_id FROM movies GROUP BY 1 HAVING count(*) > 1) d
UNION ALL SELECT 'duplicates', 'genres.genre_name', 0, count(*) FROM (SELECT genre_name FROM genres GROUP BY 1 HAVING count(*) > 1) d
UNION ALL SELECT 'duplicates', 'movie_genres (movie_id, genre_id)', 0, count(*) FROM (SELECT movie_id, genre_id FROM movie_genres GROUP BY 1, 2 HAVING count(*) > 1) d
UNION ALL SELECT 'duplicates', 'movie_links.movie_id', 0, count(*) FROM (SELECT movie_id FROM movie_links GROUP BY 1 HAVING count(*) > 1) d
UNION ALL SELECT 'duplicates', 'ratings (user_id, movie_id)', 0, count(*) FROM (SELECT user_id, movie_id FROM ratings GROUP BY 1, 2 HAVING count(*) > 1) d
UNION ALL SELECT 'duplicates', 'tags.tag_id', 0, count(*) FROM (SELECT tag_id FROM tags GROUP BY 1 HAVING count(*) > 1) d
UNION ALL SELECT 'duplicates', 'tags (user_id, movie_id, tag_text)', 0, count(*) FROM (SELECT user_id, movie_id, tag_text FROM tags GROUP BY 1, 2, 3 HAVING count(*) > 1) d;

-- ---------------------------------------------------------------------------
-- 3. Nulls in required fields (one aggregate pass per table)
-- ---------------------------------------------------------------------------
INSERT INTO checks (category, check_name, expected, actual)
SELECT 'nulls', 'movies: movie_id or title null', 0, count(*) FILTER (WHERE movie_id IS NULL OR title IS NULL) FROM movies
UNION ALL SELECT 'nulls', 'ratings: any column null', 0,
                 count(*) FILTER (WHERE user_id IS NULL OR movie_id IS NULL OR rating IS NULL OR rated_at IS NULL) FROM ratings
UNION ALL SELECT 'nulls', 'tags: any required column null', 0,
                 count(*) FILTER (WHERE user_id IS NULL OR movie_id IS NULL OR tag_text IS NULL OR tagged_at IS NULL) FROM tags
UNION ALL SELECT 'nulls', 'movie_links: imdb_id null', 0, count(*) FILTER (WHERE imdb_id IS NULL) FROM movie_links
-- Expected, documented nulls (the expected value is the measured source count, not 0):
UNION ALL SELECT 'nulls', 'movies: release_year null (617 expected: 614 no year + 3 irregular)', 617,
                 count(*) FILTER (WHERE release_year IS NULL) FROM movies
UNION ALL SELECT 'nulls', 'movie_links: tmdb_id null = blank in source',
                 (SELECT count(*) FROM staging.links_raw WHERE tmdb_id IS NULL OR tmdb_id = ''),
                 count(*) FILTER (WHERE tmdb_id IS NULL) FROM movie_links;

-- ---------------------------------------------------------------------------
-- 4. Orphaned foreign keys (child rows whose parent does not exist)
-- ---------------------------------------------------------------------------
INSERT INTO checks (category, check_name, expected, actual)
SELECT 'orphans', 'ratings.user_id not in users', 0, count(*) FROM ratings r WHERE NOT EXISTS (SELECT 1 FROM users u WHERE u.user_id = r.user_id)
UNION ALL SELECT 'orphans', 'ratings.movie_id not in movies', 0, count(*) FROM ratings r WHERE NOT EXISTS (SELECT 1 FROM movies m WHERE m.movie_id = r.movie_id)
UNION ALL SELECT 'orphans', 'tags.user_id not in users', 0, count(*) FROM tags t WHERE NOT EXISTS (SELECT 1 FROM users u WHERE u.user_id = t.user_id)
UNION ALL SELECT 'orphans', 'tags.movie_id not in movies', 0, count(*) FROM tags t WHERE NOT EXISTS (SELECT 1 FROM movies m WHERE m.movie_id = t.movie_id)
UNION ALL SELECT 'orphans', 'movie_genres.movie_id not in movies', 0, count(*) FROM movie_genres mg WHERE NOT EXISTS (SELECT 1 FROM movies m WHERE m.movie_id = mg.movie_id)
UNION ALL SELECT 'orphans', 'movie_genres.genre_id not in genres', 0, count(*) FROM movie_genres mg WHERE NOT EXISTS (SELECT 1 FROM genres g WHERE g.genre_id = mg.genre_id)
UNION ALL SELECT 'orphans', 'movie_links.movie_id not in movies', 0, count(*) FROM movie_links l WHERE NOT EXISTS (SELECT 1 FROM movies m WHERE m.movie_id = l.movie_id)
-- Reverse direction: every user must have done something (users is built from activity).
UNION ALL SELECT 'orphans', 'users with no ratings and no tags', 0, count(*) FROM users u
                 WHERE NOT EXISTS (SELECT 1 FROM ratings r WHERE r.user_id = u.user_id)
                   AND NOT EXISTS (SELECT 1 FROM tags t WHERE t.user_id = u.user_id);

-- ---------------------------------------------------------------------------
-- 5. Valid ranges
-- ---------------------------------------------------------------------------
INSERT INTO checks (category, check_name, expected, actual)
SELECT 'range', 'ratings outside 0.5-5.0 or not a half star', 0,
       count(*) FILTER (WHERE rating < 0.5 OR rating > 5.0 OR rating * 2 <> trunc(rating * 2)) FROM ratings
UNION ALL SELECT 'range', 'release_year outside 1870-2023', 0,
                 count(*) FILTER (WHERE release_year < 1870 OR release_year > 2023) FROM movies
UNION ALL SELECT 'range', 'imdb_id not 7-8 digits', 0, count(*) FILTER (WHERE imdb_id !~ '^[0-9]{7,8}$') FROM movie_links;

-- ---------------------------------------------------------------------------
-- 6. Impossible dates
--    MovieLens launched in 1995 (README: data from 1995-01-09); the dataset was
--    generated 2023-10-13, so nothing can be later than the end of that day (UTC).
-- ---------------------------------------------------------------------------
INSERT INTO checks (category, check_name, expected, actual)
SELECT 'dates', 'rated_at before 1995-01-01 or after 2023-10-13 (UTC)', 0,
       count(*) FILTER (WHERE rated_at < '1995-01-01' OR rated_at >= '2023-10-14') FROM ratings
UNION ALL SELECT 'dates', 'tagged_at before 1995-01-01 or after 2023-10-13 (UTC)', 0,
                 count(*) FILTER (WHERE tagged_at < '1995-01-01' OR tagged_at >= '2023-10-14') FROM tags
-- A rating earlier than the movie's release year is suspicious, not impossible
-- (festival screenings, or a wrong year in the title). Reported as WARN, see below.
UNION ALL SELECT 'dates', 'ratings dated before the movie''s release year', 0,
                 count(*) FROM ratings r JOIN movies m USING (movie_id)
                 WHERE extract(year FROM r.rated_at) < m.release_year;

-- ---------------------------------------------------------------------------
-- Verdicts
-- ---------------------------------------------------------------------------
UPDATE checks SET status = CASE
    WHEN actual = expected THEN 'PASS'
    WHEN check_name LIKE 'ratings dated before%' THEN 'WARN'
    ELSE 'FAIL'
END;

\pset footer off
SELECT check_no AS "#", category, check_name, expected, actual, status
FROM checks ORDER BY check_no;

SELECT status, count(*) AS checks FROM checks GROUP BY status ORDER BY status;
