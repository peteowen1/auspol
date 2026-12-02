#!/usr/bin/env bash
# LIVE, take 12 (2 Dec 2026): take 11 plus the VEC's three-candidate counts BY VOTING CENTRE (NIGHT_TCP_3CP_BOOTH=1): a
# seat with a "3CP results by voting centre" workbook in C:/night28/3cp-booth (kept current by live_3cp_booth.sh) reads its
# three-way split from the workbook, each centre weighted by its whole share of the seat's other votes, in place of the
# seat-total split. Everything else as take 11 (see live_take11.sh for its history). Start with
# C:\Program Files\Git\bin\bash.exe (not usr\bin\bash.exe), after stopping take 11.
exec >> /c/night28/run.log 2>&1
cd /c/dev/auspol || exit 1
export NIGHT_FLOW_GROUP_FILE=C:/dev/auspol/scripts/night_side/district-region-vic2026.csv
export NIGHT_STATE_FILE=C:/night28/replay70/night-state-shift271.rds
export NIGHT_COUNTED_EXPECTED=1
export NIGHT_TCP_SEAT_TOTALS=C:/night28/tcpcheck/tcp-seat-totals.json
export NIGHT_TCP_3CP_BOOTH=1
export NIGHT_TCP_3CP_BOOTH_DIR=C:/night28/3cp-booth
IDX=https://www.vec.vic.gov.au/results/2026-results/district-election-page
echo "=== take12 start $(date '+%Y-%m-%d %H:%M:%S'): take 11 + three-candidate counts by voting centre ($NIGHT_TCP_3CP_BOOTH_DIR)"
until bash scripts/night_vic2026.sh "$IDX" C:/night28 --upload --parallel=1 --every=300 --loop=--proj-sd=max --loop=--flow-pool=on --loop=--tcp-pair-cal=fitted; do echo "=== stopped with an error at $(date '+%H:%M:%S'); retrying in 60 s"; sleep 60; done
echo "=== live end $(date '+%Y-%m-%d %H:%M:%S')"
