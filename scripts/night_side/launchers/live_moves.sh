#!/usr/bin/env bash
# Which fetches moved a seat: rebuilt every 5 minutes from the archived night files and the booth arrival record.
exec >> /c/night28/moves.log 2>&1
cd /c/dev/auspol || exit 1
echo "=== moves start $(date +%H:%M:%S)"
while true; do
  r=$(python -I scripts/night_side/moves_watch.py external/reference/benchmarks/vic2026-night/own-night/auspol_night_vic2026.json C:/night28/booth-seen.csv C:/night28/seat-moves-vic2026.json 2>&1 | tail -1 | cut -c1-160)
  up=$(timeout 90 wrangler r2 object put "inthegame-data/auspol/night/seat-moves-vic2026.json" --file C:/night28/seat-moves-vic2026.json --content-type application/json --cache-control "public, max-age=60" --remote 2>&1 | grep -E "Upload complete|rror" | head -1)
  echo "$(date +%H:%M:%S) MOVES $r | $up"
  sleep 300
done
