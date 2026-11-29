#!/usr/bin/env bash
# The night model AS IT STANDS NOW, re-run over saved VEC fetches from the saved pre-election state with the
# Coalition-versus-One-Nation flow at 70% (fix_state.R), for the "fixed flow" timeline video (Pete, 29 Nov 2026).
#   bash scripts/night_side/what_swung/replay70/replay70.sh          (from the repo root; resumable)
# One fetch about every 15 minutes from 6:12pm to 10:29pm on 28 Nov: after 10:29pm the PUBLISHED model already read
# the seat-level two-candidate totals, so later ticks come from the published files (merge_fixed.py). Each run is the
# live loop's own script on a staging folder holding that one fetch, with the live flags (--proj-sd=max --flow-pool=on
# --tcp-pair-cal=off, NIGHT_COUNTED_EXPECTED=1) and NO seat-level totals (none were saved for those hours). Nothing is
# uploaded and nothing under C:/night28/web, C:/night28/archive or output/ is written.
# Log: C:/night28/replay70/replay.log. Output: C:/night28/replay70/out/<stamp>.json
set -u
W=C:/night28/replay70; mkdir -p "$W/out" "$W/stage" "$W/archive"
exec >> "$W/replay.log" 2>&1
cd /c/dev/auspol || exit 1
echo "=== replay70 start $(date '+%H:%M:%S')"
# wait for the raw-count parse to finish first: two R jobs beside the live model is one too many for this laptop
# (REPLAY_NOWAIT=1 skips the wait: the night cycle measured about 0.6 GB here, with 4.6 GB free)
[ "${REPLAY_NOWAIT:-0}" = 1 ] || while ! grep -q "=== rawtl end" /c/night28/rawtl.log 2>/dev/null; do sleep 30; done
echo "raw-count parse finished; starting at $(date '+%H:%M:%S')"
V=external/reference/vec/2026
STAMPS=$(python -I - <<'PYEOF'
import os, glob
ds = sorted(os.path.basename(os.path.dirname(p)) for p in glob.glob("C:/night28/web/*/DONE"))
ds = [d for d in ds if d <= "20261128_222900"]
mins = lambda s: int(s[9:11]) * 60 + int(s[11:13])
pick = [ds[0]]
for t in range(18 * 60 + 30, 22 * 60 + 16, 15):
    c = min(ds, key=lambda s: abs(mins(s) - t))
    if c not in pick: pick.append(c)
if ds[-1] not in pick: pick.append(ds[-1])
print(" ".join(pick))
PYEOF
)
echo "fetches to run: $STAMPS"
export NIGHT_COUNTED_EXPECTED=1; unset NIGHT_TCP_SEAT_TOTALS
for S in $STAMPS; do
  [ -s "$W/out/$S.json" ] && { echo "$S: already done"; continue; }
  rm -rf "$W/stage"/*; cp -r "C:/night28/web/$S" "$W/stage/$S"
  t0=$(date +%s)
  Rscript scripts/night_loop.R --every=1 --max-cycles=1 --source-type=web --source="$W/stage" --archive="$W/archive" --state="$W/night-state-flow70.rds" \
    --ref=output/booths-vic2026-ref.csv --council-lean=output/council-fp-2022.csv --turnout=output/council-district-stats-2022.csv \
    --enrolment=$V/enrolment/enrolment-2026.csv --places=$V/voting-locations/places-2026.csv --out="$W/out/$S.json.tmp" \
    --proj-sd=max --flow-pool=on --tcp-pair-cal=off > "$W/last-run.log" 2>&1
  if [ -s "$W/out/$S.json.tmp" ]; then mv "$W/out/$S.json.tmp" "$W/out/$S.json"; echo "$S: ok in $(( $(date +%s) - t0 )) s | $(grep -E ' OK ' "$W/last-run.log" | tail -1 | cut -c22-150)"
  else echo "$S: FAILED in $(( $(date +%s) - t0 )) s | $(grep -E 'FAILED|Error|NWL' "$W/last-run.log" | tail -2 | cut -c1-200)"; fi
done
echo "=== replay70 end $(date '+%H:%M:%S'): $(ls "$W/out"/*.json 2>/dev/null | wc -l) files"
