#!/usr/bin/env bash
# Build a small test set in data/sample from the full files in data/raw/ml-32m.
# ratings/tags: header + first N rows (files are sorted by userId, so whole users are kept).
# movies/links: copied in full so every movieId in the sample still has its parent row.
set -euo pipefail
SRC=${1:-data/raw/ml-32m}
DST=${2:-data/sample}
mkdir -p "$DST"
head -n 100001 "$SRC/ratings.csv" > "$DST/ratings.csv"
head -n 20001  "$SRC/tags.csv"    > "$DST/tags.csv"
cp "$SRC/movies.csv" "$SRC/links.csv" "$DST/"
wc -l "$DST"/*.csv
