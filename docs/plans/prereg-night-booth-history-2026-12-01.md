# Pre-registration: election-night projection from booth HISTORY (lane E)

Written 1 Dec 2026, BEFORE any history fit, analysis table or replay arm was run. Plan:
`docs/plans/more-flow-data-2026-12-01.md` (lane E; ranked first in `docs/reviews/data-coverage-map-2026-12-01.md`, B1).
Starts from the standard decision rule in `docs/PRE-REGISTRATION-RULES.md`; departures are named.

## The problem

The night projection (`project_seat_from_booths()`) gives every uncounted ordinary booth of a seat the seat's counted
ordinary swing, measured against ONE previous election (`--ref`, e.g. `output/booths-vic2022.csv`). We hold booth first
preferences for about 30 elections (`output/booths/*-booth-fp.csv`, `output/booths-fed*.csv`,
`external/reference/aec/booths/fed2016-*.csv`), and none of the earlier ones reach the night. If a booth's swing
relative to its seat persists (or reverts) from one election to the next, the first booths in carry a predictable bias
that the uniform seat swing cannot see. Lane A1 (27 Nov) tried a one-election version (swing on the booth's own
reference LEVEL) and it helped vic2022 by 2.8 SE while hurting both federal nights; that split is a named risk here.

## Questions answered first (data, before any arm), all time-forward

**Q1 booth persistence.** Ordinary booths matched across consecutive elections of the same jurisdiction (in-district by
name, then by a name unique statewide, as `match_booth_units()`), classes from `classify_party()` via candidacies.
For each class (ALP, LNP, GRN, ONP, IND, OTH pooled as listed) and each matched booth, swing `d` = share change
(points). Decompose vote-weighted: state swing, seat swing minus state, booth residual `e` = d minus its seat's swing.
Report the variance share of each component, by jurisdiction and class, with n booths and n seats.
Persistence: regress `e_t` on `e_{t-1}` (lag 1) and on `e_{t-1}, e_{t-2}` (lag 2), weighted by booth votes.
**Time-forward held-out:** for each later booth-swing set, fit on sets whose final election date is before it, score
MSE of `e_t` (vs predicting 0, the uniform swing) on it. Lag 2 is used in the arm only if its pooled held-out MSE is
below lag 1's by more than 1 SE (clustered on seat); otherwise lag 1 only. The level-reversion term (lane A1's) is
reported beside them for comparison, never put in the arm (it already failed).

**Q2 vote types.** Per election pair and seat: each non-ordinary type's swing minus the ordinary swing, by class
(the `.night_type_gap()` arithmetic). Report the vote-weighted mean gap by type, class and election, n seats, and
stability: the correlation of consecutive elections' mean gaps over (type, class) cells, and of seat-level gaps.

## The arms (both default off, byte-identical when off; switch `NIGHT_BOOTH_HISTORY`, read in `R/night_runner.R` only)

- **H1 booth history.** Each live ordinary unit gets an expected deviation `h_u = rho1(cls) e_{u,t-1} [+ rho2 e_{u,t-2}]`
  (its booth residual(s) at the previous swing(s), mapped through the booth matches; 0 where it has no history).
  Projection: the seat's ordinary swing is measured NET of the counted booths' `h` (vote-weighted), and each uncounted
  ordinary booth is projected at `ref share + net swing + h_u`. With every `h = 0` this is today's projection exactly.
  `rho` per class fitted on the Q1 booth swings whose final election precedes the night by date (sa2022 is before
  fed2022, wa2025 before fed2025), partial-pooled toward the all-class value by `n_eff / (n_eff + k)` with the class's
  sampling variance (no min_n, no clip at zero: a negative rho, reversion, is used as found).
- **H2 vote-type history.** Today's pooled type gap is shrunk toward 0 by `n / (n + gap_k)`; a type with no counted unit
  anywhere tonight has NO gap. H2 shrinks toward the historical gap instead: `gap = w tonight + (1 - w) hist`, and a
  (type, class) with nothing counted tonight takes `hist`. `hist` = vote-weighted mean seat gap over earlier pairs of
  the same jurisdiction, shrunk toward the all-jurisdiction earlier mean by `m / (m + 3)`, m those pairs. hist = 0 is
  today's code exactly.
- **H1+H2** together.

## Scoring

**Tier 1 (projection, no simulation).** `scripts/fit_night_projection_sd.R --extract-only=1` on the three real replayed
nights (vic2022 VEC feed, fed2022 and fed2025 AEC feed), cand_ref copy, gap_k 5, total "expected" (the live settings),
`--out` in scratch, never `output/`. Checkpoints: for each night and seat, the FIRST snapshot at which the true counted
share (counted votes over final votes) reaches 10%, 25%, 50%. Cells = (night, checkpoint, seat, class); n seats
reaching each checkpoint reported.

- **Primary:** projection RMSE of final first preferences (points, all classes), pooled over nights and checkpoints;
  arm minus base squared error (dMSE), SE clustered on (night, seat). Pass: dMSE below zero by more than 1 SE.
  MDE: lane A's pooled dMSE SE was ~0.16 points^2 on 7,378 cells; that is the size of effect this can resolve.
- Reported per checkpoint, per class group (majors ALP+LNP, GRN, others) and on the posterior (prior combined).
- **Not one night's quirk** (departure: the unit is the night, 3 of them): leave-one-night-out, the pooled dMSE stays
  below zero with each night dropped; and **no night worse** by more than 2 SE of its own seat-clustered dMSE.
- **Generalisation guard (simulated order).** `night_booth_update(frac = 0.1, 0.25, 0.5)` (the report order of
  `.night_order()`: small ordinary booths first, early last, postal after) on every state pair with two earlier booth
  sets: vic2014, vic2018, vic2022, nsw2019, nsw2023, qld2020, qld2024, sa2026, wa2013, wa2017, wa2021, wa2025.
  Pooled dMSE not worse by more than 1 SE, and no jurisdiction worse by more than 2 SE of its own.
- **Known answer (dry run, before scoring):** Mildura vic2022, Coalition at 7pm (corrected base 34.1, final 45.0):
  printed for base and arm; a broken arm shows up as no change anywhere (the arm prints the cells it changed and must
  change more than 0).
- Off-is-identical: base re-extracted on the branch, max |difference| 0 against the switch-off run.

**Tier 2 (seat winners and two-candidate share).** The simulated replays (`night_replay_feed.R`, `night_replay_vec.R`)
at the times nearest each checkpoint, base vs arm, same seeds: seat-winner log loss (decisive guard: not worse by more
than 1 SE pooled, SE clustered on seat) and two-candidate share error of the declared pair. If Tier 2 cannot be run in
this session, the recommendation says "screen pass only, not shippable" rather than dropping it.

## What would make an apparent win unacceptable

- Gain on vic2022 only while both federal nights are worse (lane A1's shape): fails the per-night clause.
- Any `rho` or historical gap fitted on an election at or after the night it is scored on.
- A win that comes from the switch changing cells with no history (h = 0 must leave a booth's projection unchanged
  except through the net seat swing).
- Coverage: the share of each night's live ordinary votes with at least one history swing is printed; an arm "winning"
  with coverage under 20% on a night is reported as untested there, not as a win.

## Additions (written 1 Dec 2026 after Q1 and Q2 ran, BEFORE any replay arm was scored; clauses above unedited)

1. **Lag 2 is used** by the rule above: on the same 48,716 booth-class rows (627 seats), lag 2 held-out dMSE -0.061
   points^2 (SE 0.052) against lag 1. A booth with two earlier swings takes the lag-2 slopes, one with only one takes
   the lag-1 slope (both fitted time-forward per night; `rho-wide.csv`).
2. **H2 is not run as an arm.** Its prior was scored directly, time-forward, on the seat type gaps it would predict
   (`scripts/night_booth_history_analysis.R`, NBHA10): the historical mean gap is WORSE than today's 0 on every type
   (all types dMSE +1.02 points^2, SE 0.08, 15,213 seat-type cells over 1,465 seats; absent +0.39, early +0.63,
   postal +1.66, provisional +2.69). Consecutive elections' mean gaps are uncorrelated or negatively correlated
   (absent +0.06, early -0.14, postal -0.54). H2 replaces 0 with that prior wherever nothing of a type is counted, so it
   can only move the projection the wrong way; refused from the strongest version available (every jurisdiction's
   earlier pairs, shrunk), not from a subset.
3. **Base and arm both run lane F's per-booth guess** (`--booth-knn=10,1,10,2`), the live night's default since 28 Nov,
   so the comparison measures the arm on top of what ships. Applied after lane F in the code. The knn-off pair is
   reported beside it, not decisive.
4. Live slopes (`.NIGHT_BOOTH_RHO`, vic2026) are fitted on every pair; each replayed night uses its own time-forward
   slopes (targets vic2022, fed2022, fed2025). fed2022's history is fed2016 only, which covers NSW, VIC, QLD and SA
   (ordinary votes); its coverage is printed (NPSD9).

## RESULT

(written after scoring; the clauses above stay unedited)
