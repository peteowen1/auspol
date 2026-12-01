# Pre-registration: independents and OTH_RIGHT on last election's postal and absent share (lane F follow-up)

Written 1 December 2026, before the switch was built or scored. Pete chose (10:15am) to build the follow-up to
`prereg-vote-type-2026-12-01.md`, whose ADDENDUM found three single-feature leads (placebo p 0.005 each, 200 shuffles,
19 elections, time-forward against the published path's 13 Nov misses):

- independents on last election's postal share: -0.87% of squared miss, 13 of 19 elections better;
- independents on last election's absent share: -0.67%, 12 of 19;
- OTH_RIGHT on last election's absent share: -0.53%, 13 of 19.

**This is not a clean test.** The three were picked from 35 single-feature diagnostics (about 1.75 chance passes
expected; 3 observed), on the same elections this screen will use. The harness screen below is the first measurement
through the real pipeline, with the shipped census and Labor early-share corrections in place, against a shuffled arm.

## What the change does

`AUSPOL_VOTE_TYPE_FEAT`: `"0"` off (default, registered in `scripts/published_flags.R`), `"1"` on, `"shuffle"` the
placebo (the vote-type columns permuted between seats within each election, fixed seed).

Where a seat cast many postal (or absent) votes LAST election, the model's independent (and OTH_RIGHT) primary is
moved by a slope times the seat's within-election z of that share. It extends `early_share_adjust()`: it lives in
`R/vote_type_adjust.R`, is called from `demographic_residual_apply()` beside Labor's early-share shift, before the same
row rebalance, and goes into the same shipped table. So every harness, `fit_seats_full.R` and `promote_rebuild.R` reach
it through the call they already make (no harness edits). It acts on the post-xgb shares (the as-at misses it is fitted
on are `actual_share - xgb_pred`), the same layer as the census and early-share corrections; harnesses only call that
correction when `AUSPOL_XGB_PRIMARY=1`, so `base_pred` is never changed and nothing counts twice.

- IND: last election's postal share and absent share, fitted together in one regression (they are correlated, and two
  separately fitted slopes would count the shared part twice). OTH_RIGHT: last election's absent share only.
- The seven census columns are partialled out, as in the Labor fit, so each slope measures what the census correction
  leaves.
- Time-forward: fitted on as-at misses of elections held strictly before the one predicted; at least 3 earlier
  elections and 100 rows. No intercept (centred within election).
- Shrunk, never gated (CLAUDE.md shrinkage rule): each coefficient times `b^2 / (b^2 + se^2)`, `se` clustered on
  election with `G/(G-1)`. A noise slope keeps almost nothing.
- Fitted on, and applied to, only seat rows where the class has a candidate (predicted share > 0): an independent's vote
  is never created where none stands. z is the seat's standing among ALL the election's seats with a value.
- Input: `prev-vote-type-share.csv` (pair, seat, prev_el, prev_postal, prev_absent; % of formal votes), built by
  `scripts/build_prev_vote_type_share.R` from `output/booths/` and the federal candidate file. Path from
  `AUSPOL_VOTE_TYPE_FILE` (default "" = `output/prev-vote-type-share.csv`). For this screen it is written to the session
  scratchpad, never `output/`.

## Screen

`scripts/quick_arm.R`, AEF-7 (fed2022, fed2025, nsw2023, qld2024, sa2026, vic2022, wa2025), 1,000 sims, against the
shipped configuration. Two arms, one process at a time:

- real: `AUSPOL_VOTE_TYPE_FEAT=1 AUSPOL_VOTE_TYPE_FILE=<scratch table>`
- placebo: `AUSPOL_VOTE_TYPE_FEAT=shuffle AUSPOL_VOTE_TYPE_FILE=<same table>`

1. **Identity.** sa2026 has no previous split (sa2022 is "declaration" only) and must come back unchanged under both
   arms. If it moves, the run is void.
2. **Primary: squared error of the IND and OTH_RIGHT primary**, on seat rows where that class stands, real arm minus
   placebo arm, SE clustered on election. **Pass:** for IND, real better than placebo by more than 1 SE AND better
   than baseline in more than half the elections that move. OTH_RIGHT is judged the same way, separately; the two
   classes are two tests.
3. **Guard.** Pooled seat-winner log loss over AEF-7 not worse than baseline beyond 1 SE (clustered on election), for
   the real arm.
4. **Report** beside each other for baseline, real and placebo: seat log loss (pooled, per election), IND and OTH_RIGHT
   primary RMSE with SE and n (seat rows), plus each election's fitted slopes and kept shares (the `VTF1` log line).

**Tie rule written now:** the screen-level effect is under 1% of independents' squared miss (about 0.13 points^2 on a
3.9-point RMSE), so seat log loss will very likely tie. If the primary passes and the guard holds, the recommendation is
a 22-election deciding run before any ship; if the primary fails for a class, that class is refused and Pete is told
with the split. A ship is Pete's call either way.

## RESULT, 1 December 2026 11:51am: independents PASS, OTH_RIGHT REFUSED, guard holds. Not shipped; next step is a 22-election deciding run, then Pete's call.

`quick_arm.R --reuse --slots=1`, AEF-7, 1,000 sims, code at 41644ab1; real arm cache `03af510c4dbb`, placebo arm
`88544fada1e6`, baseline `2394dc8ad148` (the placebo run's baseline `1beaff93844f` has a different key but is
byte-identical on all seven elections' sharedetail and allprobs). Scored by `scripts/score_vote_type_followup.R`.

**What it applied** (VTF1, fitted on the current model's as-at misses, census partialled): independents' slope on last
election's postal share -0.59 to -0.68 points per SD (SE 0.22-0.29, kept 84-88%); on absent share -0.09 to -0.25 (SE
0.36-0.53, kept 5-23%); OTH_RIGHT on absent share -0.03 to +0.02 (kept 0-6%). Independents move on average 0.4-0.5
points, at most 1.8, in seats where one stands.

1. **Identity: pass.** sa2026: 0 cells moved under both arms.
2. **Primary.** Squared error of the primary on seat rows where the class stands, change per election averaged, SE
   across elections (lower is better):

| class | rows | RMSE base | RMSE real | RMSE placebo | real - base | placebo - base | real - placebo (SE) | real better | verdict |
|---|---|---|---|---|---|---|---|---|---|
| IND | 356 | 5.062 | 5.017 | 5.073 | -0.465 (SE 0.255) | +0.075 (SE 0.068) | -0.539 (0.289) | 5 of 6 | **PASS** (1.9 SE) |
| OTH_RIGHT | 577 | 2.736 | 2.733 | 2.736 | -0.017 (SE 0.019) | +0.001 (SE 0.001) | -0.018 (0.020) | 2 of 6 | **REFUSED** (0.9 SE) |

   Independents by election (RMSE base -> real): fed2022 6.52 -> 6.44, fed2025 4.05 -> 3.99, nsw2023 5.26 -> 5.31,
   qld2024 2.46 -> 2.40, vic2022 4.35 -> 4.30, wa2025 7.08 -> 6.97. Through the row rescale the other parties' primaries
   also improve slightly (Labor RMSE 4.381 -> 4.367, Coalition 4.347 -> 4.342; Greens and One Nation unchanged).
3. **Guard: pass.** Seat-winner log loss over 681 seats: base 0.2392, real 0.2396 (+0.0004, SE 0.0017), placebo 0.2380
   (-0.0012, SE 0.0014). By election, real minus base: fed2022 +0.0022, fed2025 -0.0052, nsw2023 -0.0011, qld2024
   +0.0020, sa2026 0, vic2022 +0.0070, wa2025 +0.0002.

**Read this before shipping:** the seat metric does not follow the primary gain. The real arm is WORSE than the placebo
on seat log loss by +0.0016 (SE 0.0009), not a prereg clause but 1.8 SE. vic2022's +0.0070 is two seats: Shepparton
and Mildura, where the independent's share rose slightly (Mildura 37.6 -> 38.3 against an actual 41.2, nearer the
truth) and the National winner's probability fell. That is the tie rule's case: a primary-vote correctness gain of
about 0.05 points of RMSE that seats cannot confirm on 681 seats.

**Done after the screen:** OTH_RIGHT removed from `VOTE_TYPE_TERMS` (refused; its slope was shrinking to zero anyway).
The switch stays `"0"`. Before any ship: a 22-election deciding run (`scripts/deciding_run.ps1 -Arm
"AUSPOL_VOTE_TYPE_FEAT=1 AUSPOL_VOTE_TYPE_FILE=<table>"`), the builder in `rebuild_forecasts.sh`, `check_like_ci.R`,
a registry regen, the review gate and a live walk; then Pete's call.

## ADDENDUM, 1 December 2026 12:20pm: a third of the independents' gain is a level shift the fit never estimated

The slope is fitted with the shares and the miss centred over the seats where an independent stood, but the shift is
applied with z centred over EVERY seat with a value and then zeroed where none stands. So each election also gets a
level shift of slope x (mean z among standing seats), which nothing estimated and a within-election shuffle cannot
reproduce. Measured from the same caches (independent seat rows, real minus base; squared-error change split into
the election's mean move and the rest):

| election | rows | mean move (points) | total | level part | slope part |
|---|---|---|---|---|---|
| fed2022 | 73 | +0.082 | -1.084 | -0.562 | -0.522 |
| fed2025 | 89 | +0.070 | -0.485 | +0.062 | -0.546 |
| nsw2023 | 53 | -0.048 | +0.543 | +0.096 | +0.447 |
| qld2024 | 28 | +0.114 | -0.295 | -0.363 | +0.068 |
| vic2022 | 70 | -0.028 | -0.421 | -0.060 | -0.360 |
| wa2025 | 21 | +0.057 | -1.510 | -0.272 | -1.238 |
| mean | | | -0.542 | -0.183 | -0.359 |

The slope part alone (-0.359 per election, better in 4 of 6) is what the prereg meant to test; about a third of the
headline (-0.183) is an untested independents-up level shift that happens to help fed2022, qld2024 and wa2025. **The
fix** is to centre z over the standing seats at apply time, as at fit time; that changes the arm, so it needs a
re-screen against its own placebo before the deciding run. Not done here.

Seat log loss, read with the floor in mind: fed2025's -0.0052 (real) and -0.0064 (placebo) are both mostly Melbourne,
where the winner's probability went from 4 to 8 simulations of 1,000 in BOTH arms; fed2022's +0.0022 is mostly
Fowler, 6 to 4 simulations, real arm only. So "placebo better on seats by 0.0016 (SE 0.0009)" is mostly floor noise
plus Shepparton and Mildura; only the 20,000-simulation run can judge the guard.

**The live path is not wired yet** (add to the before-ship list): the daily run applies only the shipped
`demo-resid-<pair>.csv`, and `promote_rebuild.R` passes only `AUSPOL_DEMO_RESID_EARLY` into the correction, so with
`vote_type_mode()` defaulting to "0", flipping `published_flags.R` alone would never reach the live forecast. The
promote step needs `AUSPOL_VOTE_TYPE_FEAT` passed the same way, and `rebuild_forecasts.sh` the builder.

HEAD differs from the screened arm only by removing the OTH_RIGHT term (its largest shift was 0.01 points).

## AMENDMENT 1, 1 December 2026, before the re-screen (the original clauses above are unedited)

Pete/coordinator chose (12:15pm): fix the centring and re-screen. Commit 958c3e39 centres the apply-time z over the
seats where an independent stands (a test that fails on the previous code); 526f7f0d moves the table to the tracked
`external/reference/vote-type/prev-vote-type-share.csv` (byte-identical to the screened copy) and wires the promote step
and `rebuild_forecasts.sh` (switch still "0"). OTH_RIGHT is no longer read.

**Re-screen**, same design as the Screen section: AEF-7, 1,000 sims, real arm `AUSPOL_VOTE_TYPE_FEAT=1` and placebo
`AUSPOL_VOTE_TYPE_FEAT=shuffle` against the shipped configuration, scored by `scripts/score_vote_type_followup.R`.
Pass for independents: identity on sa2026; real better than placebo on independents' squared error by more than 1 SE
and better than baseline in more than half the elections that move; guard: pooled seat log loss not worse than
baseline beyond 1 SE. Expected: about two thirds of the first screen's gain (the slope part, -0.36 per election),
so it may pass by less or fail; either is reported.

**If it passes:** a detached 20,000-sim deciding run on all 22 elections (`scripts/deciding_run.ps1`, real arm, at a
quiet hour). The shipping decision stays Pete's: seat log loss pooled over the 22 with SE, independents' RMSE, and the
live walk.

### Re-screen, 1 December 2026 1:05pm: real arm done; PLACEBO ARM KILLED by the session's low-memory guard, so the gate is not yet judged

Code t51aed42 era (HEAD after 1c733b6b plus other agents' commits; baseline cache `7a9bd5815227`, its seat log loss
0.2403 against 0.2392 in the first screen because other lanes' code moved the baseline). Real arm `1a5e4683375b`,
12:36pm-1:03pm. The placebo arm (`AUSPOL_VOTE_TYPE_FEAT=shuffle`, cache `f19f28641c2b`) was stopped by Claude Code's
memory-pressure reaper before any harness finished; nothing of it is on disk. Not restarted: the reaper's rule is that
a killed job is restarted only when asked.

Real arm against its baseline (squared error change per election, averaged; RMSE points, lower is better):

| check | value |
|---|---|
| identity, sa2026 cells moved | 0 (pass) |
| IND, 356 seat rows: RMSE base -> real | 5.062 -> 5.030 |
| IND squared error change | -0.314 (SE 0.203), better in 4 of 6 moved elections |
| IND by election | fed2022 -0.54, fed2025 -0.55, nsw2023 +0.45, qld2024 +0.04, vic2022 -0.37, wa2025 -1.22 |
| seat log loss, 681 seats | 0.2403 -> 0.2406 (+0.0003, SE 0.0019): guard holds |

As expected, the fix removed the level part: -0.314 is close to the first screen's slope part (-0.359). Clause 2
(real against placebo by more than 1 SE) needs the placebo arm. If the new placebo lands near zero, as a centred
shuffle should, the real arm clears 1 SE (-0.314 against SE about 0.2); that is a forecast, not a result.

**Still to do:** rerun the placebo arm alone (`quick_arm.R "AUSPOL_VOTE_TYPE_FEAT=shuffle" --reuse --slots=1`, about
25 minutes, with at least 3.5 GB free), score with `scripts/score_vote_type_followup.R <cache> 7a9bd5815227
1a5e4683375b <placebo key>` (if the code version changes first, the baseline key will too, and the real arm must be
rerun beside it), then, on a pass, register the deciding run.

### Re-screen RESULT, 1 December 2026 1:50pm: independents PASS on the centred code

Placebo rerun detached (12:06-1:27pm, cache `f19f28641c2b`, baseline `7ef25f098f3d`); its baseline differed from the
first real arm's in fed2022's simulated win probabilities only (another lane's code), so the real arm was rerun beside
it (1:28-1:50pm, `a5f23f9aef8c`, baseline `7ae012d46826`, byte-identical to `7ef25f098f3d` on all seven elections).
Scored by `scripts/score_vote_type_followup.R`.

| clause | result | verdict |
|---|---|---|
| 1. identity: sa2026 cells moved, real / placebo | 0 / 0 | pass |
| 2. IND squared error per election, real - placebo (356 seat rows, 6 moved elections) | -0.366 (SE 0.213), 1.7 SE | pass |
| 2. real better than baseline | 4 of 6 (fed2022, fed2025, vic2022, wa2025; nsw2023 and qld2024 worse) | pass |
| 3. seat log loss, 681 seats: real - base | +0.0003 (SE 0.0019) | pass (within 1 SE) |

Independents' RMSE (points, lower is better): base 5.062, real 5.030, placebo 5.070. Seat log loss: base 0.2402, real
0.2406, placebo 0.2404; real minus placebo +0.0002 (SE 0.0019): a tie, as the tie rule expected. vic2022 still +0.0070
(Shepparton, Mildura), fed2025 -0.0060.

Next, per amendment 1: the 20,000-sim deciding run on all 22 elections, registered for 1:00am. Ship stays Pete's call.
