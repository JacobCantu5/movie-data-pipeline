"""Profile the raw MovieLens CSVs before writing any DDL.

Usage (from the repo root):
    python -I scripts/profile_raw.py data/raw/ml-32m

Reads every file with the csv module (not line counting), because quoted fields such as
titles and tags can legally contain commas or even newlines. Prints the facts the schema
depends on: headers, encoding, record counts, nulls/blanks, value ranges and the quirks
the brief warned about. It changes nothing.
"""
import csv
import os
import re
import sys
from collections import Counter
from datetime import datetime, timezone

YEAR_RE = re.compile(r"\((\d{4})\)\s*$")       # "(1995)" at the very end of the title
ANY_YEAR_RE = re.compile(r"\((\d{4})[^)]*\)")  # a year anywhere, e.g. "(2006-2007)"


def open_csv(folder, name):
    path = os.path.join(folder, name)
    raw = open(path, "rb").read(4)
    bom = raw.startswith(b"\xef\xbb\xbf")
    f = open(path, encoding="utf-8-sig", newline="", errors="strict")
    return f, bom


def utc(ts):
    return datetime.fromtimestamp(ts, tz=timezone.utc).strftime("%Y-%m-%d %H:%M:%S")


def line_info(folder, name):
    with open(os.path.join(folder, name), "rb") as f:
        head = f.read(1 << 20)
    return "CRLF" if b"\r\n" in head else "LF"


def profile_movies(folder):
    f, bom = open_csv(folder, "movies.csv")
    with f:
        r = csv.reader(f)
        header = next(r)
        n = 0
        ids = set()
        dup_ids = 0
        genre_counts = Counter()
        no_year = []
        year_not_at_end = []
        years = Counter()
        multi_line = 0
        field_counts = Counter()
        for row in r:
            n += 1
            field_counts[len(row)] += 1
            mid, title, genres = row
            if mid in ids:
                dup_ids += 1
            ids.add(mid)
            if "\n" in title:
                multi_line += 1
            for g in genres.split("|"):
                genre_counts[g] += 1
            m = YEAR_RE.search(title.strip())
            if m:
                years[int(m.group(1))] += 1
            else:
                if ANY_YEAR_RE.search(title):
                    year_not_at_end.append(title)
                else:
                    no_year.append(title)
    print("== movies.csv")
    print(f"  header={header} bom={bom} line_endings={line_info(folder, 'movies.csv')}")
    print(f"  records={n:,} distinct movieId={len(ids):,} duplicate ids={dup_ids} fields/row={dict(field_counts)}")
    print(f"  titles with embedded newline={multi_line}")
    print(f"  year '(YYYY)' at end of title: {sum(years.values()):,}; min={min(years)} max={max(years)}")
    print(f"  year present but not at end: {len(year_not_at_end)}  e.g. {year_not_at_end[:5]}")
    print(f"  no year at all: {len(no_year)}  e.g. {no_year[:5]}")
    print(f"  distinct genre tokens={len(genre_counts)}:")
    for g, c in sorted(genre_counts.items()):
        print(f"    {g!r}: {c:,}")
    return ids


def profile_links(folder, movie_ids):
    f, bom = open_csv(folder, "links.csv")
    with f:
        r = csv.reader(f)
        header = next(r)
        n = blank_imdb = blank_tmdb = lead_zero = 0
        imdb_len = Counter()
        tmdb_non_int = []
        not_in_movies = 0
        ids = set()
        for mid, imdb, tmdb in r:
            n += 1
            ids.add(mid)
            if mid not in movie_ids:
                not_in_movies += 1
            if imdb == "":
                blank_imdb += 1
            else:
                imdb_len[len(imdb)] += 1
                if imdb.startswith("0"):
                    lead_zero += 1
            if tmdb == "":
                blank_tmdb += 1
            elif not tmdb.isdigit():
                tmdb_non_int.append(tmdb)
    print("== links.csv")
    print(f"  header={header} bom={bom} line_endings={line_info(folder, 'links.csv')}")
    print(f"  records={n:,} distinct movieId={len(ids):,} not in movies={not_in_movies} movies without link={len(movie_ids - ids)}")
    print(f"  blank imdbId={blank_imdb} imdbId with leading zero={lead_zero:,} imdbId lengths={dict(imdb_len)}")
    print(f"  blank tmdbId={blank_tmdb} non-integer tmdbId={tmdb_non_int[:5]}")


def profile_activity(folder, name, movie_ids, value_col):
    """ratings.csv and tags.csv share userId,movieId,<value>,timestamp."""
    f, bom = open_csv(folder, name)
    with f:
        r = csv.reader(f)
        header = next(r)
        n = 0
        users = set()
        movies_seen = set()
        not_in_movies = 0
        values = Counter()
        blank = Counter()
        ts_min = ts_max = None
        years = Counter()
        bad_ts = 0
        prev = None
        unsorted = 0
        dup_pairs = 0
        field_counts = Counter()
        long_values = 0
        for row in r:
            n += 1
            field_counts[len(row)] += 1
            uid, mid, val, ts = row
            for col, v in zip(header, row):
                if v == "":
                    blank[col] += 1
            users.add(uid)
            movies_seen.add(mid)
            if mid not in movie_ids:
                not_in_movies += 1
            if value_col == "rating":
                values[val] += 1
            elif len(val) > 255:
                long_values += 1
            try:
                t = int(ts)
            except ValueError:
                bad_ts += 1
                continue
            ts_min = t if ts_min is None or t < ts_min else ts_min
            ts_max = t if ts_max is None or t > ts_max else ts_max
            years[datetime.fromtimestamp(t, tz=timezone.utc).year] += 1
            # File is documented as sorted by userId then movieId, so duplicates of
            # (userId, movieId) can only be adjacent. Check that cheaply here.
            key = (int(uid), int(mid))
            if prev is not None:
                if key < prev:
                    unsorted += 1
                elif key == prev:
                    dup_pairs += 1
            prev = key
    print(f"== {name}")
    print(f"  header={header} bom={bom} line_endings={line_info(folder, name)}")
    print(f"  records={n:,} fields/row={dict(field_counts)} distinct users={len(users):,} distinct movies={len(movies_seen):,}")
    print(f"  movieId not in movies.csv={not_in_movies} blanks per column={dict(blank)} bad timestamps={bad_ts}")
    print(f"  sort order violations={unsorted} adjacent duplicate (userId,movieId)={dup_pairs:,}")
    print(f"  timestamp range UTC: {utc(ts_min)} -> {utc(ts_max)}")
    if value_col == "rating":
        print("  rating values: " + ", ".join(f"{k}={v:,}" for k, v in sorted(values.items(), key=lambda kv: float(kv[0]))))
    else:
        print(f"  tags longer than 255 chars={long_values}")
    print("  records per UTC year: " + ", ".join(f"{y}={c:,}" for y, c in sorted(years.items())))
    return users


def main():
    folder = sys.argv[1]
    movie_ids = profile_movies(folder)
    profile_links(folder, movie_ids)
    rating_users = profile_activity(folder, "ratings.csv", movie_ids, "rating")
    tag_users = profile_activity(folder, "tags.csv", movie_ids, "tag")
    print("== users across files")
    print(f"  ratings users={len(rating_users):,} tags users={len(tag_users):,} "
          f"union={len(rating_users | tag_users):,} tag-only users={len(tag_users - rating_users):,}")


if __name__ == "__main__":
    main()
