#!/bin/bash
# Run scripts/senate_major_order.py over every AEC Senate formal-preference file (2016-2025, all states).
# Raw zips: external/reference/upper-house/raw/aec-senate/ (fetched as received, MANIFEST.csv beside them).
# Output:   external/reference/upper-house/derived/senate-major-order-<year>-<STATE>.csv, plus a log.
# Lane C, docs/plans/prereg-flow-polls-uh-2026-12-01.md. Streams each zip; about 2 minutes for the biggest (NSW).
cd "$(dirname "$0")/.." || exit 1
raw=external/reference/upper-house/raw/aec-senate
out=external/reference/upper-house/derived
mkdir -p "$out"
declare -A YEAR=([20499]=2016 [24310]=2019 [27966]=2022 [31496]=2025)
for id in 20499 24310 27966 31496; do
  for st in ACT NT TAS SA WA QLD VIC NSW; do
    z="$raw/aec-senate-formalpreferences-$id-$st.zip"
    f="$out/senate-major-order-${YEAR[$id]}-$st.csv"
    [ -s "$f" ] && continue
    [ -s "$z" ] || { echo "MISSING $z"; continue; }
    python -I scripts/senate_major_order.py "$z" "$raw/SenateFirstPrefsByStateByVoteTypeDownload-$id.csv" "$st" "$f"
  done
done
