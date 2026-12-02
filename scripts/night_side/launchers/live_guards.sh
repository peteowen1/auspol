#!/usr/bin/env bash
# Two guards, every 5 minutes (Pete, 2 Dec 2026: the site ignored the VEC's three-candidate count in Ivanhoe):
#   source_sentinel.py      new headings on the saved VEC pages = commission data nothing reads   -> SRC1!/SRC2! in guards.log
#   check_model_v_count.py  counted 3CP/2CP v the model's final-two odds, and a frozen model     -> MVC1!/2!/3! in guards.log
# Read-only on the night files; writes only C:/night28/source-sentinel.json, model-v-count.json, model-v-count-state.json, guards.log.
# Start (detached):  Start-Process "C:\Program Files\Git\bin\bash.exe" -ArgumentList scripts/night_side/launchers/live_guards.sh
exec >> /c/night28/guards.log 2>&1
cd /c/dev/auspol || exit 1
echo "=== guards start $(date '+%H:%M:%S')"
while true; do
  echo "--- $(date '+%H:%M:%S')"
  python scripts/night_side/source_sentinel.py
  python scripts/night_side/check_model_v_count.py
  sleep 300
done
