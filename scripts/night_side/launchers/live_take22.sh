#!/usr/bin/env bash
# LIVE, take 22 (written 6 Dec 2026, 11:30pm): take 21 plus NIGHT_GL_FLOW=1 (Labor's share to the Greens over the Liberal from the Greens v Liberal booths: 0.745, se 0.086, 211 booths in 10 seats). 10:58pm snapshot: Essendon GRN 60.6 to 56.4; nothing else moves a point. Runs from the worktree C:/dev/auspol-ag. Start with Git's bin bash.exe after stopping take 21 by explicit PID.
# Take 21 history follows.
# (was take 21 (6 Dec 2026): take 20 plus NIGHT_3WAY_FLOW=1 (each class's three-way split from the VEC's three-candidate counts by voting centre, in seats ending Labor, Greens, Liberal) and NIGHT_PAIR_REACH=3 (in those seats the VEC's counted pair moves no draws where the third of the last three is within 3 points). 8pm snapshot: Broadmeadows ALP 77.5 / GRN 21.9 to 52.3 / 47.1, Essendon LIB 88.8 to GRN 60.6 / LIB 39.2; Melton, Sunbury, Eureka unchanged. Runs from the worktree C:/dev/auspol-ag. Start with Git's bin bash.exe after stopping take 20 by explicit PID.
# Take 20 history follows.
# (was take 20 (6 Dec 2026): take 19 with NIGHT_AG_FLOW_CLASSES back to its default (OTH,ONP). Take 18 switched One Nation's cells off on its wide standard error and the how-to-vote card; against the real three-candidate counts that was the wrong way (Labor / Greens share of passed-on votes, Ivanhoe count 0.13 / 0.42: 0.18 / 0.32 with One Nation moved, 0.21 / 0.29 without). Runs from the worktree C:/dev/auspol-ag. Start with Git's bin bash.exe after stopping take 19 by explicit PID.
# Take 19 history follows.
# (was take 19 (6 Dec 2026): take 18 plus NIGHT_INCLUDE_LATE=1 (absent, provisional and marked-as-voted votes kept: about 97,000 counted absent votes statewide were missing from the count) and NIGHT_TCP_LATE_SPREAD=0.055,0.005,0.0167 (spread of the two-candidate share = unseen share x 5.5 points, unseen votes floored by the VEC's own early, postal and absent figures, one draw in 60 keeps its full spread). 5pm snapshot: Prahran LIB 80 to 97, Benambra LIB 55 to 91. Runs from the worktree C:/dev/auspol-ag (night-final-spread merged in). Start with Git's bin bash.exe after stopping take 18 by explicit PID.
# Take 18 history follows.
# (was take 18 (6 Dec 2026): take 17 plus NIGHT_AG_FLOW_CLASSES=OTH: the Labor v Greens flow moves the others' cells only, not One Nation's. One Nation to Labor over Greens read 0.14 with se 0.31 from 6 seats yet took about half weight (the blend weights by votes, not precision): Broadmeadows Greens 12.8% with it, 1.8% without, on the 2:40pm snapshot. Runs from the worktree C:/dev/auspol-ag. Start with Git's bin bash.exe after stopping take 17 by explicit PID.
# Take 17 history follows.
# (was take 17 (5 Dec 2026): take 16 plus NIGHT_EXPECTED_BASIS=final (counted share over 2022's full turnout, not its election-night count: 69 seats read 100% counted a week on, 11 with this; forecasts move little, Prahran LIB 73 to 80 on the 6:42pm scratch). Runs from the worktree C:/dev/auspol-ag. Start with Git's bin bash.exe after stopping take 16 by explicit PID.
# Take 16 history follows.
# (was take 16, 5 Dec 2026): take 15 plus NIGHT_AG_FLOW=1 (Labor's share over the Greens of the others' and One Nation's votes, learned from the Labor v Greens booths). RUNS FROM THE WORKTREE C:/dev/auspol-ag (branch night-ag-flow), not C:/dev/auspol, so dev's unreviewed commits stay out of the live loop. Start with Git's bin bash.exe after stopping take 15 by explicit PID.
# Take 15 history follows.
# (was take 15, 4 Dec 2026): take 14 plus each seat's early and postal votes at count_cover.by_type (NIGHT_POSTAL_EARLY_FILE: VEC summary totals, the 2022-based expectation and the counted votes), for ITG. Display only; the forecast is unchanged. Start with Git's bin bash.exe (C:/Program Files/Git/bin/bash.exe, not the usr/bin one), after stopping take 14 by explicit PID.
# Take 14 history follows.
# (was take 14, 3 Dec 2026): take 13 plus the preference flow learned from the counted booths (NIGHT_CLASS_FLOW=1, Greens' cells only: PR #303). Melton One Nation 20% to 62% on the 3pm snapshot. The major parties' flows stay off (NIGHT_CLASS_FLOW_CLASSES default GRN). Start with Git's bin bash.exe (C:/Program Files/Git/bin/bash.exe, not the usr/bin one), after stopping take 13 by explicit PID.
# Take 13 history follows.
# LIVE, take 13 (2 Dec 2026, 6:20pm): take 12 plus the unseen-votes projection (NIGHT_TCP_UNSEEN=1): the counted votes keep their own two-candidate result and only the unseen votes are projected (Pete: "we only have to predict the flow for the remaining 17%"). St Albans 50.0 -> 52.8% Labor against the VEC count 52.9%; mean gap to the count 1.28 -> 0.23 points over 86 seats. Take 12 history follows.
# (was take 12, 2 Dec 2026): take 11 plus the VEC's three-candidate counts BY VOTING CENTRE (NIGHT_TCP_3CP_BOOTH=1): a
# seat with a "3CP results by voting centre" workbook in C:/night28/3cp-booth (kept current by live_3cp_booth.sh) reads its
# three-way split from the workbook, each centre weighted by its whole share of the seat's other votes, in place of the
# seat-total split. Everything else as take 11 (see live_take11.sh for its history). Start with
# C:\Program Files\Git\bin\bash.exe (not usr\bin\bash.exe), after stopping take 11.
exec >> /c/night28/run.log 2>&1
cd /c/dev/auspol-ag || exit 1
export NIGHT_FLOW_GROUP_FILE=C:/dev/auspol/scripts/night_side/district-region-vic2026.csv
export NIGHT_STATE_FILE=C:/night28/replay70/night-state-shift271.rds
export NIGHT_COUNTED_EXPECTED=1
export NIGHT_TCP_SEAT_TOTALS=C:/night28/tcpcheck/tcp-seat-totals.json
export NIGHT_TCP_3CP_BOOTH=1
export NIGHT_TCP_UNSEEN=1
export NIGHT_CLASS_FLOW=1
export NIGHT_POSTAL_EARLY_FILE=C:/night28/vec-downloads/postal-early.xlsx
export NIGHT_AG_FLOW=1
export NIGHT_EXPECTED_BASIS=final
export NIGHT_INCLUDE_LATE=1
export NIGHT_3WAY_FLOW=1
export NIGHT_PAIR_REACH=3
export NIGHT_GL_FLOW=1
export NIGHT_TCP_LATE_SPREAD=0.055,0.005,0.0167
export NIGHT_TCP_3CP_BOOTH_DIR=C:/night28/3cp-booth
IDX=https://www.vec.vic.gov.au/results/2026-results/district-election-page
echo "=== take22 start $(date '+%Y-%m-%d %H:%M:%S'): take 21 + NIGHT_GL_FLOW=1; take 20 + NIGHT_3WAY_FLOW=1 + NIGHT_PAIR_REACH=3; take 19 with One Nation back in NIGHT_AG_FLOW (classes default); take 18 + NIGHT_INCLUDE_LATE=1 + NIGHT_TCP_LATE_SPREAD=0.055,0.005,0.0167; take 17 + NIGHT_AG_FLOW_CLASSES=OTH; take 16 + NIGHT_EXPECTED_BASIS=final; take 15 + NIGHT_AG_FLOW=1 (Labor v Greens flow, worktree auspol-ag); take 14 + NIGHT_POSTAL_EARLY_FILE (early/postal by_type); take 13 + NIGHT_CLASS_FLOW=1 (Greens flow from the counted booths); take 11 + three-candidate counts by voting centre ($NIGHT_TCP_3CP_BOOTH_DIR)"
until bash scripts/night_vic2026.sh "$IDX" C:/night28 --upload --parallel=1 --every=300 --loop=--proj-sd=max --loop=--flow-pool=on --loop=--tcp-pair-cal=fitted; do echo "=== stopped with an error at $(date '+%H:%M:%S'); retrying in 60 s"; sleep 60; done
echo "=== live end $(date '+%Y-%m-%d %H:%M:%S')"
