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

## RESULT

(filled in after the run)
