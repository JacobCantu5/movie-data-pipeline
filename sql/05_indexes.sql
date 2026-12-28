-- 05_indexes.sql
-- Add primary keys, unique constraints, foreign keys and secondary indexes AFTER the bulk load.
--   psql -d movielens -v ON_ERROR_STOP=1 -f sql/05_indexes.sql                 -- ref.*
--   psql -d movielens -v ON_ERROR_STOP=1 -v target=other -f sql/05_indexes.sql -- other.*
--
-- Why after the load (measured in sql/bench/load_order_benchmark.sql, results in docs/timings.md: 8.6x faster for 2M rows):
--   * With an index in place, each of the 32M inserts must find its spot in the B-tree and
--     possibly split pages: 32M small random writes. Building the index afterwards sorts the
--     data once and writes the tree bottom-up in one sequential pass.
--   * With a foreign key in place, each insert does a lookup in the parent table. Adding the
--     FK afterwards validates all rows with one join instead of 32M separate lookups.
--   * If the load has bad data, adding the constraint afterwards fails loudly and names the
--     problem; nothing is silently skipped.
--
-- Order matters: primary keys first (a foreign key needs a unique index on the parent),
-- then foreign keys, then the secondary indexes used by the analysis queries.

\if :{?target}
\else
  \set target ref
\endif

SET search_path TO :"target";
-- More sort memory per index build than the 64MB default makes the big index builds faster.
SET maintenance_work_mem = '1GB';
\timing on

-- 1. Primary keys (each builds a unique B-tree index)
ALTER TABLE users        ADD CONSTRAINT users_pkey        PRIMARY KEY (user_id);
ALTER TABLE movies       ADD CONSTRAINT movies_pkey       PRIMARY KEY (movie_id);
ALTER TABLE genres       ADD CONSTRAINT genres_pkey       PRIMARY KEY (genre_id);
ALTER TABLE movie_genres ADD CONSTRAINT movie_genres_pkey PRIMARY KEY (movie_id, genre_id);
ALTER TABLE movie_links  ADD CONSTRAINT movie_links_pkey  PRIMARY KEY (movie_id);
ALTER TABLE ratings      ADD CONSTRAINT ratings_pkey      PRIMARY KEY (user_id, movie_id);
ALTER TABLE tags         ADD CONSTRAINT tags_pkey         PRIMARY KEY (tag_id);

-- 2. Alternate keys: natural uniqueness the data was measured to have
ALTER TABLE genres ADD CONSTRAINT genres_name_key            UNIQUE (genre_name);
ALTER TABLE tags   ADD CONSTRAINT tags_user_movie_text_key   UNIQUE (user_id, movie_id, tag_text);

-- 3. Foreign keys: every child row must point at an existing parent.
--    No ON DELETE CASCADE: deleting a movie should fail loudly, not silently delete its ratings.
ALTER TABLE ratings      ADD CONSTRAINT ratings_user_fk       FOREIGN KEY (user_id)  REFERENCES users  (user_id),
                         ADD CONSTRAINT ratings_movie_fk      FOREIGN KEY (movie_id) REFERENCES movies (movie_id);
ALTER TABLE tags         ADD CONSTRAINT tags_user_fk          FOREIGN KEY (user_id)  REFERENCES users  (user_id),
                         ADD CONSTRAINT tags_movie_fk         FOREIGN KEY (movie_id) REFERENCES movies (movie_id);
ALTER TABLE movie_genres ADD CONSTRAINT movie_genres_movie_fk FOREIGN KEY (movie_id) REFERENCES movies (movie_id),
                         ADD CONSTRAINT movie_genres_genre_fk FOREIGN KEY (genre_id) REFERENCES genres (genre_id);
ALTER TABLE movie_links  ADD CONSTRAINT movie_links_movie_fk  FOREIGN KEY (movie_id) REFERENCES movies (movie_id);

-- 4. Secondary indexes.
--    A composite index only helps searches on its LEADING column. ratings_pkey is
--    (user_id, movie_id), so "all ratings of movie X" cannot use it; it gets its own index.
--    Same for movie_genres_pkey (movie_id, genre_id) when filtering by genre.
--    Indexing FK columns also keeps deletes on the parent table from scanning the child.
CREATE INDEX ratings_movie_id_idx      ON ratings      (movie_id);
CREATE INDEX movie_genres_genre_id_idx ON movie_genres (genre_id);
CREATE INDEX tags_movie_id_idx         ON tags         (movie_id);
--    Year trends filter on rated_at ranges (e.g. one year at a time).
CREATE INDEX ratings_rated_at_idx      ON ratings      (rated_at);
--    tags(user_id) is already covered: it leads tags_user_movie_text_key.

\timing off
ANALYZE users, movies, genres, movie_genres, movie_links, ratings, tags;

SELECT conrelid::regclass AS table_name, conname, contype
FROM pg_constraint
WHERE connamespace = :'target'::regnamespace AND contype IN ('p','u','f')
ORDER BY 1, 3, 2;
