#!/usr/bin/env bash
# LIVE, take 11 (7:05am 30 Nov): the Coalition v One Nation split as history per party and seat plus the 27.1-point shift measured in this count (fix_state_shift.R; Pete, AskUserQuestion 30 Nov 7am). # take 10: flat 70/30 (NIGHT_STATE_FILE; Pete, AskUserQuestion 30 Nov). Flags unchanged. # take 9 (3:10pm 29 Nov): restart only, to load the booth change (One Nation and independents as their own keys, candidate rows; NIGHT_BOOTH_SPLIT=0 turns it off). Flags unchanged from take 8. # take 8 (7:55am 29 Nov): also --tcp-pair-cal=off (no extra weight on the pair the VEC chose to count; Pete, AskUserQuestion); take 7 (2:45am 29 Nov): also NIGHT_COUNTED_EXPECTED=1 (counted share against expected votes in every seat; Pete: do it now); take 6 (11:50pm): gentle on the VEC after it stopped answering us at 11:23pm: 1 page at a time, every 300 s, by-booth 2CP pages not requested (VEC_SKIP_TCP=1); take 5 (11:05pm): also --flow-pool=on (the preference flow counted tonight in seats with the same final pair is applied to seats with no count for theirs; Pete: urgent, Ripon); take 4 (10:35pm): also NIGHT_TCP_SEAT_TOTALS (the model reads the VEC seat-level two-candidate totals); take 3 (6:31pm): as take 2, plus --proj-sd=max (Pete, AskUserQuestion 6:30pm): the projection
# error is widened in the first few percent counted, after Gippsland East went to 99% One Nation on one 36-vote booth.
exec >> /c/night28/run.log 2>&1
cd /c/dev/auspol || exit 1
# export VEC_SKIP_TCP=1   # OFF from 30 Nov 6:50pm: the VEC serves the by-booth 2CP pages again (re-counted pairs; Pete)
export NIGHT_FLOW_GROUP_FILE=C:/dev/auspol/scripts/night_side/district-region-vic2026.csv   # 30 Nov 8pm: cross-seat flow pooling by upper-house region
export NIGHT_STATE_FILE=C:/night28/replay70/night-state-shift271.rds
export NIGHT_COUNTED_EXPECTED=1
export NIGHT_TCP_SEAT_TOTALS=C:/night28/tcpcheck/tcp-seat-totals.json
IDX=https://www.vec.vic.gov.au/results/2026-results/district-election-page
echo "=== take11 start $(date '+%Y-%m-%d %H:%M:%S'): --proj-sd=max --flow-pool=on, state shift +27.1 party by party"
until bash scripts/night_vic2026.sh "$IDX" C:/night28 --upload --parallel=1 --every=300 --loop=--proj-sd=max --loop=--flow-pool=on --loop=--tcp-pair-cal=fitted; do echo "=== stopped with an error at $(date '+%H:%M:%S'); retrying in 60 s"; sleep 60; done
echo "=== live end $(date '+%Y-%m-%d %H:%M:%S')"
