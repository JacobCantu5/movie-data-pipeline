-- 02_schema.sql
-- The 3NF model, created in a target schema (default: ref).
--   psql -d movielens -v ON_ERROR_STOP=1 -f sql/02_schema.sql                 -- creates ref.*
--   psql -d movielens -v ON_ERROR_STOP=1 -v target=other -f sql/02_schema.sql -- creates other.*
--
-- WARNING: drops and recreates the tables in the target schema (all their rows are lost).
--
-- Why this is 3NF:
--   * 1NF: every column holds one value. The pipe-separated genres string is split into
--     rows of movie_genres, and the year embedded in the title becomes its own column.
--   * 2NF: no non-key column depends on only part of a composite key. In ratings the
--     rating and rated_at depend on the whole (user_id, movie_id) pair.
--   * 3NF: no non-key column depends on another non-key column. A genre name is stored once
--     in genres, not repeated on every movie; links live in their own table keyed by movie.
--
-- Only column types, NOT NULL and CHECK rules are declared here. Primary keys, UNIQUE
-- constraints, foreign keys and secondary indexes are added by 05_indexes.sql AFTER the
-- bulk load, because building each index once over sorted data is much faster than
-- updating it for every one of 32M inserted rows (measured in Step 4).

\if :{?target}
\else
  \set target ref
\endif

SET search_path TO :"target";

DROP TABLE IF EXISTS movie_genres, ratings, tags, movie_links, genres, movies, users CASCADE;

-- One row per MovieLens user. The id is anonymised; no other attributes exist.
CREATE TABLE users (
    user_id      integer   NOT NULL
);

-- One row per movie. title has the trailing "(YYYY)" removed; release_year holds it.
-- release_year is NULL when the title does not end in "(YYYY)" (617 titles).
CREATE TABLE movies (
    movie_id      integer   NOT NULL,
    title         text      NOT NULL CHECK (title <> ''),
    release_year  smallint  CHECK (release_year BETWEEN 1870 AND 2100)
);

-- Lookup table: each genre name stored once. The placeholder "(no genres listed)" is
-- not a genre, so it is not stored; those movies simply have no movie_genres rows.
CREATE TABLE genres (
    genre_id    smallint  GENERATED ALWAYS AS IDENTITY,
    genre_name  text      NOT NULL CHECK (genre_name <> '')
);

-- Bridge table for the many-to-many movie <-> genre relationship.
CREATE TABLE movie_genres (
    movie_id  integer   NOT NULL,
    genre_id  smallint  NOT NULL
);

-- One rating per (user, movie). numeric(2,1) stores half stars exactly (no float rounding).
-- The CHECK allows only 0.5, 1.0, ... 5.0.
CREATE TABLE ratings (
    user_id   integer       NOT NULL,
    movie_id  integer       NOT NULL,
    rating    numeric(2,1)  NOT NULL
              CHECK (rating BETWEEN 0.5 AND 5.0 AND rating * 2 = trunc(rating * 2)),
    rated_at  timestamptz   NOT NULL
);

-- A user can tag the same movie many times with different text, so tags get a surrogate key.
CREATE TABLE tags (
    tag_id     bigint       GENERATED ALWAYS AS IDENTITY,
    user_id    integer      NOT NULL,
    movie_id   integer      NOT NULL,
    tag_text   text         NOT NULL CHECK (tag_text <> ''),
    tagged_at  timestamptz  NOT NULL
);

-- External identifiers, one row per movie. imdb_id is text to keep its leading zeros
-- (e.g. 0114709 for Toy Story); tmdb_id is missing for 124 movies.
CREATE TABLE movie_links (
    movie_id  integer  NOT NULL,
    imdb_id   text     NOT NULL CHECK (imdb_id ~ '^[0-9]{7,8}$'),
    tmdb_id   integer
);
