# Entity-relationship diagram

The 3NF model in the `ref` schema.
PK = primary key, FK = foreign key, UK = unique key. Built by `sql/02_schema.sql` (tables)
and `sql/05_indexes.sql` (keys and indexes).

```mermaid
erDiagram
    USERS ||--o{ RATINGS : "gives"
    USERS ||--o{ TAGS : "applies"
    MOVIES ||--o{ RATINGS : "receives"
    MOVIES ||--o{ TAGS : "receives"
    MOVIES ||--o{ MOVIE_GENRES : "is classified as"
    GENRES ||--o{ MOVIE_GENRES : "classifies"
    MOVIES ||--o| MOVIE_LINKS : "has"

    USERS {
        integer user_id PK
    }
    MOVIES {
        integer movie_id PK
        text title "year suffix removed"
        smallint release_year "nullable"
    }
    GENRES {
        smallint genre_id PK
        text genre_name UK
    }
    MOVIE_GENRES {
        integer movie_id PK, FK
        smallint genre_id PK, FK
    }
    RATINGS {
        integer user_id PK, FK
        integer movie_id PK, FK
        numeric rating "0.5 to 5.0, half stars"
        timestamptz rated_at
    }
    TAGS {
        bigint tag_id PK
        integer user_id FK, UK
        integer movie_id FK, UK
        text tag_text UK
        timestamptz tagged_at
    }
    MOVIE_LINKS {
        integer movie_id PK, FK
        text imdb_id "leading zeros kept"
        integer tmdb_id "nullable"
    }
```

## Reading the diagram
- `||--o{` means one-to-many: one user gives zero or more ratings. Each rating belongs to exactly one user and one movie.
- `||--o|` means one-to-zero-or-one: each movie has at most one links row. In this data every movie has one.
- Movies and genres are many-to-many, so the bridge table `movie_genres` holds the pairs.
  Movies whose source genre was `(no genres listed)` have no rows in it (7,080 movies).
- `tags` (user_id, movie_id, tag_text) is a unique key: the same user cannot apply the same tag to the same movie twice.

## Row counts (full load, 2026-12-23)
| Table | Rows |
|---|---:|
| users | 200,948 |
| movies | 87,585 |
| genres | 19 |
| movie_genres | 147,090 |
| movie_links | 87,585 |
| ratings | 32,000,204 |
| tags | 2,000,072 |

## Indexes
| Index | Why it exists |
|---|---|
| `ratings_pkey (user_id, movie_id)` | One rating per user per movie; also serves "all ratings by user X" |
| `ratings_movie_id_idx (movie_id)` | Per-movie lookups. The PK cannot help, because movie_id is not its leading column |
| `ratings_rated_at_idx (rated_at)` | Date-range filters for yearly trends |
| `movie_genres_pkey (movie_id, genre_id)` + `movie_genres_genre_id_idx (genre_id)` | Lookups in both directions of the many-to-many |
| `tags_user_movie_text_key` | Enforces measured uniqueness; also serves lookups by user_id |
| `tags_movie_id_idx` | Per-movie tag lookups |
