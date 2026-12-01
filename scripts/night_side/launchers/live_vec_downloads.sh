#!/usr/bin/env bash
# The VEC's downloads-page files (postal and early voting summary, candidate information), every 30 minutes, raw and timestamped
# (2 Dec 2026, Pete: everything the VEC publishes). Not read by the live model yet (docs/plans/vec-everything-live-2026-12-02.md).
# Start: Start-Process "C:\Program Files\Git\bin\bash.exe" -ArgumentList scripts/night_side/launchers/live_vec_downloads.sh
exec >> /c/night28/vec-downloads.log 2>&1
cd /c/dev/auspol || exit 1
echo "=== vec downloads start $(date '+%H:%M:%S')"
while true; do
  echo "--- $(date '+%H:%M:%S')"
  python -I scripts/night_side/fetch_vec_downloads.py C:/night28/vec-downloads
  sleep 1800
done
