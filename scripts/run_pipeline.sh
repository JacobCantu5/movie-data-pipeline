#!/usr/bin/env bash
# Run the whole SQL pipeline end to end, in order, with a timing per step.
#
# Usage (Git Bash, from the repo root, after .env is filled in and sql/00_setup.sql has run):
#   bash scripts/run_pipeline.sh                    # full data in data/raw/ml-32m
#   bash scripts/run_pipeline.sh data/sample        # quick test on the sample
#
# Output: one log per step in logs/<timestamp>/ (git-ignored) and a summary of step times.
# Stops at the first SQL error (ON_ERROR_STOP) or at any FAIL in the validation report.
# WARNING: rebuilds staging.* and ref.* from scratch (their current contents are replaced).
set -euo pipefail

DATADIR=${1:-data/raw/ml-32m}
[ -f .env ] || { echo "Missing .env (copy .env.example and fill it in)"; exit 1; }
set -a; source .env; set +a
PSQL=${PSQL:-psql}
for f in movies.csv links.csv ratings.csv tags.csv; do
  [ -f "$DATADIR/$f" ] || { echo "Missing $DATADIR/$f (see README: Get the data)"; exit 1; }
done

LOGDIR="logs/$(date +%Y%m%d_%H%M%S)"
mkdir -p "$LOGDIR"
SUMMARY="$LOGDIR/summary.txt"
echo "Pipeline run $(date '+%Y-%m-%d %H:%M:%S'), database $PGDATABASE, data $DATADIR" | tee "$SUMMARY"

run_step () {   # run_step <name> <sql file> [extra psql args...]
  local name=$1 file=$2; shift 2
  local start end
  start=$(date +%s)
  PGCLIENTENCODING=UTF8 "$PSQL" -X -v ON_ERROR_STOP=1 "$@" -f "$file" > "$LOGDIR/$name.log" 2>&1 \
    || { echo "FAILED at $name: see $LOGDIR/$name.log"; tail -5 "$LOGDIR/$name.log"; exit 1; }
  end=$(date +%s)
  printf '%-22s %6ss  (%s)\n' "$name" "$((end - start))" "$(date '+%H:%M:%S')" | tee -a "$SUMMARY"
}

run_step 01_staging        sql/01_staging.sql -v datadir="$DATADIR"
run_step 02_schema         sql/02_schema.sql
run_step 03_transform      sql/03_transform.sql
run_step 04_validation     sql/04_validation.sql
run_step 05_indexes        sql/05_indexes.sql
run_step 06_views          sql/06_views.sql
run_step 06b_bi_layer      sql/06b_bi_layer.sql
run_step 07_analysis       sql/07_analysis.sql
run_step 09_rating_drop    sql/09_rating_drop.sql

grep -E '^\s*(PASS|WARN|FAIL)\s*\|' "$LOGDIR/04_validation.log" | tee -a "$SUMMARY"
if grep -qE '\| FAIL\s*$' "$LOGDIR/04_validation.log"; then
  echo "Validation has FAIL rows: see $LOGDIR/04_validation.log" | tee -a "$SUMMARY"
  # On the sample, the count checks against the published totals fail by design.
  if [ "$DATADIR" = "data/raw/ml-32m" ]; then exit 1; fi
fi
echo "Done. Logs in $LOGDIR" | tee -a "$SUMMARY"
