-- 00_setup.sql
-- One-time setup. Run as movielens_app (a CREATEDB, non-superuser role) against the
-- default "postgres" database:
--   psql -h localhost -U movielens_app -d postgres -f sql/00_setup.sql
-- Optional: -v dbname=<name> builds a differently named database (used for clean-clone tests).
--
-- Prerequisite (run once as the postgres superuser, e.g. in pgAdmin's Query Tool):
--   CREATE ROLE movielens_app LOGIN CREATEDB PASSWORD '<your password>';
-- The app role then owns its own database, so no superuser is needed after this.

-- CREATE DATABASE cannot run inside a transaction block, so it is its own statement.
-- UTF8 because MovieLens titles and tags contain non-ASCII characters.
\if :{?dbname}
\else
  \set dbname movielens
\endif

CREATE DATABASE :"dbname"
    WITH ENCODING 'UTF8'
         TEMPLATE template0;

\connect :"dbname"

-- Two schemas keep the layers apart:
--   staging : raw CSV contents, every column as text, exactly as in the files
--   ref     : the cleaned 3NF model that every later step reads
CREATE SCHEMA staging;
CREATE SCHEMA ref;

-- Lock down the default "public" schema; everything lives in the named schemas.
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
