#!/usr/bin/env bash
# Count-jump guard, every 5 minutes (Pete, 2 Dec 2026, Benambra: the VEC moved ~700 two-candidate votes from the Liberal
# to the Independent in one early voting centre and the model followed it). A separate loop, not a line in live_guards.sh:
# bash reads a running script as it goes, so that file is not edited while its loop runs.
#   check_count_jumps.py  a voting-centre row whose votes MOVED between columns between snapshots -> JMP1! in jumps.log
# Read-only on the night files; writes C:/night28/count-jumps.json, count-jumps-state.json, jumps.log.
# Start (detached):  Start-Process "C:\Program Files\Git\bin\bash.exe" -ArgumentList scripts/night_side/launchers/live_jumps.sh
exec >> /c/night28/jumps.log 2>&1
cd /c/dev/auspol || exit 1
echo "=== jumps start $(date '+%H:%M:%S')"
while true; do
  echo "--- $(date '+%H:%M:%S')"
  python scripts/night_side/check_count_jumps.py --back 2
  sleep 300
done
