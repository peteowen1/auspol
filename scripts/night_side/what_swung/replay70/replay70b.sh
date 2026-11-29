#!/usr/bin/env bash
# Second half of the 70% flow re-run: AFTER 10:29pm on 28 Nov, when the live model was reading seat-level two-candidate
# totals. ITG, 29 Nov 11:15pm: the published ticks after 10:29pm still carried errors fixed later that night and on
# Sunday (One Nation back to 10 seats at the join), so today's model is carried through to the newest fetch.
#   bash scripts/night_side/what_swung/replay70/replay70b.sh      (from the repo root; resumable)
# Fetches: every 30 minutes to 3am Sunday, then hourly, plus the newest. Each run is the live loop's own script with the
# live flags, from the 70% state, with the seat totals rebuilt for that fetch by make_totals.py. Nothing is uploaded and
# nothing under C:/night28/web, C:/night28/archive or output/ is written.
# Log: C:/night28/replay70/replay-b.log. Output: C:/night28/replay70/out/<stamp>.json
set -u
W=C:/night28/replay70; mkdir -p "$W/out" "$W/stage" "$W/archive"
exec >> "$W/replay-b.log" 2>&1
cd /c/dev/auspol || exit 1
echo "=== replay70b start $(date '+%H:%M:%S')"
V=external/reference/vec/2026
STAMPS=$(python -I - <<'PYEOF'
import os, glob, json
ds = sorted(os.path.basename(os.path.dirname(p)) for p in glob.glob("C:/night28/web/*/DONE"))
have = set(t["stamp"] for t in json.load(open("C:/night28/videos/vic2026-timeline.json", encoding="utf-8"))["ticks"])
ds = [d for d in ds if d > "20261128_222900" and d in have]
key = lambda s: (int(s[6:8]) - 28) * 1440 + int(s[9:11]) * 60 + int(s[11:13])
pick = []
targets = list(range(22 * 60 + 30, 27 * 60 + 1, 30)) + list(range(28 * 60, key(ds[-1]) + 1, 60))
for t in targets:
    c = min(ds, key=lambda s: abs(key(s) - t))
    if c not in pick: pick.append(c)
if ds[-1] not in pick: pick.append(ds[-1])
print(" ".join(pick))
PYEOF
)
echo "fetches to run: $STAMPS"
export NIGHT_COUNTED_EXPECTED=1 NIGHT_TCP_SEAT_TOTALS="$W/totals.json"
for S in $STAMPS; do
  [ -s "$W/out/$S.json" ] && { echo "$S: already done"; continue; }
  M=$(python -I scripts/night_side/what_swung/replay70/make_totals.py "$S" "$W/totals.json") || { echo "$S: SKIPPED | $M"; continue; }
  rm -rf "$W/stage"/*; cp -r "C:/night28/web/$S" "$W/stage/$S"
  t0=$(date +%s)
  Rscript scripts/night_loop.R --every=1 --max-cycles=1 --source-type=web --source="$W/stage" --archive="$W/archive" --state="$W/night-state-flow70.rds" \
    --ref=output/booths-vic2026-ref.csv --council-lean=output/council-fp-2022.csv --turnout=output/council-district-stats-2022.csv \
    --enrolment=$V/enrolment/enrolment-2026.csv --places=$V/voting-locations/places-2026.csv --out="$W/out/$S.json.tmp" \
    --proj-sd=max --flow-pool=on --tcp-pair-cal=off > "$W/last-run-b.log" 2>&1
  if [ -s "$W/out/$S.json.tmp" ]; then mv "$W/out/$S.json.tmp" "$W/out/$S.json"; echo "$S: ok in $(( $(date +%s) - t0 )) s | $M | $(grep -E ' OK ' "$W/last-run-b.log" | tail -1 | cut -c40-140) | $(grep -cE 'NTS[13]!' "$W/last-run-b.log") seat-total warnings"
  else echo "$S: FAILED in $(( $(date +%s) - t0 )) s | $(grep -E 'FAILED|Error|NWL' "$W/last-run-b.log" | tail -2 | cut -c1-200)"; fi
done
echo "=== replay70b end $(date '+%H:%M:%S'): $(ls "$W/out"/*.json 2>/dev/null | wc -l) files"
