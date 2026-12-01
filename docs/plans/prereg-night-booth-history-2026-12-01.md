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

## Amendment 1 (1 Dec 2026, about 10:25am, coordinator relaying lanes F and B; written BEFORE either arm below is fitted or scored; nothing above edited)

1. **H3, seat vote-type gap reversion** (from lane F's Q1, `docs/plans/prereg-vote-type-2026-12-01.md`: each party's
   seat lean by vote type carries over between elections, correlation 0.57-0.76 for the majors and Greens). The LEVEL of
   that lean is already in today's projection: every uncounted early / postal / absent / provisional block is projected
   from its OWN reference block's shares. What is not used is how the lean MOVES: our Q2 found a seat's type gap (type
   swing minus ordinary swing) at one election correlates -0.20 to -0.34 with its gap at the next. H3: each uncounted
   non-ordinary block of a seat gets `h = rho_type(type) x` its seat's type gap at the swing into the reference election
   (class by class), added to its projected swing (no netting: the counted ordinary booths do not carry it). `rho_type`
   per vote type = slope of gap on previous gap, ALP/LNP/GRN/others pooled, partial-pooled across types toward the
   all-type slope as for H1; fitted time-forward per night (pairs ended before it), "live" on all. Arms: H3 alone and
   H1+H3, against the same base, same Tier 1 criterion and guards, then Tier 2 if Tier 1 passes. Default off
   (`NIGHT_BOOTH_HISTORY_TYPES=1` beside `NIGHT_BOOTH_HISTORY`). The federal replays count no declaration vote on the
   night, so there H3 acts on every declaration block all night.
2. **Census flows for booths not yet in the two-candidate count** (lane B, `R/flow_census.R`): NOT built in this lane
   this session. It is a flow model, not a primary projection: it needs the booth-to-SA1 joins (lane B's scratch) for all
   three replayed nights, a per-booth flow inside `night_tcp_obs()`, and its own scoring on two-candidate shares. Reported
   as open with that reason, not as tested.

## Amendment 2 (1 Dec 2026, about 12:25pm, Pete via the coordinator; written BEFORE H1s is fitted or scored)

Pete: "if it helps slightly it's better than no help at all", and his standing rule that a weak signal goes in shrunk,
not refused. **H1s, shrunk polling-booth history:** the booth slopes stay as fitted; the booths' `h` (and so their effect
on the seat projection) is multiplied by a weight `lambda` that is earned across replayed nights:

- On each night n, `lambda_hat_n` = the least-squares multiplier of the full H1 change on that night's projection error,
  `-sum(e_base x D) / sum(D^2)` (D = H1 arm minus base projection, e_base = base error, over the Tier 1 checkpoint cells),
  SE clustered on seat. Pooled over the nights used, precision-weighted: `lambda_hat`, `se`.
- Shrunk toward 0 (off): `lambda = w x lambda_hat`, `w = tau^2 / (tau^2 + se^2)` with `tau^2 = lambda_hat^2` (the
  effect's own size as its prior spread: w = z^2 / (z^2 + 1)), clipped to [0, 1] (never more than the full H1, never
  reversed).
- **Time-forward:** each replayed night uses only the nights before it by date: fed2022 none (lambda 0, so H1s there is
  base exactly), vic2022 fed2022, fed2025 fed2022 + vic2022; the live value uses all three. Switch
  `NIGHT_BOOTH_HISTORY=shrunk` (live weight `.NIGHT_BOOTH_SHRINK`), replays `--booth-rho-scale=<lambda>`.
- **Scored** against the same base (lane F on), with H3 OFF so H1s is measured alone, on the three replays: raw
  projection, prior-combined projection, seat log loss (Tier 2 for nights with lambda > 0), per night. **Bar:** no night
  worse than its own noise (1 SE of its own clustered difference) on any of the three, and the prior-combined projection
  not worse pooled. Pass -> default ON with H3 for elections after 28 Nov 2026 (same gate; vic2026 unchanged).

## RESULT (1 Dec 2026)

Code: this branch (`R/night_booth_history.R`; `night_booth_update(booth_hist =)`, `project_seat_from_booths(booth_hist =)`;
live switch `NIGHT_BOOTH_HISTORY` in `R/night_runner.R`). Data: `scripts/night_booth_history_prep.R` (26 booth sets into
the night schema, class from candidacies for 94-100% of votes), `scripts/night_booth_history_analysis.R` (Q1, Q2, slopes).
All outputs in the session scratchpad; nothing under `output/`.

### Q1. How much of a booth's swing is the state, the seat, the booth, and does it persist?

Share of the vote-weighted sum of squared booth swings (percent), ordinary booths matched between consecutive
elections of one jurisdiction. RMS booth residual = the spread of a booth's swing around its seat's swing (points).

| jurisdiction | pairs | seats | booths (ALP rows) | ALP state / seat / booth | LNP state / seat / booth | GRN state / seat / booth | RMS booth residual ALP / LNP / GRN |
|---|---:|---:|---:|---|---|---|---|
| fed | 3 | 449 | 20,915 | 4 / 61 / 35 | 35 / 37 / 28 | 13 / 50 / 37 | 3.7 / 4.0 / 2.4 |
| nsw | 3 | 279 | 7,188 | 39 / 42 / 19 | 31 / 50 / 19 | 2 / 57 / 41 | 3.9 / 4.4 / 2.2 |
| qld | 3 | 279 | 7,167 | 16 / 48 / 36 | 41 / 34 / 25 | 11 / 51 / 38 | 4.7 / 4.8 / 2.4 |
| sa | 2 | 94 | 1,339 | 31 / 49 / 19 | 62 / 29 / 10 | 46 / 37 / 17 | 4.1 / 4.6 / 1.9 |
| vic | 4 | 348 | 6,790 | 48 / 32 / 19 | 34 / 42 / 24 | 13 / 50 / 37 | 3.7 / 4.0 / 2.1 |
| wa | 5 | 295 | 3,200 | 73 / 17 / 10 | 72 / 18 / 11 | 52 / 31 / 17 | 3.9 / 4.1 / 1.9 |

Matched share of the later election's ordinary votes: 55-99% by pair (wa2021->25 55%, fed2016->19 70% as fed2016 is
four states only; most state pairs 84-98%).

**Persistence: booth residuals REVERT.** Slope of a booth's residual on its residual at the previous swing (vote-weighted,
SE clustered on seat; 111,870 booth-class rows, 25,876 booths, 1,210 seat-elections): all classes -0.281 (SE 0.012); ALP
-0.236, LNP -0.241, GRN -0.347, ONP -0.345, IND -0.316, OTH -0.402. By jurisdiction (ALP+LNP+GRN) -0.22 (fed) to -0.32
(vic), every one negative. The level term (lane A1's, booth share minus seat share at the previous election) gives
-0.274: the same reversion seen another way. Part of the reversion is noise in the middle election's booth share (it
enters both swings with opposite sign); that part predicts just as well, so it is usable.

**Time-forward held-out** (each swing set scored with slopes fitted only on sets that ended before it). Booth residual
RMSE, points, lower is better; dMSE points^2, negative = history better, SE clustered on seat:

| scope | rows | seats | RMSE uniform swing | RMSE with history | dMSE (SE) |
|---|---:|---:|---:|---:|---:|
| lag 1, all targets | 109,955 | 1,156 | 3.310 | 3.180 | -0.843 (0.071) |
| lag 2, all targets with two earlier swings | 48,716 | 627 | 3.526 | 3.380 | -1.008 (0.130) |
| lag 2 vs lag 1, same rows | 48,716 | 627 | 3.389 | 3.380 | -0.061 (0.052) |

Every jurisdiction better at lag 1 (fed -0.71, nsw -1.22, qld -1.43, sa -0.71, vic -0.91, wa -0.57). Two previous
swings beat one by 1.2 SE: small; used per the rule.

### Q2. Vote types (early, postal, absent, provisional) against ordinary booths

Gap = a type's swing minus the seat's ordinary swing (points, + = the type swung more toward the class); per pair the
vote-weighted mean over seats, with its spread across seats. Full table `q2-mean-gaps.csv` (138 rows for ALP/LNP/GRN).
Examples: vic postal ALP +2.0, -1.4, -3.5, **+6.4** (2006->10 ... 2018->22); vic early ALP +1.4, +0.1, -2.2, +4.3; wa postal
ALP +5.7, -3.9, -3.8, +6.5, -1.4; qld postal ALP -3.1, +4.1, -4.0. Seat spread 2-4 points within a pair.

**Not stable.** Correlation of consecutive pairs' mean gaps over (jurisdiction, class) cells: absent +0.06 (33 cells),
early -0.14 (27), postal -0.54 (33), provisional -0.17 (39). Same seat, consecutive pairs: absent -0.20 (2,448), early
-0.28 (2,040), postal -0.34 (2,448), provisional -0.33 (2,547): like booths, a seat's type gap reverts. The historical
mean gap as a prior (H2) is worse than 0 time-forward on every type (addition 2), so it was not built. The live model's
type gaps measured on the night (`gap_k`) remain the right source for the mean; history carries no level for it.

### Q3, Tier 1: projection on the three real replayed nights (base and arm both with lane F, live settings)

Projection error of final first preferences, points, cells = (night, checkpoint, seat, class) at the first snapshot each
seat reaches 10 / 25 / 50% counted. dMSE = arm minus base, points^2, negative better, SE clustered on night x seat.
Snapshots: vic2022 hourly 7-11pm; federal 7:00, 7:30, 8:00, 8:30, 9:00, 9:30, 10:00, 11pm. Arm changed 14,565 of 15,647
cells, at most 2.5 points. History coverage of the reference ordinary vote: vic2022 97.7% (91.3% with two swings),
fed2022 70.2% (fed2016 four states only; none with two), fed2025 83.0% (58.4%).

| scope | cells | seats | RMSE base | RMSE arm | dMSE (SE) | z |
|---|---:|---:|---:|---:|---:|---:|
| **pooled (primary)** | 6,329 | 388 | 1.0470 | 1.0432 | -0.0080 (0.0074) | -1.08 |
| vic2022 | 1,422 | 87 | 1.2666 | 1.2537 | -0.0324 (0.0191) | -1.70 |
| fed2022 | 2,518 | 151 | 0.9701 | 0.9647 | -0.0104 (0.0086) | -1.21 |
| fed2025 | 2,389 | 150 | 0.9784 | 0.9830 | +0.0091 (0.0131) | +0.70 |
| 10% counted | 2,345 | 388 | 1.2028 | 1.1957 | -0.0170 (0.0109) | -1.56 |
| 25% counted | 2,321 | 384 | 1.0428 | 1.0389 | -0.0080 (0.0095) | -0.85 |
| 50% counted | 1,663 | 276 | 0.7837 | 0.7867 | +0.0047 (0.0062) | +0.77 |
| majors (ALP, LNP) | 2,096 | 388 | 1.3627 | 1.3592 | -0.0095 (0.0176) | -0.54 |
| posterior (prior combined) | 6,329 | 388 | 0.9913 | 0.9925 | +0.0025 (0.0054) | +0.47 |
| leave out vic2022 | 4,907 | 301 | 0.9741 | 0.9737 | -0.0009 (0.0078) | -0.12 |
| leave out fed2022 | 3,811 | 237 | 1.0948 | 1.0919 | -0.0064 (0.0109) | -0.58 |
| leave out fed2025 | 3,940 | 238 | 1.0865 | 1.0780 | -0.0184 (0.0088) | -2.08 |

Seats reaching each checkpoint: vic2022 87 / 87 / 70, fed2022 151 / 151 / 104, fed2025 150 / 146 / 102.
Mildura vic2022 (known answer): Coalition 34.1 -> 34.3 at 7pm, 42.3 -> 42.3 at 8pm (final 45.0): unchanged, as lane F's
trace predicted (Mildura's miss is its early vote, which the booth history does not touch). The arm did run (93% of
cells moved). Most helped: Lingiari fed2025, Greenvale and Mulgrave vic2022, Cooper fed2022; most hurt: Melbourne vic2022,
Whitlam and Cowper fed2025.

Clauses: primary below zero by 1.08 SE (passes, barely); leave-one-night-out stays below zero each time (passes); no night
worse by 2 SE of its own (fed2025 +0.7 SE: passes). The gain is small: 0.4% of projection RMSE.

### Generalisation guard: simulated report order, 11 state elections (`scripts/night_booth_history_simorder.R`)

Projection RMSE, points; dMSE points^2 (negative better), SE clustered on seat; fractions 10 / 25 / 50% of each seat's
night vote in `.night_order()`'s order, lane F on in both. wa2013 has no time-forward slopes (no lagged pair ended before
it): not testable. 28 cells (vic2018 Prahran, qld2020 Thuringowa, wa2017 Hillarys) project NaN in BASE and arm alike from
the prepared tables and are left out (pre-existing; cause not traced).

| scope | cells | seats | RMSE base | RMSE arm | dMSE (SE) | z |
|---|---:|---:|---:|---:|---:|---:|
| **pooled** | 13,864 | 856 | 1.6980 | 1.6877 | -0.0348 (0.0113) | -3.08 |
| vic (2014, 2018, 2022) | 3,969 | 260 | 1.5612 | 1.5517 | -0.0296 (0.0129) | -2.30 |
| nsw (2019, 2023) | 2,820 | 186 | 1.3589 | 1.3585 | -0.0012 (0.0185) | -0.06 |
| qld (2020, 2024) | 3,151 | 186 | 1.8484 | 1.8395 | -0.0326 (0.0185) | -1.76 |
| sa (2026) | 894 | 47 | 1.6039 | 1.5924 | -0.0366 (0.0194) | -1.89 |
| wa (2017, 2021, 2025) | 3,030 | 177 | 1.9922 | 1.9734 | -0.0747 (0.0409) | -1.83 |
| 10% / 25% / 50% | 4,610 / 4,627 / 4,627 | 856 | 2.220 / 1.479 / 1.241 | 2.205 / 1.468 / 1.239 | -0.067 / -0.033 / -0.005 | -2.4 / -3.8 / -1.6 |

Only wa2021 is worse (+0.073, 0.9 SE). Passes: pooled better by 3.1 SE, no jurisdiction worse.

### Which booth files this lane reads

| file(s) | used? | why |
|---|---|---|
| `output/booths/{nsw2011-23, qld2015-24, sa2018-26, vic2006-22, wa2005-25}-booth-fp.csv` (22 files) | USED | Q1, Q2, slopes, sim-order guard, replay history (converted by the prep script) |
| `output/booths-fed2019.csv`, `-fed2022.csv`, `-fed2025.csv` | USED | federal Q1/Q2 and the federal nights' history |
| `external/reference/aec/booths/fed2016-{NSW,QLD,SA,VIC}.csv` | USED (ordinary votes only) | the earliest federal swing; no other states or vote types on disk |
| `output/booths/*-booth-tcp.csv` (12 files: fed2022/25, qld2020/24, sa2018-26, vic2006-22) | NOT for history; read only to score the two-candidate share | booth two-candidate history belongs to lane B (booth 2CP x Census, refused) and lane D (three-candidate counts) |
| `pp-fed*` polling-place lists, `tpp-fed*` | NOT | no first preferences by candidate |

Two notes found on the way. **Prahran vic2014** has no booth votes in the booth file (every booth 0; one "All votes" row
of 37,003, filed `provisional` by the prep), so any projection using vic2014 as its reference divides by zero there:
the 28 NaN cells above are this kind of source gap (checked for Prahran; qld2020 Thuringowa and wa2017 Hillarys not
traced). **`booths-vic2026-ref.csv`** holds 225 rows from 2018 (seats with no usable 2022 booth); their history residual
is 0 (they are compared with themselves), so they are simply untreated. Live coverage on that file with vic2018 and
vic2014 as history: 1,635 reference booths, 93.8% of its ordinary vote with one earlier swing, 91.7% with two.

### Q3, Tier 2: seat winners and two-candidate share (H1)

Full simulated replays, 20,000 draws, same seeds, the live night's flags in both (`--pair-cal=0.945244,0.681490
--class-split=1 --cand-ref=copy --rep-sd=0.0458,0 --proj-tails=t --tcp-cand=1 --booth-knn=10,1,10,2`), arm adds
`--booth-hist --booth-rho`; vic2022 at 7-11pm hourly, federal at the Tier 1 times (the federal replay script runs the
"projected" denominator, as it always has). Scorer `scripts/night_booth_history_score_seats.R`; outputs in scratch `t2/`.
Seat-winner log loss of the declared winner (lower is better), at each seat's checkpoint snapshot; dLL arm minus base,
SE clustered on seat; "right" = seats with the winner above 0.5.

| scope | cells | seats | log loss base | arm | dLL (SE) | right base / arm |
|---|---:|---:|---:|---:|---:|---|
| **pooled (guard)** | 1,048 | 388 | 0.0783 | 0.0781 | -0.0002 (0.0007) | 1,024 / 1,025 |
| vic2022 | 244 | 87 | 0.0575 | 0.0554 | -0.0021 (0.0016) | 239 / 239 |
| fed2022 | 406 | 151 | 0.0623 | 0.0625 | +0.0001 (0.0009) | 398 / 398 |
| fed2025 | 398 | 150 | 0.1073 | 0.1080 | +0.0007 (0.0011) | 387 / 388 |
| 10% / 25% / 50% | 388 / 384 / 276 | | 0.0912 / 0.0761 / 0.0632 | 0.0905 / 0.0761 / 0.0636 | -0.0007 / -0.0001 / +0.0004 | |
| every seat, every snapshot (reported) | 2,848 | 389 | 0.0990 | 0.0998 | +0.0008 (0.0006) | 2,746 / 2,747 |

Two-candidate share of the declared pair (points; seats whose counted pair is the declared pair by class): pooled RMSE
1.3689 -> 1.3677, dMSE -0.0034 (SE 0.0177), 943 cells, 352 seats; vic2022 -0.0057 (0.0317), fed2022 -0.0122 (0.0191),
fed2025 +0.0071 (0.0379).

Guard passes (not worse by 1 SE pooled; no night worse by 2 SE of its own). Most helped: Northcote vic2022, Fowler and
Bennelong fed2022, Wills fed2025; most hurt: Cowper fed2025 (+0.33), Sturt and Ryan fed2022.

### Q3, H3 (amendment 1): vote-type gap reversion

Slopes (`rho-type-wide.csv`): a seat's centred type gap on its previous one, time-forward held-out over 15,043 rows (911
seat-elections): RMSE 2.336 -> 2.269 points, dMSE -0.308 (SE 0.068) points^2. Live slopes absent -0.236, early -0.261,
postal -0.194, provisional -0.275. fed2022 has NO type history (fed2016 on disk is ordinary votes only), so H3 is
untested there (its cells are byte-identical to base, dMSE exactly 0).

Tier 1, same cells and base as H1 (lane F on in both), points^2, SE clustered on night x seat:

| scope | H3 alone dMSE (SE) | z | H1 + H3 dMSE (SE) | z |
|---|---:|---:|---:|---:|
| **pooled (primary)**, 6,329 cells, 388 seats | **-0.0074 (0.0026)** | -2.86 | -0.0155 (0.0077) | -2.02 |
| vic2022 (87 seats) | -0.0283 (0.0079) | -3.56 | -0.0597 (0.0201) | -2.97 |
| fed2022 (151) | 0 (no type history) | - | -0.0104 (0.0086) | -1.21 |
| fed2025 (150) | -0.0028 (0.0047) | -0.60 | +0.0056 (0.0133) | +0.42 |
| 10% / 25% / 50% counted | -0.0111 / -0.0064 / -0.0037 | -2.6 / -1.9 / -1.9 | -0.0279 / -0.0144 / +0.0007 | -2.4 / -1.5 / +0.1 |
| majors (ALP, LNP) | -0.0197 (0.0066) | -2.98 | -0.0292 (0.0182) | -1.60 |
| posterior (prior combined) | -0.0050 (0.0022) | -2.34 | -0.0026 (0.0057) | -0.45 |
| leave out vic2022 | -0.0014 (0.0023) | -0.60 | -0.0027 (0.0079) | -0.34 |
| leave out fed2025 | -0.0102 (0.0030) | -3.39 | -0.0282 (0.0092) | -3.06 |

H3 alone: RMSE 1.0470 -> 1.0434; better at every checkpoint, on the posterior too, and no night worse. Unlike H1 its
gain does not fade by 50% counted. Most helped Caulfield and Sandringham vic2022, Werriwa fed2025; most hurt Bruce fed2025
(+4), Goldstein and Kooyong fed2025. Mildura unchanged (+0.1 to +0.2 for the Coalition).

Tier 2 for H3 alone (same replays and flags as H1's, arm `--booth-h3-only=1 --booth-rho-type`; vic2022 and fed2025 only,
since fed2022 has no type history and is byte-identical to base):

| scope | cells | seats | log loss base | arm | dLL (SE) | right base / arm |
|---|---:|---:|---:|---:|---:|---|
| **pooled (guard)** | 642 | 237 | 0.0884 | 0.0887 | +0.0003 (0.0007) | 626 / 625 |
| vic2022 | 244 | 87 | 0.0575 | 0.0568 | -0.0007 (0.0010) | 239 / 239 |
| fed2025 | 398 | 150 | 0.1073 | 0.1082 | +0.0009 (0.0009) | 387 / 386 |
| every seat, every snapshot (reported) | 1,640 | 238 | 0.1144 | 0.1152 | +0.0008 (0.0005) | 1,569 / 1,568 |

Two-candidate share of the declared pair: RMSE 1.4287 -> 1.4241, dMSE -0.0131 (SE 0.0106), 580 cells, 215 seats (vic2022
-0.0240, fed2025 -0.0062). Guard: not worse by 1 SE pooled (0.4 SE); fed2025 +1.05 SE of its own, under the 2 SE bar.
Most hurt Goldstein fed2025 (+0.27), Croydon vic2022; most helped Northcote vic2022, Melbourne fed2025.

Generalisation guard for H3 alone (simulated order, same 11 elections and cells as H1's): pooled RMSE 1.6980 -> 1.6945,
dMSE -0.0117 (SE 0.0088), 13,864 cells, 856 seats. vic -0.031 (2.1 SE better), nsw +0.006 (0.5 SE worse), qld -0.003,
sa -0.039, wa -0.004; worst single election nsw2019 +0.030 (1.8 SE of its own). Passes (not worse by 1 SE pooled; no
jurisdiction worse by 2 SE).

**Double count with lane F? No.** H1 in the simulated order with lane F OFF in base and arm (addition 3's knn-off pair,
run on the sim-order guard only; the Tier 1 knn-off pair was not run): pooled dMSE -0.0378 (SE 0.0118), against -0.0348
(0.0113) with lane F on; 10% / 25% / 50% -0.070 / -0.037 / -0.006 against -0.067 / -0.033 / -0.005. The same gain with
or without lane F, so the booth history and lane F's look-alike guess are not counting the same thing, and the fade by
50% counted is not lane F's doing. In passing: lane F's guess itself cuts the simulated-order base RMSE 1.838 -> 1.698.

### H1s (amendment 2): shrunk polling-booth history, FAILS; stays off

Weights (`scripts/night_booth_history_lambda.R`): the least-squares multiplier of the full H1 per night was fed2022 0.85
(SE 0.33, 151 seats), vic2022 1.71 (0.52, 87), fed2025 0.24 (0.36, 150). Time-forward shrunk weights: fed2022 0 (no
earlier night), vic2022 0.736 (from fed2022), fed2025 1.00 (fed2022 + vic2022 pooled 1.09, SE 0.28, so w = 0.94 and the
clip at 1 binds); live 0.712 (all three: 0.769, SE 0.218). So the scored H1s is base on fed2022, 0.736 of H1 on vic2022
and full H1 on fed2025.

| night | raw projection dMSE (SE) | prior-combined dMSE (SE) | seat log loss dLL (SE) |
|---|---:|---:|---:|
| fed2022 (151 seats, weight 0) | 0 | 0 | 0 |
| vic2022 (87, weight 0.736) | -0.0271 (0.0142) | -0.0106 (0.0093) | -0.0016 (0.0012) |
| fed2025 (150, weight 1.00) | +0.0091 (0.0131) | **+0.0202 (0.0103)** | +0.0007 (0.0011) |
| pooled (388) | -0.0026 (0.0059) | **+0.0052 (0.0045)** | -0.0001 (0.0005) |

Bar (amendment 2): no night worse than 1 SE of its own on any of the three, and prior-combined not worse pooled.
**Fails both:** fed2025's prior-combined projection is worse by 1.96 SE of its own, and the pooled prior-combined is worse
(+1.2 SE). The weight did what it was built to do (two nights earned it full weight), and the third night then
disagreed: fed2025 is the night H1 helps least (multiplier 0.24). Seat-level log loss is flat. Not defaulted on;
`NIGHT_BOOTH_HISTORY=shrunk` exists for a re-test as nights are added (refit `.NIGHT_BOOTH_SHRINK` with the lambda script).

## Recommendation (agent's, for Pete; nothing switched on)

- **H1, booth history for polling booths: leave OFF.** It passes every pre-registered clause, but only just: projection
  1.08 SE better, with all of it from vic2022 (leave vic2022 out: -0.0009, 0.1 SE); the posterior the simulation reads is
  0.5 SE worse; seat-level log loss -0.0002 (0.3 SE); the gain fades to nothing by 50% counted. A real pattern (Q1 is
  unambiguous: booth swings revert) that barely moves the night's numbers, because the many uncounted booths' deviations
  mostly average out within a seat.
- **H3, vote-type gap reversion: the candidate.** Projection 2.9 SE better with the posterior 2.3 SE better and no night
  worse; better at every checkpoint; two-candidate share 1.2 SE better; simulated-order guard 1.3 SE better. Seat-level
  log loss is flat (+0.0003, 0.4 SE), so it would not change calls, and it rests on two nights (fed2022 has no type
  history), with vic2022 carrying most of it (leave it out: -0.0014, 0.6 SE). Live: `NIGHT_BOOTH_HISTORY=1
  NIGHT_BOOTH_HISTORY_BOOTHS=0 NIGHT_BOOTH_HISTORY_TYPES=1 NIGHT_BOOTH_HISTORY_FILES=<vic2018 night table>,<vic2014 night
  table>`. The vic2014 night-schema table exists only in the session scratchpad (`scripts/night_booth_history_prep.R`
  writes it); it would need building somewhere durable first. Whether a 2.9 SE projection gain with a flat seat-level
  guard is worth switching on is Pete's call.
- **Vote-type history as a level (H2): refused** on its own time-forward check (worse than zero by 13 SE).
- **Lane B's night Census flows: not built** (amendment 1, item 2).
- **Open, not tested:** a level-reversion version of H3 (lane F's 0.6-0.7 lean correlation implies the lean itself
  reverts by 30-40% per election, a stronger signal than gap-on-gap); fed2022 type history needs fed2016 declaration
  votes, which are not on disk.
