# Victoria 2026: where the extra Labor level came from (trace, 2026-12-01)

Read-only diagnosis. No model change. Follows `vic2026-learnings-2026-11-29.md` section A1 (the first trace,
"about 70% the polls, 30% us"), and splits "us" into its stages, then asks whether the same error shows up in
the past elections.

## Answer in four lines

1. **Most of it was the polls.** Every final poll had Labor too high and the Coalition too low. The 28-day poll
   mean missed by Labor +2.95 and Coalition -3.66. That is a bigger Labor-v-Coalition gap (6.6 points) than in
   any of the 32 past elections that had polls (the previous biggest was fed2019, 5.4).
2. **We added about 1.2 points of Labor on top of the last 8 polls, in three steps that partly cancel.** The
   trend sat above the late polls (+0.6). Rescaling the trend to 100 added +0.5. The recent-poll blend took 0.7
   back. The seat layer added +0.7 over the statewide level.
3. **Past elections show no general Labor lean.** Across 32 polled elections, the polls average +0.02 for Labor
   (15 of 32 too high), the trend -0.20, and the final seats +0.70 (SE 0.48). The seats are high for the
   Coalition too (+0.48), so that is a lift to both majors, not a tilt toward Labor. The Labor-minus-Coalition
   lean of the final seats averages +0.22 (sd 3.34, n 35).
4. **So Victoria 2026 was a one-off polling miss in direction, and a record one in size.** No Labor-specific
   correction is supported. The published spread already covered it: the realised Labor-minus-Coalition miss sat
   at about the 5th percentile of our own statewide draws. What is left is in "What fix this implies" below.

How this squares with the +4.3 / -4.5 in the brief: those are per-seat means from
`what-swung-primary-scores-vic2026.csv`. Vote-weighted, our seats minus the like-for-like projection is Labor
+4.32 and Coalition -4.48 (22.34 - 18.02, 31.24 - 35.72). Against the raw count so far it is +4.08 and -4.50.

## The stage table (Victoria 2026, published forecast)

Statewide first preferences, percent. "vs count" is the stage minus the count so far (positive means we were too
high). "change" is the step from the row above. The count is the VEC count as of the 1 Dec 1:19pm snapshot
(3,293,135 formal votes, 69.7% of enrolment), vote-weighted.

| # | stage | where (`scripts/fit_seats_full.R` at published sha `770ec16`) | Labor | Coalition | Labor vs count | Coalition vs count | change Labor | change Coalition |
|---|---|---|---|---|---|---|---|---|
| 0 | 2022 result, our classes | context | 37.01 | 34.59 | | | | |
| 1a | polls, final week (4, fieldwork midpoints 21-25 Nov) | AE file the run read, `C:/night28/swung/polls-final.csv` (sha `9809d3b`) | 20.00 | 33.00 | +1.74 | -2.74 | | |
| 1b | polls, last 8 (midpoints 14-25 Nov) | same | 21.19 | 32.50 | +2.93 | -3.24 | | |
| 1c | polls, plain mean of the last 28 days (12 polls) | same | 21.21 | 32.08 | +2.95 | -3.66 | | |
| 1d | polls, 20-day half-life average (what the blend targets) | `R/level_recent.R:64` `level_recent_decay_avg()` | 21.55 * | 31.86 * | +3.29 | -3.88 | | |
| 2 | trend endpoint, raw (`trend_as_at()`, as at 27 Nov UTC) | `:475`, endpoints `:573`, `state_mean` `:600` | 21.84 ** | 31.52 ** | +3.58 | -4.22 | +0.63 vs 1c | -0.56 vs 1c |
| 3 | trend rescaled so the classes sum to 100 (endpoints summed 97.69) | `:641` (un-anchored path, `AUSPOL_LEVEL_RECIPE=live`) | 22.36 | 32.26 | +4.10 | -3.48 | +0.52 | +0.74 |
| 4 | fundamentals anchor | `:620-660`, `AUSPOL_LIVE_LEVEL_ANCHOR=0` | no change | no change | | | 0 | 0 |
| 5 | recent-poll blend (`AUSPOL_LEVEL_RECENT=decay`, `AUSPOL_LEVEL_FED_R=0.15`) = published `forecast_level` | `:651`, printed `FP0` `:700` | 21.66 | 31.75 | +3.40 | -3.99 | -0.70 | -0.51 |
| 6 | 88 seat forecasts added up, weighted by 2022 formal votes | final `shares`, `:1738` | 22.34 | 31.24 | +4.08 | -4.50 | +0.68 | -0.51 |
| 7 | count so far (raw counted votes, vote-weighted) | VEC snapshot `20261201_131925` | 18.26 | 35.74 | 0 | 0 | -4.08 | +4.50 |

Rows 1a-1d are **AE's file only** (76 polls this cycle). The run's trend read AE's file plus a live Wikipedia
scrape that CI fetched and merged at 4:34am on 28 Nov (Sydney time), 90 polls in all (`PZ0`, `PPG2`). That
merged file lived on the runner and was not saved, so the poll rows here may differ from what the trend saw.

\* 1d computed by me from the AE file alone. The live blend also reads the Wikipedia layer and federal polls'
state breakdowns, so its target is not exactly this. NOT CONFIRMED (see "Printed vs derived").
\** Row 2 is derived: row 3 x 97.69 / 100. The run printed the sum (97.69, `LL1`) and row 3 (`LLP1`), not row 2.

For comparison, the like-for-like projection of the result (2022 plus each seat's matched swing) gives Labor
18.02 and the Coalition 35.72. Late postal votes could still move the count slightly toward the Coalition.

### Inside row 6: the seat layer, stage by stage

The `SMN1` line, printed after each stage. These are **plain means over the 88 seats, not vote-weighted**, so
read them as within-seat-layer steps only. On this basis the 2022 row reads Labor 36.59 and Coalition 34.22,
against 37.01 and 34.59 weighted, so plain and weighted means differ by about 0.4. The final row, 22.42 and 31.01,
matches the published JSON's `seats_mean` and the column means of `shares` in
`C:/night28/replay70/orig/night-state-vic-2026.rds` (I checked both).

| stage (`SMN1` label) | line | Labor | Coalition | change Labor | change Coalition |
|---|---|---|---|---|---|
| level (row 5, for reference) | `:700` | 21.66 | 31.75 | | |
| base (swing + slopes) | `:1426` | 21.61 | 31.15 | -0.05 | -0.60 |
| One Nation allocated + fill | `:1495` | 22.08 | 31.38 | +0.47 | +0.23 |
| new-independent shrink | `:1517` | 22.10 | 31.41 | +0.02 | +0.03 |
| before the trees (`base_pred`, after the pre-xgb nomination zero) | `:1619` | 22.30 | 31.75 | +0.20 | +0.34 |
| after the xgb trees | `:1626` | 22.76 | 30.84 | +0.46 | -0.91 |
| seat-poll blend | `:1658` | 22.46 | 30.99 | -0.30 | +0.15 |
| demographic, leader-seat, departed, salience, nomination zero, final | `:1669-1738` | 22.42 | 31.01 | -0.04 | +0.02 |

How each step moves the vote:

- **base.** At slope 1 every seat moves by `level now - a22`. The plain mean therefore sits off the level by the
  gap between the plain and the weighted 2022 mean, and by any own-vote substitutes. That gap is mostly the
  weighting, not a real shift. Not traced further.
- **One Nation + fill** (`:1468-1494`, `AUSPOL_ONP_FILL=prop`). One Nation stood in only 4 seats in 2022, so the
  base leaves 78 of the 100 points to the other classes. One Nation is then set to its allocated share, and the
  other classes are scaled up in proportion to fill what is left. Labor gets its share of that scaling (+0.47)
  even though it was already at the level.
- **pre-xgb nomination zero** (`NZP2`). 40 cells with no candidate standing (138.9 points of share in total) are
  handed out by flows. The majors gain +0.20 (Labor) and +0.34 (Coalition).
- **xgb trees** (`xgb_primary_predict_live()`, `:1620`). Labor +0.46, Coalition -0.91, One Nation -1.55, minor
  classes +2.26. The trees were given the **pre-blend** level as `level_pred` (`LLP1`, `:1553`,
  `AUSPOL_LIVE_LEVEL_PRED_TREND=1`): Labor 22.36 and Coalition 32.26. `base_margin` was the blended level. When
  that switch shipped (25 Oct), a live walk found no seat moved and no `level_pred` split inside the gap, so I do
  not attribute the +0.46 to it. NOT RE-CHECKED on this run.
- **seat-poll blend.** Pulls polled seats toward their seat polls: Labor -0.30, Coalition +0.15.

### Printed vs derived (where I looked)

- **Printed in the published run's log** (`C:/night28/swung/final-forecast-run.log`, GitHub run built 4:41am
  28 Nov Sydney time, sha `770ec16`, poll source `9809d3b`):
  - `LL1` (sum 97.69, anchor off, trend implies 46.25 two-party against a projection of 46.57)
  - `FP0` (row 5)
  - `LLP1` (row 3, and the blend's change: Labor -0.69, Coalition -0.51)
  - every `SMN1` row
- **Not printed:**
  - The blend's own line (`FSLR`, `R/level_recent.R:393`), which would give the weight, `n_eff` and target.
    `run_all.R` keeps only lines matching `^[A-Z]{1,2}[0-9]+`, and a four-letter code fails that pattern. The
    weight is therefore NOT CONFIRMED. From rows 3, 5 and 1d it comes out at about 0.86 for Labor. The
    Coalition does not solve consistently against my AE-only target, which suggests the live target differed
    (Wikipedia layer, federal breakdowns).
  - The house effects for the vic2026 cycle. Only `PPG2` (90 polls this cycle, 7 firms with their own house
    effect) and the validation-cycle checks are logged.
- **Not reproduced locally.** The local poll inputs are stale (the Wikipedia scrape is dated 13 Oct), so a local
  `trend_as_at()` would not match the run. Why the raw trend sits 0.6 above the 28-day poll mean for Labor
  (smoothing over October's 22-25 readings, house effects, or the paid-poll correction) is NOT TRACED.

## Past elections: is the error the same direction?

Source: `output/published-predictions.csv` (published-path seat predictions for every class, built 13 Nov; the
live models were promoted 23 Nov, so this is the build before that) and `output/level-recent.csv` (per election:
the unblended day-before trend, the 28-day poll mean, and the actual result, built 13 Nov). There are 35
elections, which include the 22 pairs. Seat columns are weighted by each seat's formal votes.

I checked coverage. The vote-weighted actual over the scored seats matches the statewide actual to within 0.05
points in 31 of 35 elections. The four exceptions are sa2018 (40 of 47 seats scored), wa2005 (46 of 57), nt2016
and sa2014, and they differ by 0.05 to 1.0 points.

Per election, points, forecast minus actual (positive = too high). "polls" is the 28-day poll mean, "trend" the
unblended level, "seats" the published seat forecasts added up, and "seats-trend" the recent-poll blend plus the
seat layer. n28 is the number of polls in the last 28 days.

| election | seats | Labor polls | Labor trend | Labor seats | Labor seats-trend | Coalition polls | Coalition trend | Coalition seats | Coalition seats-trend | n28 |
|---|---|---|---|---|---|---|---|---|---|---|
| fed2007 | 149 | +3.50 | +2.25 | +4.13 | +1.88 | -1.66 | -3.01 | -0.94 | +2.07 | 18 |
| fed2010 | 150 | +1.23 | +0.57 | +2.38 | +1.80 | -1.81 | -3.15 | -0.56 | +2.59 | 25 |
| fed2013 | 150 | +1.43 | +1.32 | +2.90 | +1.58 | -0.72 | -1.63 | +0.60 | +2.23 | 32 |
| fed2016 | 150 | +0.37 | -1.87 | +2.04 | +3.91 | -0.51 | -2.66 | +1.03 | +3.69 | 17 |
| fed2019 | 151 | +2.33 | +2.01 | +3.43 | +1.42 | -3.11 | -3.50 | -1.67 | +1.83 | 15 |
| fed2022 | 151 | +3.52 | +4.05 | +2.73 | -1.32 | -0.73 | -0.08 | +0.79 | +0.87 | 17 |
| fed2025 | 150 | -2.46 | -3.16 | -3.47 | -0.32 | +2.01 | +1.99 | +2.53 | +0.54 | 27 |
| nsw2011 | 93 | -2.05 | -2.59 | -2.49 | +0.10 | +0.35 | -1.47 | +0.57 | +2.04 | 6 |
| nsw2015 | 93 | -0.49 | -1.11 | +0.27 | +1.37 | -0.06 | -1.00 | +0.50 | +1.50 | 13 |
| nsw2019 | 93 | +2.89 | +1.27 | +4.77 | +3.51 | -1.71 | -1.34 | +0.33 | +1.67 | 4 |
| nsw2023 | 93 | -0.28 | -2.39 | +0.44 | +2.83 | -0.06 | -2.24 | +1.95 | +4.19 | 8 |
| nt2016 | 24 | . | -3.83 | +2.88 | +6.71 | . | -1.47 | +0.33 | +1.80 | 0 |
| nt2020 | 25 | . | -1.72 | +2.00 | +3.72 | . | +5.71 | +7.16 | +1.45 | 0 |
| nt2024 | 25 | . | -2.25 | +3.31 | +5.56 | . | -9.04 | +0.01 | +9.05 | 0 |
| qld2012 | 89 | +2.01 | +6.11 | +3.83 | -2.29 | -0.32 | +4.97 | +2.33 | -2.64 | 3 |
| qld2015 | 89 | -0.14 | +3.68 | +1.14 | -2.54 | -0.76 | +3.72 | +0.48 | -3.24 | 12 |
| qld2017 | 93 | -0.69 | -0.43 | +2.75 | +3.18 | -1.39 | -0.08 | +2.38 | +2.45 | 6 |
| qld2020 | 93 | -2.90 | -4.74 | -3.40 | +1.34 | +0.11 | +0.56 | -0.10 | -0.66 | 4 |
| qld2024 | 93 | -0.16 | -3.11 | -0.66 | +2.45 | -0.94 | -0.53 | +0.27 | +0.79 | 4 |
| sa2010 | 47 | -1.82 | +2.18 | -0.81 | -2.99 | -0.20 | -2.96 | -1.59 | +1.37 | 2 |
| sa2014 | 46 | -1.80 | -2.71 | -0.47 | +2.24 | -1.91 | -0.92 | -0.32 | +0.60 | 2 |
| sa2018 | 40 | -2.13 | -3.67 | -1.06 | +2.61 | -4.64 | -4.79 | -3.21 | +1.57 | 3 |
| sa2022 | 47 | +0.36 | -2.14 | +2.36 | +4.49 | -0.15 | -0.51 | +1.66 | +2.17 | 3 |
| sa2026 | 47 | -0.82 | +0.77 | -1.31 | -2.08 | -1.63 | -1.21 | -2.31 | -1.10 | 6 |
| vic2010 | 88 | -0.31 | -0.90 | -0.22 | +0.67 | -2.00 | -3.56 | -2.05 | +1.51 | 9 |
| vic2014 | 88 | -0.89 | -0.47 | -0.36 | +0.11 | -2.25 | -2.57 | -2.11 | +0.46 | 11 |
| vic2018 | 88 | -2.82 | -3.27 | -2.10 | +1.17 | +1.99 | +2.21 | +2.79 | +0.58 | 7 |
| vic2022 | 88 | +1.08 | +0.21 | +1.06 | +0.85 | -0.90 | -3.16 | -1.97 | +1.18 | 8 |
| wa2001 | 57 | +4.58 | +3.91 | +3.24 | -0.67 | +7.13 | +3.86 | +3.57 | -0.29 | 3 |
| wa2005 | 46 | +2.11 | +3.43 | +1.55 | -1.88 | +3.96 | +4.93 | +3.83 | -1.10 | 4 |
| wa2008 | 59 | +3.46 | +6.95 | +6.41 | -0.54 | -0.07 | +0.76 | +0.03 | -0.74 | 6 |
| wa2013 | 59 | +0.37 | +0.98 | -0.03 | -1.01 | -1.16 | +1.21 | -0.74 | -1.95 | 2 |
| wa2017 | 59 | -3.87 | -5.78 | -1.37 | +4.41 | +2.56 | +1.09 | +2.91 | +1.82 | 6 |
| wa2021 | 59 | -6.97 | -8.68 | -6.38 | +2.30 | +2.35 | +2.02 | +2.14 | +0.12 | 4 |
| wa2025 | 59 | +2.07 | +0.85 | +1.09 | +0.24 | +1.33 | +1.34 | +2.38 | +1.03 | 2 |
| **vic2026** | 88 | **+2.95** | **+4.10** | **+4.08** | **-0.02** | **-3.66** | **-3.48** | **-4.50** | **-1.02** | 12 |

vic2026 uses the same definitions: the rescaled trend (row 3), the 28-day poll mean (row 1c) and the
vote-weighted seats (row 6), against the count so far. One caveat: its "polls" column is AE's file alone, while the
past `avg28` came from the layered source. So vic2026's poll and trend-minus-poll figures are NOT STRICTLY
COMPARABLE with the rows above.

These 35 elections are the current all-elections shipping set (`quick_arm.R --pairs=all`), which contains the
22 pairs named in older docs. I did not mark which are which; `scripts/pool_backtests.R` lists the pairs.

Summary over elections. Each value is the mean error in points (positive = too high), with its standard error
across elections, and how many elections were too high:

| quantity | elections | Labor mean (SE), too high | Coalition mean (SE), too high | vic2026 Labor | vic2026 Coalition |
|---|---|---|---|---|---|
| polls (28-day mean) minus actual | 32 polled | +0.02 (0.44), 15/32 | -0.22 (0.39), 9/32 | +2.95 | -3.66 |
| trend minus actual | 32 polled | -0.20 (0.61), 16/32 | -0.37 (0.46), 12/32 | +4.10 | -3.48 |
| trend minus polls | 32 polled | -0.22 (0.33), 10/32 | -0.15 (0.33), 14/32 | +1.15 (AE only) | +0.18 (AE only) |
| seats (published) minus actual | 32 polled | +0.70 (0.48), 18/32 | +0.48 (0.33), 20/32 | +4.08 | -4.50 |
| seats minus trend (blend + seat layer) | 32 polled | +0.90 (0.37), 22/32 | +0.85 (0.30), 24/32 | -0.02 | -1.02 |
| seats minus actual | 17 polled since 2016 | +0.05 (0.71), 9/17 | +0.70 (0.47), 12/17 | | |

Labor minus Coalition lean of the error (positive = leaning Labor; spread is the standard deviation across
elections):

| lean | elections | mean | sd | largest past | vic2026 |
|---|---|---|---|---|---|
| polls (28-day mean) | 32 | +0.24 | 3.34 | +5.45 (fed2019) | +6.61 |
| final seats | 35 | +0.22 | 3.34 | +6.38 (wa2008) | +8.58 |

The xgb step alone, from `output/forecasts.csv` (time-forward models, built 13 Nov; plain seat means): xgb minus
`base_pred` averages Labor +0.09 (SE 0.16, 15 of 31 elections up) and Coalition -0.05 (SE 0.15, 10 of 31 up).
vic2026 was Labor +0.46 and Coalition -0.91. Only nt2024 (-1.02) took more off the Coalition; fed2016 (-0.87)
came close. Nothing suggests the trees systematically add Labor.

Does the late poll move keep going on polling day? Two regressions across 32 polled elections, each of the
form actual-minus-something on 28-day-mean-minus-trend:

- **Does the result keep moving past the 28-day mean?** Regressing actual minus 28-day mean gives correlation
  +0.22 for Labor (slope 0.29) and -0.19 for the Coalition (slope -0.23). The result lands on the same side as
  the late move in 17 of 32 for each. There is no reliable continuation to extrapolate.
- **How far should the blend move?** Regressing actual minus trend gives slope 1.29 for Labor and 0.77 for the
  Coalition. On average, moving Labor all the way to the recent polls would have been right; the shipped blend
  stops short (about 0.86 here). For Victoria 2026 that is worth about 0.1 points of Labor, because the blend
  target (row 1d, 21.55) is itself well above the final week.

## Conclusion

**Which stage added the extra Labor.**

- **The polls themselves: +2.9 to +3.0 against the count** (last 8, or 28-day mean). The final week alone was
  +1.7.
- **We added +1.15 net on top of the last 8 polls.** The trend sat above the late polls (+0.6). The rescale to 100
  added +0.5. The blend took -0.7 back. The seat layer added +0.7 over the level, of which the One Nation fill
  (+0.47), the pre-xgb nomination zero (+0.20) and the xgb trees (+0.46) are the Labor-raising pieces, partly
  undone by the seat-poll blend (-0.30).
- **The Coalition followed the same path in mirror:** polls -3.2 to -3.7, then we took off a further 1.26 from
  the last 8 polls (32.50 to 31.24). Step by step against the 28-day mean: trend -0.56, rescale +0.74, blend
  -0.51, seat layer -0.51 (of which the trees -0.91).
- **Not a source:** the fundamentals anchor was off (`AUSPOL_LIVE_LEVEL_ANCHOR=0`); the projection it would have
  used (46.57 two-party, against the trend's 46.25) leaned further to Labor. `AUSPOL_LEVEL_MODE=pred` only says
  where the xgb layer's statewide feature comes from; it does not set the live level, which is rows 3-5.
  `docs/benchmarks/vic2026/2026-11-28/ours-calls.csv` holds win probabilities, not primaries; the seat primaries
  used here are the final `shares` (and `what-swung-rival-primaries-vic2026.csv` for the per-seat scores).

**General or one-off.**

- **One-off in direction.** Across 32 past polled elections, neither the polls (+0.02 Labor, 15 of 32 too high)
  nor our trend (-0.20) over-forecast Labor on average.
- **The published seats run a little high on both majors** (+0.70 Labor, +0.48 Coalition). That is a lift to
  both, not a Labor lean. Since 2016 Labor is +0.05 (9 of 17).
- **Victoria 2026's lean (+6.6 in the polls, +8.6 in our seats) is larger than in any past election.**
- **Against our own history, the conversion was not unusually pro-Labor.** Seats minus trend for Labor was
  -0.02 against a usual +0.90. What was unusual was the Coalition losing 1.0 in conversion against a usual gain
  of 0.85, and the trend sitting 1.15 above the 28-day polls for Labor against a usual -0.22. That last figure
  uses AE's polls only, so it is not strictly comparable.

**What fix it implies, and the bar each must pass.**

1. **No Labor-down or Coalition-up correction.** The evidence above says it would be tuning to one election.
2. **Level uncertainty: measured, and it already covered this miss. No widening is supported.** This was item 1
   of the 29 Nov learnings ("check what range we published"). Printed from the published state
   (`night-state-vic-2026.rds`, `swd_all`, 100,000 statewide draws; `swd`, 20,000, agrees):
   - sd of the Labor draws 2.85, Coalition 2.65 (`psd` 2.55 and 2.60 before the draws' own rebalancing)
   - Labor-Coalition correlation **-0.38**, so the spread of Labor minus Coalition is **4.57**
   - The realised miss against the level (Labor -3.40, Coalition +3.99, lean -7.39) sat at z -1.19 for Labor,
     z +1.51 for the Coalition and z -1.62 for the lean. About 5.2% of draws had a lean at least that far.
   - History: the lean of the past poll errors has an sd of 3.34 (n 32). The draws' 4.57 is already wider than
     that, so the draws are not too narrow on this axis.
   - `AUSPOL_PARTY_COR=off` is in the published flags, and the run logged `CV7 wrote output/statewide-cov.rds
     (DEGRADED: independence assumed)`. Even so, the draws carry -0.38, presumably from a fixed total being
     shared out between the parties. I did not trace where the correlation comes from, or whether anything in
     the published configuration reads `statewide-cov.rds`. That is an observation, not a finding.
   - So the forecast was surprised about as much as a 1-in-20 event should surprise it. A wider level is not
     indicated by this election or by the record.
3. **The two-major lift in the seat layer (+0.9 each over the trend, 22 and 24 of 32).** This is real and
   general, but forcing the seats onto the level was already tried (`AUSPOL_LEVEL_CONSERVE`, three arms plus
   Amendment 1, 29 Oct) and REFUSED: all 35, +0.0147 log loss, 23 of 35 worse. Do not re-run it.
   - A narrower candidate is the One Nation **fill** (`:1468-1494`). It hands the gap a new party leaves back to
     every class in proportion, so a class already at its level gets more. `AUSPOL_ONP_FILL=uniform_major` exists
     for live only (TESTING since 25 Oct; no harness has the fill).
   - Bar: it needs a harness port before it can be measured at all (CLAUDE.md "a fix to one harness is a fix to
     all of them"). Then: pooled seat log loss on all 35 elections better by more than 1 SE (clustered on
     election), screened on AEF-7 first, no election worse beyond its guard, and sa2026 (the only past One Nation
     entry on this scale) reported separately.
4. **The trend sitting above the late polls for Labor (+1.15 here, against AE's polls only).** Not general
   (mean -0.22, 10 of 32 above), and its cause is NOT TRACED.
   - First step, no model change: print the `FSLR` line and the vic2026 house effects in the run log. Rename the
     code to fit `run_all.R`'s filter, or widen the filter. That makes the next trace exact instead of derived.
   - A per-class blend weight is the only lever the regression supports (Labor slope 1.29, Coalition 0.77).
     Bar: a pre-registered per-class `k`, the level screen (`scripts/screen_level_share.R`) first, then all 35 at
     the shipping bar. Its expected effect on Victoria 2026 is about 0.1 points, so it should not be sold as the
     fix for this miss.
5. **The xgb trees' Coalition -0.91 here** is the largest single stage of our own Coalition loss and is unusual
   (only nt2024 of the 31 past elections took more off the Coalition at this step).
   - Open question, NOT TRACED: which features did it? It needs a SHAP read of the live vic2026 rows (`LNP`
     class, 88 seats) against `base_margin`, before any arm.

## Files

- This trace: Python and R one-off reads. The only new run was `scripts/night_side/what_swung/build_seats.R`
  against `C:/night28/web` with its output written to the session scratchpad, not to `C:/night28/swung`.
- Earlier trace: `scripts/night_side/what_swung/level_trace.R`, output
  `C:/night28/swung/what-swung-level-trace-vic2026.csv` (30 Nov snapshot; its rows agree with this one to 0.1).
- Published forecast: `C:/night28/forecast-vic2026-final.json` (statewide `forecast_level` 21.66 / 31.75,
  `seats_mean` 22.42 / 31.01).
