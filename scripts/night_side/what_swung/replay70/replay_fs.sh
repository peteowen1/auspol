#!/usr/bin/env bash
# Replay of the night model WITH the flow shift switch on (NIGHT_FLOW_SHIFT=1, R/night_flow_shift.R), from the ORIGINAL
# pre-election state (no hand edit to the Coalition v One Nation flow), over saved fetches of 28-29 Nov: does the
# switch find the flows by itself? Same fetches and inputs as replay70.sh / replay70b.sh.
#   bash scripts/night_side/what_swung/replay70/replay_fs.sh      (from the repo root; resumable)
# Writes C:/night28/replay_fs/out/<stamp>.json and replay.log; nothing uploaded; nothing under output/ or C:/night28/web.
set -u
# FS_OUT: output folder (default C:/night28/replay_fs); FS_MODE: NIGHT_FLOW_SHIFT value, 1 (per pair) or pulls;
# FS_EVERY: run every Nth fetch only (default 1)
W=${FS_OUT:-C:/night28/replay_fs}; mkdir -p "$W/out" "$W/stage" "$W/archive"
exec >> "$W/replay.log" 2>&1
cd /c/dev/auspol || exit 1
echo "=== replay_fs start $(date '+%H:%M:%S')"
V=external/reference/vec/2026; STATE=C:/night28/replay70/orig/night-state-vic-2026.rds
[ -s "$STATE" ] || { echo "no original state at $STATE"; exit 1; }
STAMPS=$(ls C:/night28/replay70/out | sed 's/\.json$//' | sort | awk -v n="${FS_EVERY:-1}" 'NR % n == 1 || n == 1')
echo "fetches to run: $(echo $STAMPS | wc -w) | mode ${FS_MODE:-1}"
export NIGHT_COUNTED_EXPECTED=1 NIGHT_FLOW_SHIFT=${FS_MODE:-1}
for S in $STAMPS; do
  [ -s "$W/out/$S.json" ] && { echo "$S: already done"; continue; }
  if [[ "$S" > "20261128_222900" ]]; then
    M=$(python -I scripts/night_side/what_swung/replay70/make_totals.py "$S" "$W/totals.json") || { echo "$S: SKIPPED | $M"; continue; }
    export NIGHT_TCP_SEAT_TOTALS="$W/totals.json"
  else M="no seat totals (before 10:29pm 28 Nov)"; unset NIGHT_TCP_SEAT_TOTALS; fi
  rm -rf "$W/stage"/*; cp -r "C:/night28/web/$S" "$W/stage/$S"
  t0=$(date +%s)
  Rscript scripts/night_loop.R --every=1 --max-cycles=1 --source-type=web --source="$W/stage" --archive="$W/archive" --state="$STATE" \
    --ref=output/booths-vic2026-ref.csv --council-lean=output/council-fp-2022.csv --turnout=output/council-district-stats-2022.csv \
    --enrolment=$V/enrolment/enrolment-2026.csv --places=$V/voting-locations/places-2026.csv --out="$W/out/$S.json.tmp" \
    --proj-sd=max --flow-pool=on --tcp-pair-cal=off > "$W/last-run.log" 2>&1
  if [ -s "$W/out/$S.json.tmp" ]; then mv "$W/out/$S.json.tmp" "$W/out/$S.json"; echo "$S: ok in $(( $(date +%s) - t0 )) s | $(grep -E '^NFS[12]' "$W/last-run.log" | tail -1 | cut -c1-330)"
  else echo "$S: FAILED in $(( $(date +%s) - t0 )) s | $(grep -E 'FAILED|Error|NWL' "$W/last-run.log" | tail -2 | cut -c1-200)"; fi
done
echo "=== replay_fs end $(date '+%H:%M:%S'): $(ls "$W/out"/*.json 2>/dev/null | wc -l) files"
