#!/usr/bin/env bash
# LIVE upper-house FORECAST v2 (Pete, 10:20pm): pass 1 = the upper-house model on the live lower-house first preferences
# with the narrowing measured tonight; pass 2 = the same model after blending in the de-biased upper-house COUNT.
# Uses tracked scripts/night_side/upper_live_blend.R (never a Temp scratchpad).
exec >> /c/night28/upperfc.log 2>&1
cd /c/dev/auspol || exit 1
BLENDER="scripts/night_side/upper_live_blend.R"
PRE_DIR="${AUSPOL_UPPER_PRE_DIR:-output}"
WORK_DIR="${AUSPOL_UPPER_WORK_DIR:-/c/night28/upperlive}"
mkdir -p "$WORK_DIR/live"
echo "=== upper forecast v2 start $(date '+%H:%M:%S')"
while true; do
  if Rscript "$BLENDER" base C:/night28/forecast-night.json "$PRE_DIR" "$WORK_DIR/live" > "$WORK_DIR/mk.log" 2>&1 \
     && Rscript scripts/build_upper_house_forecast.R --dir="$WORK_DIR/live" --out="$WORK_DIR/pass1.json" --sims=4000 > "$WORK_DIR/build1.log" 2>&1 \
     && Rscript "$BLENDER" blend C:/night28/forecast-night.json "$PRE_DIR" "$WORK_DIR/live" "$WORK_DIR/pass1.json" C:/night28/raw-vic2026.json C:/night28/raw-upper-house-vic2026.json > "$WORK_DIR/mk2.log" 2>&1 \
     && Rscript scripts/build_upper_house_forecast.R --dir="$WORK_DIR/live" --out="$WORK_DIR/upper-house-forecast-live.json" --sims=4000 > "$WORK_DIR/build.log" 2>&1; then
    up=$(timeout 90 wrangler r2 object put "inthegame-data/auspol/night/upper-house-forecast-live-vic2026.json" --file "$WORK_DIR/upper-house-forecast-live.json" --content-type application/json --cache-control "public, max-age=60" --remote 2>&1 | grep -E "Upload complete|rror" | head -1)
    echo "$(date '+%H:%M:%S') UPPERFC v2 $(grep -m1 'narrowing' "$WORK_DIR/mk.log" | cut -c1-70) | $(grep -E '^ +Coalition +[0-9]' "$WORK_DIR/build.log" | tail -1) | $up"
  else echo "$(date '+%H:%M:%S') UPPERFC FAILED: $(tail -1 "$WORK_DIR/build.log" | cut -c1-160)"; fi
  sleep 420
done
