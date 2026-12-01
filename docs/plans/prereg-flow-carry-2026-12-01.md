# Pre-registration: carry each preference pair's recent shift into the pre-election flows (2026-12-01)

Written and committed BEFORE any arm is screened. Brief from Pete via the parent session (1 Dec): "the next election
(NSW March 2027) should START from better flows, before any votes are counted."

## Rules this work must never break

1. Time-forward only: the carried shift for election E, and the weights that make it, come from elections dated before E.
2. Off is byte-identical: `AUSPOL_FLOW_CARRY=0` (the published value) changes nothing.
3. Never write under `output/`; screens run in quick_arm's scratch directory.

## Why

Victoria 2026: our final forecast had One Nation preferences about 50% to the Coalition (history); the count showed
about 80%. Labor's share of minor-party preferences ran about 10 points high (Ivanhoe, Williamstown: others' preferences
about 14% Labor, 45% Greens, 40% Liberal). Statewide primaries were the best of 9 forecasters; seat calls near the bottom.

Research 30 Nov (`docs/plans/flows-baseline-shift-2026-11-30.md`): each pair's shift (logit of the share reaching A over B,
minus a time-forward baseline) carries about 0.43 from the same place's previous election and about 0.23 from the
vote-weighted mean of the shifts elsewhere in the 3 years before; time-forward error of the predicted shift 0.257 against
0.294 with no carry.

## The arm (`AUSPOL_FLOW_CARRY`, `R/flow_carry.R`)

carried shift(pair, E) = b_same x same + b_recent x recent

- `same`: the pair's shift at the previous election in the same jurisdiction; `recent`: vote-weighted mean of its shifts at
  elections elsewhere in the 3 years before E; 0 when absent.
- b_same, b_recent: Bayesian weighted regression through the origin on every earlier election x pair (features of each
  row from rows before it), prior N(0, 0.5^2) per weight, residual spread estimated. Refitted at every target.
- Applied in every flow cell where both members of the pair survive (logit shift within the pair's combined share;
  `night_flow_shift_apply()`), in the shared conditional table, the superset table and every seat's own override
  (XGBoost flows and how-to-vote card). Not in the pooled fallback row.
- Wired once: `seat_state_sim()` (every harness's final simulation: fed, vic, nsw, qld, sa, wa, nt) and
  `fit_seats_full.R` (before the night-state save, so the night starts from the same flows).

Two values, both screened:

- **"1"**: shifts measured against the POOLED earlier-elections baseline (the research definition, as briefed).
- **"2"**: shifts measured against a baseline recency-weighted at `AUSPOL_FLOW_RATE_HL` (2 years), the half-life the
  production flow rates already use. Production flows lean on recent elections already, so "1" may count the same
  movement twice; "2" measures what a recency-weighted history misses, which is closer to what production misses.

Inherited cliffs, named (from the research definitions; not changed here): elsewhere window 3 years; a shift row needs
3+ seats; an event needs 200+ baseline votes. Replacing them with smooth weights is a follow-up, not this arm.

## Known before measuring (stated so it cannot be explained away later)

Pooled baseline, vic2026 (weights 0.40 / 0.24 from 147 earlier rows): Coalition v One Nation carried **-0.19**, i.e.
AWAY from the Coalition, against a count of about +1.35. vic2022 was -0.23 and recent shifts elsewhere -0.42 (fed2022,
fed2025). **The carry would not have fixed vic2026's One Nation flow; it would have made it slightly worse.** Labor v
Greens carried -0.13 (toward the Greens), the direction the count went. So the case for this arm rests on the average
election, not on the one that prompted it.

## Measurement

Order: flow-level secondary first (seconds), then the seat screen.

**Flow-level secondary (component judged on its own, actual primaries)**: every pair event (one exclusion in one seat
where both A and B received votes) at every election with an earlier baseline: vote-weighted bits per vote of the A/B
split, baseline alone vs baseline + carried shift, both modes. Per-election mean change, SE across elections, count of
elections better. `scripts/flow_carry_screen.R`.

**Seat screen (primary)**: `scripts/quick_arm.R "AUSPOL_FLOW_CARRY=<1|2>"`, default AEF-7 (fed2022, fed2025, nsw2023,
qld2024, sa2026, vic2022, wa2025) at 1,000 sims, then `--pairs=all` for any arm not clearly worse on AEF-7 (pooled change
not above +1 SE). Primary metric: pooled seat-winner log loss, SE clustered on election, every scored election and seat
named with its count.

**Size of the effect against the instrument's noise**: flow shifts of 0.1-0.4 logit move a split 2-10 points, decisive in
a handful of seats per election. Past quick_arm flow arms moved pooled log loss by 0.0001-0.0008 with SE 0.0001-0.0003.
Expect an effect of the same order; the screen can resolve it only if it is at the top of that range. A within-1-SE
seat result is therefore "not resolved", not "no effect", and the flow-level secondary carries the direction.

## Decision rule

Recommend shipping a value ("1" or "2") only if ALL hold, on all elections (`--pairs=all`):

1. Pooled seat log loss better by more than 1 SE.
2. Leave-one-election-out: the pooled change stays negative with any single election removed.
3. No election worse by more than 0.010 (mean per seat).
4. The flow-level secondary is better (negative per-election mean change) for that mode.

Both pass: the lower pooled log loss; within 1 SE of each other, "2" (measured against what production uses).

**Unacceptable even if 1-3 pass**: the flow-level secondary is worse for that mode (a seat gain from flows that are
measurably wrong is a compensating error); FCA2 shows zero cells moved anywhere (the arm did not run); the gain sits
entirely in elections whose weights were fitted on fewer than 30 earlier rows (early targets, where the carry is mostly
prior).

Neither passes: stays off; Pete is told plainly that it is not shipping and why, with the vic2026 numbers above.

## Limits, stated now

- 1,000 sims floors winner probabilities at 0.0005: far-tail changes are invisible. A 20k deciding run is only for shipping.
- Victoria 2026 has no declared results yet, so it is not scored; it is reported after the fact (starting flows vs count).
- The carry is measured against a cell-table baseline, not the production XGBoost flows; the seat screen is the test of
  whether it helps the flows actually used.

## AMENDMENT 1 (1 Dec, ~7:45am, before any screen): Pete's Coalition v One Nation starting level as a third arm

Added on Pete's instruction via the parent session ("the Coalition v One Nation pair is the main reason our Vic 2026 seat
calls lost"; he called 60-70% to the Coalition before the election). Original clauses above are unedited.

- **Arm P**: `AUSPOL_FLOW_CARRY=<mode> AUSPOL_FLOW_CARRY_PRIOR="LNP|ONP=0.65"` (sd `AUSPOL_FLOW_CARRY_PRIOR_SD` = 0.33,
  the pair's spread of past shifts). The prior is on the pair's shift, centred where the history share (the baseline's
  own vote-weighted LNP share of LNP+ONP at the target, from earlier elections) would reach 0.65; it is combined with the
  carried shift by precision (the carry's spread = the residual spread of the carry fit, about 0.27). So the data
  (the carry) moves his value; his value moves the carry.
- **Mode for arm P**: the carry mode ("1" or "2") with the lower flow-level secondary (all pairs), chosen from the
  flow-level screen BEFORE any seat screen.
- **Seat screens**: three arms reported on AEF-7, then all elections: history only (= the baseline), carry (both modes as
  above), carry + Pete.
- **Decision for arm P (CLAUDE.md global: "when Pete says what a modelling number should be, put it in the model")**:
  it is his call, so the ship rule above does not gate it. The screen can only flag it: if the pooled seat log loss is
  worse by more than 2 SE on all elections, that is reported to him once with the number, and his value stays his call.
  Count first: the backtest's Coalition v One Nation evidence rests on the elections with One Nation pair events; that
  count is reported beside the result, and under about ten it cannot decide either way.
- Applying 0.65 to past elections (2007-2025) tests his number as a standing level; he stated it for vic2026. Elections
  before 2024 are therefore reported apart from 2024 onward (qld2024, fed2025, sa2026), which is the era his call is about.

## AMENDMENT 2 (1 Dec, ~8:40am, after the flow-level screen, before any seat screen)

Two things the flow-level screen (`scripts/flow_carry_screen.R`) showed, and what they change. Clauses above unedited.

1. **Bug found and fixed before any seat screen**: the recency-weighted baseline (mode "2") recycled its weight vector
   inside grouped sums (data.table: a free vector in a grouped `j`). Mode "1" was unaffected (weights all 1). Rerun after
   the fix: flow-level secondary, per-election mean change in bits per vote (negative = better), 31 elections:
   mode "1" -0.00054 (SE 0.00142, 18 better); mode "2" -0.00016 (SE 0.00100, 20 better). By amendment 1's rule, **arm P
   is built on mode "1"**.
2. **Arm P as written in amendment 1 is nearly inert, for a reason that matters**: measured on the final two only (the
   quantity Pete's 65% describes), the HISTORY already gives the Coalition 62.7% (pooled) / 65.9% (2-year) of
   LNP+ONP at vic2026, while the flows the forecast used gave about 50-57%. A prior on the shift relative to history
   therefore moved vic2026 by +0.10 logit only. The gap is in the production flows (per-seat trees), not in history.
   So arm P now targets the flows USED: the target level L = precision combination of logit(0.65) (sd 0.33) and
   history + carried shift (sd = carry residual); then one logit shift d per election, found so that the
   final-two composite of the flows the simulation will use (each seat's own cell, else the shared table; classes
   weighted by first preferences; seats by others' share x Coalition share x One Nation share) equals L; d applied to
   every cell where both survive, like the carry. `flow_carry_level_shift()`; prints FCA3 (before, after, history).
   Other pairs in arm P keep the carry shift of mode "1".

FCA3 also prints, for every pair and every election under any carry arm, the final-two composite of the flows used
against the history share: the direct measure of how far production flows sit from their own history.

## AMENDMENT 3 (1 Dec, ~8:15am, after the AEF-7 screen of mode "1", before screening this arm)

Mode "1" on AEF-7 was WORSE (+0.0018, SE 0.0011). Its own FCA3 lines show why, and they are the advisor's blocking
question answered: the carry is a shift measured against HISTORY but was added to the PRODUCTION flows, which sit far
from history. Coalition v One Nation final two, to the Coalition:

| Election | Flows used (production) | History (final two, earlier elections) | Actual (final-two transfers) |
|---|---|---|---|
| qld2024 | 49.4% | 59.9% | 57.4% |
| fed2025 | 49.8% | 59.5% | 58.9% |
| sa2026 | 49.5% | 59.3% | 72.8% |
| vic2026 | 51.3% | 62.7% | ~80% (count) |

Production understated the Coalition in every recent Coalition v One Nation final two, by 8-23 points; the pooled history
was closer every time; the carry (recent shifts negative) pushed production further the wrong way.

**Arm L** (new switch value `AUSPOL_FLOW_CARRY_LEVEL=1`, with `AUSPOL_FLOW_CARRY=1`): the carry in LEVEL form. Every pair
with a final-two history share is moved, by one logit shift per election, so the final-two composite of the flows USED
equals history + carried shift (the same `flow_carry_level_shift()` as arm P); pairs with no final-two history keep the
relative shift. Arm P stays as amendment 2 defined it (already queued); **arm LP** = L plus Pete's level on LNP|ONP is
added. Both scored on the same rule as the original arms; the
decision rule and unacceptable clauses above apply unchanged.

## AMENDMENT 4 (1 Dec, ~8:35am, Pete's decision via AskUserQuestion, before any screen of it): Senate-ballot anchor

Trace (sent to the parent 8:25am): Labor voters' split between the Coalition and One Nation in the vic2026 flows used
was set by the per-seat trees at 55.1% (`R/xgb_flow_override.R:430`) and moved only to 56.4% by the One Nation
calibration (`R/onp_flow_cal.R:80`, w = 5/(5+20) with k = 20 from `scripts/published_flags.R:367`) toward a history
rate of 61.8% resting on 5 elections and 11 exclusions. The transfer corpus holds 7 exact Labor-excluded Coalition v One
Nation final twos in total. The count said about 80%.

**Arm S, `AUSPOL_ONP_FLOW_SENATE=1`** (`R/onp_flow_senate.R`, `scripts/senate_four_order.py`): every per-seat cell where
the Coalition (LNP or NAT) and One Nation both survive, excluded class f, starts from the Senate rate r_sen(f) (share of
the target state's Senate ballots, all states for a federal target, with first preference f ranking the Coalition above
One Nation, among those ranking either) at the latest federal election BEFORE the target, then moves toward the past
contests' history: r = r_sen + w (r_hist - r_sen), w = E/(E+k), E and k as in the shipped calibration. No Senate file
before the target (targets on or before 2 July 2016) or no rate for the class: the shipped tree + calibration.

**Decision: Pete's call, it ships** (CLAUDE.md global rule; 7 past exact contests cannot refuse it). The AEF-7 screen is
run and reported as information, with the count of elections it touches; the vic2026 after-the-fact Labor-excluded
cell is reported (Pete expects about 75%). Run BEFORE the remaining carry arms (L, LP).

## AMENDMENT 5 (1 Dec, ~9:20am): the first Senate-anchor screen tested a defective arm; fixed and rescreened

**What went wrong, in order.** The arm's first unit test failed: in a cell where Labor, the Coalition and One Nation all
survive (Greens excluded), Labor's share went from 0.60 to 0.23. I changed the test's expectation instead of the code.
The cause: the shipped calibration (`onp_flow_cal_apply()`) applies a One Nation pair ratio as an odds multiplier and
then rescales every Labor/Coalition survivor together with One Nation, so raising the Coalition-over-One-Nation ratio
took share from Labor too. The AEF-7 screen of that version (+0.0035, SE 0.0034; sa2026 +0.0359) showed exactly that:
every Labor winner listed lost probability (Hartley, Morphett, Hunter, Paterson ...), every Coalition winner gained.
That result is NOT a score of the Senate anchor and is kept below only as the record. An 18-election run of the same
code was stopped (the parent's instruction) before it finished.

**Fix**: an anchored pair moves only inside its own combined share (Coalition + One Nation), every other survivor
untouched; the shipped (unanchored) calibration step is unchanged and runs first. Test
`tests/testthat/test-onp-flow-senate.R` now asserts Labor stays 0.60 in that cell; it FAILED on the first version (0.23)
and passes on the fix. Off (`AUSPOL_ONP_FLOW_SENATE=0`) the shipped path is the same code as before (baselines of the
screen before and after the Senate commit are byte-identical in allprobs and sharedetail on all 7 AEF-7 elections).

**Correction to amendment 3's table and arm P.** The "flows used" column there is my every-class composite (each class's
DIRECT split between the Coalition and One Nation, weighted by first preferences); the "history" and "actual" columns are
final-two exclusions, which in a real count mostly carry Labor's bundle. Different quantities: the 8-23 point gap is
overstated. Like for like (Labor excluded, two left, vic2026): 56.4% used, 61.8% history (5 elections), ~80% count.
Arm P aimed its level at the composite, so its +0.0022 is not a test of Pete's 0.65; arms L and LP aimed at the same
composite and are NOT run.

## AMENDMENT 6 (1 Dec, ~10:15am, Pete via the parent, before any measurement of these): recency in the One Nation flows

Pete: "is there recency weighting ... SA26 is really relevant as ON has become a major party in only the past year ...
some form of decay would help". Two arms, each screened on AEF-7 against the Senate-anchor baseline (the ACT/NT-fixed
`AUSPOL_ONP_FLOW_SENATE=1` pinned with `--base`), per election with sa2026 and fed2025 shown, plus the vic2026
after-the-fact Labor-excluded Coalition v One Nation cell.

- **Arm N, `AUSPOL_ONP_FLOW_CAL_NEFF=1`**: in `onp_flow_cal()` the history rate r_hist is already recency-weighted
  (half-life `AUSPOL_FLOW_RATE_HL`, 2 years) but its shrink weight w = E/(E+k) counts elections undecayed. Arm N uses
  the DECAYED effective count, E_eff = sum over elections of 0.5^(age/2), one weight per election (not per vote or per
  exclusion: an election's count is one draw of how that electorate splits, and sa2026's 29 One Nation final counts
  would otherwise swamp the rest). So sa2026 (age 0.7 y at vic2026) counts ~0.8 of an election, fed2016 ~0.06.
  Note the direction: with the Senate anchor on, a SMALLER E_eff moves the split toward the Senate rate, a larger one
  toward history. "0" = the shipped undecayed count, byte-identical.
- **Arm T, flow trees trained with recency weights**: the per-seat flow trees (`scripts/fit_xgb_flows_tf.R`, tag tf2)
  are trained with NO sample weights; its half-life 2 applies only to the rate FEATURES. `AUSPOL_TRAIN_DECAY_H` (8 y)
  is the primary-vote trees' weight and does not reach the flow trees. Arm T retrains the as-at flow trees with sample
  weight 0.5^(age/2) on every row whose survivors include One Nation (One Nation pair rows), weight 1 elsewhere, as a
  new tag, written to a scratch copy of the inputs (never `output/`), screened with `AUSPOL_FLOW_MODEL_TAG=<new tag>`.

Decision: both are Pete's direction; reported as information with the same rule as the Senate arm (a screen within or
beyond 1 SE goes to him with the per-election split; neither refuses on its own).

## RESULT

### Flow-level secondary (`scripts/flow_carry_screen.R`, 31 elections with an earlier baseline, 1 Dec)

Change in bits per vote of each pair event's split, arm minus baseline, per-election mean (negative = better):

| Arm | Elections | Mean change (SE) | Better in |
|---|---|---|---|
| carry, pooled baseline ("1") | 31 | -0.00054 (0.00142) | 18 |
| carry, 2-year baseline ("2") | 31 | -0.00016 (0.00100) | 20 |
| carry "1" + Pete LNP\|ONP 0.65 (relative form, amendment 1) | 31 | -0.00035 (0.00140) | 18 |

All within 1 SE of zero. Time-forward error of the predicted shift (logit, precision-weighted RMS; lower is better):
pooled 0.253 with carry v 0.288 without; 2-year 0.253 v 0.265 (the recency baseline already absorbs most of what the
carry adds). By pair (mode "1", bits per vote over every election): One Nation pairs gain (ALP|ONP -0.0075,
GRN|ONP -0.019, LNP|ONP about -0.03), the major pairs are flat.

Coalition v One Nation history (shift against the pooled earlier baseline, logit, positive = toward the Coalition):
qld2024 -0.31 (83 seats), fed2025 -0.50 (131 seats), sa2026 +0.03 (47 seats); 18 elections in all carry a measured
LNP|ONP shift (2004-2026), 10 of them on 30+ seats. The carry weights rest on 108-147 earlier election x pair rows
(all pairs pooled), not on the LNP|ONP rows alone.

### Victoria 2026 after the fact (`scripts/flow_carry_vic2026.R`, polling-day night state `C:/night28/replay70/orig/`)

Final-two share of everyone else's preferences to the first-named, in the flows the forecast USED (seat-weighted
composite), against the count:

| Arm | Coalition v One Nation, to the Coalition | Ivanhoe others: Labor / Greens / Liberal | Williamstown |
|---|---|---|---|
| published (history only) | 51.3% | 21 / 26 / 53 | 21 / 31 / 48 |
| carry "1" | 46.6% | 19 / 28 / 52 | 19 / 33 / 48 |
| carry "2" | 51.3% | 19 / 29 / 52 | 18 / 34 / 48 |
| carry "1" + Pete 0.65 (level form) | 60.9% | 19 / 28 / 52 | 19 / 33 / 48 |
| **count** | **~80%** | **14 / 45 / 40** | **14 / 45 / 40** |

**CORRECTED (amendment 5):** the Coalition v One Nation column is my composite of every class's DIRECT split between the
two (classes weighted by first preferences), not the count's quantity, where most of those votes arrive inside Labor's
bundle; the first version of this note compared it with final-two history (62.7% / 65.9%) and called the gap 11-15
points, which mixes two quantities. Like for like (Labor excluded, two left): 56.4% used, 61.8% history (5 elections),
~80% at the count. The Ivanhoe / Williamstown columns are direct three-left splits of the minor classes and carry the
same caveat.

### Seat screens, AEF-7 (`quick_arm.R`, 1,000 sims, 7 elections, 681 seats)

Seat-winner log loss change, arm minus the shipped baseline (lower is better), SE clustered on election:

| Arm | Pooled change (SE) | Verdict (screen) | Worst election | Best election |
|---|---|---|---|---|
| carry "1" (pooled baseline) | +0.0018 (0.0011) | WORSE by >1 SE: stops, no all-elections run | vic2022 +0.0083 | wa2025 -0.0003 |
| carry "2" (2-year baseline) | -0.0007 (0.0009) | within 1 SE: goes to all elections | vic2022 +0.0035 | fed2022 -0.0032 |
| P: carry "1" + Pete 0.65 (level) | +0.0022 (0.0012) | WORSE by >1 SE | vic2022 +0.0081, sa2026 +0.0079 | qld2024 -0.0005 |

Per election (seat log loss change): carry "1" vic2022 +0.0083, qld2024 +0.0025, sa2026 +0.0019, fed2025 +0.0014,
nsw2023 +0.0003, fed2022 -0.0002, wa2025 -0.0003. Carry "2": vic2022 +0.0035, qld2024 +0.0007, sa2026 +0.0001,
nsw2023 -0.0001, wa2025 -0.0001, fed2025 -0.0023, fed2022 -0.0032. P: vic2022 +0.0081, sa2026 +0.0079, fed2025
+0.0025, nsw2023 +0.0003, fed2022 +0.0002, wa2025 -0.0002, qld2024 -0.0005.

Arm P carries the WHOLE mode-"1" carry on the other five pairs, which alone is +0.0018; its own Coalition v One Nation
effect is not separable from this run. Its sa2026 loss (+0.0079 against +0.0019 for the carry alone) is the level
move: sa2026's flows used were 49.5% and the level arm moved them to the combined 65%/history level.

### Carry "2" on every election (`quick_arm.R "AUSPOL_FLOW_CARRY=2" --pairs=all`, 1,000 sims, 35 elections, 2,931 seats)

Seat-winner log loss 0.2994 -> 0.2990, **change -0.0004 (SE 0.0010, clustered on election), within 1 SE**; 33 of 35
elections moved (2 byte-identical: no carry possible). Worse: wa2013 +0.0174, nt2020 +0.0150, wa2017 +0.0120, vic2014
+0.0071, nsw2015 +0.0056, vic2022 +0.0035 (and 10 more by under +0.0013). Better: nt2024 -0.0828 (25 seats), vic2018
-0.0104, nt2016 -0.0065, qld2015 -0.0034, fed2022 -0.0032, sa2014 -0.0024, fed2025 -0.0023, fed2010 -0.0020 (and 9 more).
Leave-one-election-out: without nt2024 the pooled change is about +0.0003 (sum of changes -1.17 over 2,931 seats; nt2024
alone -2.07), i.e. the whole gain is one 25-seat Northern Territory election.

**Against the decision rule:** clause 1 (better by more than 1 SE) FAILS; clause 2 (stays negative leaving out any one
election) FAILS (nt2024); clause 3 (no election worse by more than 0.010) FAILS (wa2013, nt2020, wa2017); clause 4
(flow-level secondary better) passes weakly (-0.00016, SE 0.00100). **Carry "2" does not ship.** Carry "1" stopped at
AEF-7 (worse by more than 1 SE) and does not ship. Arm P is not a valid test (amendment 5). `AUSPOL_FLOW_CARRY` stays "0".

Why, in one line: the shifts carry (time-forward error 0.253 v 0.288 for the pooled baseline), but the production flows
(per-seat trees, recency-weighted rates, One Nation calibration) already absorb most of what a recent shift says
(against the 2-year baseline the gain is 0.253 v 0.265), so adding the carry on top is mostly noise at seat level.

### Senate anchor (arm S, amendment 4)

vic2026 after the fact (polling-day state, `xgb_flow_conditional_override_for()` rerun with the switch; read only):
Labor-excluded Coalition v One Nation cell, median over 88 seats, **56.4% published -> 72.0% with the Senate anchor**
(Senate 74.5%, pulled a fifth of the way to the 61.8% history of 5 past elections). Seat-weighted composite of every
class's direct split 51.3% -> 58.4% (One Nation's small-right and other minor voters split 41.6% and 53.0% on the Senate
ballots). Count: about 80%.

Senate rates used, vic2026 (fed2025 Victorian ballots, Coalition ranked above One Nation among papers ranking either):
Labor 74.5% (663,077), Greens 84.6% (154,691), other 53.0% (193,872), small right 41.6% (206,867), independent 61.3%
(2,563). nsw2027 (fed2025 NSW): Labor 68.6%, Greens 81.9%, other 52.3%, small right 36.6%.
Fallback: targets on or before 2 July 2016 have no ballot-level Senate file before them (fed2016 is the first); they keep
the trees + calibration, and the run prints OFS1 saying so.

**Flow only, actual primaries** (`scripts/score_onp_flow_senate.R`, the metric the One Nation calibration shipped on:
each seat's ACTUAL primaries counted with the per-seat flows, Senate anchor off v on, calibration on in both; error of
One Nation's share of the final two, points, lower is better). 36 One Nation final counts in fed2019, fed2025, qld2020,
qld2024, sa2026, nsw2023; 28 scored (actual pair reproduced under both arms):

| Election, final two | Seats | Error off | Error on | Bias off | Bias on | Better |
|---|---|---|---|---|---|---|
| sa2026 Labor v One Nation | 23 | 3.99 | 3.79 | -1.18 | -1.61 | 14 of 23 |
| sa2026 Coalition v One Nation | 4 | 4.98 | 2.86 | -0.07 | -2.71 | 2 of 4 |
| qld2020 Labor v One Nation (Mirani) | 1 | 23.31 | 23.31 | | | |
| **pooled** | **28** | **4.82** | **4.35** | -1.81 | -2.54 | |

Change -0.47 points (SE 0.03 clustered on 2 elections, not meaningful; effectively an sa2026 measurement). Winners
reproduced from actual primaries 32 -> 34 of 36 (MacKillop now Coalition, as happened). With actual primaries,
Ngadjuri (One Nation 57.9 -> 57.5, actual 57.1) and Hammond (56.2 -> 55.9, actual 54.9) stay One Nation wins.

**AEF-7 seat screen of the FIXED arm** (`quick_arm.R "AUSPOL_ONP_FLOW_SENATE=1"`, 1,000 sims, 7 elections, 681 seats;
seat-winner log loss, lower is better): 0.2392 -> 0.2402, **change +0.0010 (SE 0.0013, clustered on election), within
1 SE.** Per election: sa2026 +0.0160 (47 seats), qld2024 +0.0009, nsw2023 +0.0002, wa2025 +0.0002, vic2022 +0.0000,
fed2022 -0.0005, fed2025 -0.0006.

The whole sa2026 loss is the four seats One Nation WON, chance given to the actual winner, baseline -> arm:
Ngadjuri 0.915 -> 0.494, Hammond 0.559 -> 0.343, MacKillop 0.356 -> 0.308, Narungga 0.310 -> 0.291. Labor seats are
untouched now (Hartley 0.790 -> 0.789, Morphett 0.804 -> 0.802; the defective first version had 0.683 and 0.718).
With ACTUAL primaries the same flows keep Ngadjuri and Hammond One Nation and fix MacKillop (flow-only table above),
so the seat-model loss comes from the forecast's PRIMARIES in those seats, which flows that under-sent preferences to
the Coalition were partly offsetting (the pattern of the refused 24 Nov One Nation-keys arms). Forecast v actual
primaries in the baseline run (points; gap = forecast - actual):

| Seat (One Nation won) | One Nation | Labor | Coalition | Independent |
|---|---|---|---|---|
| Ngadjuri | 35.6 v 34.9 (+0.7) | 21.7 v 29.5 (-7.8) | 25.8 v 25.3 (+0.5) | - |
| Hammond | 25.1 v 27.4 (-2.3) | 20.3 v 27.0 (-6.7) | 24.4 v 22.3 (+2.2) | 12.0 v 10.7 (+1.3) |
| MacKillop | 23.9 v 35.3 (-11.4) | 15.9 v 15.6 (+0.3) | 22.2 v 26.9 (-4.7) | 25.1 v 15.0 (+10.1) |
| Narungga | 28.8 v 37.5 (-8.8) | 16.8 v 15.6 (+1.2) | 10.7 v 22.4 (-11.7) | 27.3 v 17.0 (+10.3) |

Two different faults. In Ngadjuri and Hammond One Nation's primary is about right but LABOR is 7-8 points low, so the
forecast's final two is Coalition v One Nation where the real one was Labor v One Nation; the Senate flows (rightly)
let the Coalition beat One Nation in that wrong final two. In MacKillop and Narungga One Nation is 9-11 points low and
the independent 10 points high. The Senate flows are the better flows (flow-only table); the primaries are the next fix.

(This screen ran before the ACT/NT fix, which changes only the federal targets' rates. **Rerun after the fix**: 0.2392 ->
0.2402, change +0.0010 (SE 0.0013), within 1 SE; per election identical to 4 decimals except fed2022 -0.0005 and fed2025
-0.0007.)

### Recency arms (amendment 6), AEF-7, against the Senate-anchor baseline (`--base="AUSPOL_ONP_FLOW_SENATE=1"`)

Seat-winner log loss change, arm minus Senate baseline (lower is better), 7 elections, 681 seats, 1,000 sims:

| Arm | Pooled change (SE) | sa2026 (47 seats) | fed2025 (150) | Others | vic2026 Labor-excluded cell |
|---|---|---|---|---|---|
| N: decayed count in the calibration (`AUSPOL_ONP_FLOW_CAL_NEFF=1`) | +0.0006 (0.0005), worse by >1 SE | +0.0057 | +0.0014 | nsw2023 +0.0002, vic2022 +0.0001, wa2025 -0.0001, qld2024 -0.0001, fed2022 -0.0004 | 73.4% (Senate alone 72.0%) |
| T: flow trees, 2-year weights on One Nation rows (tag tf2o2) | -0.0004 (0.0005), within 1 SE | +0.0005 | -0.0024 | nsw2023 +0.0007, qld2024 +0.0005, vic2022 +0.0003, wa2025 -0.0001, fed2022 -0.0006 | 72.0% (alone, no Senate: 56.2%) |

(Arm T's first launch failed on six elections with a DLL load error from a concurrent package build in another session;
rerun in full, both arms on the scratch input copy `C:/Users/peteo/AppData/Local/Temp/fc-out`, baseline 0.2402 = the
Senate arm's own score, so the comparison is consistent.)

Recommendation for amendment 6: neither arm clears 1 SE. N is worse beyond 1 SE (again sa2026); T is within 1 SE in the
right direction (fed2025 carries it) and its flow-level RMSE is slightly worse. Both are Pete's direction and go to him
as information: on this evidence, keep N off; T is a candidate to rescreen on all elections, not to ship from AEF-7.

Arm N's effective count for Labor between the Coalition and One Nation falls from 5 elections to 1.95, so history's pull
on the Senate rate drops from w = 0.20 to 0.09; for the minor classes it falls from 16-18 to about 3.6. With the Senate
anchor on, decaying the count means trusting the Senate MORE and recent counts LESS, not the reverse. The loss is again
concentrated in sa2026. Arm T's flow trees alone: event RMSE (all flow keys, time-forward) +0.0005 on average against
tf2, better in 8 of 21 elections, sa2026 +0.0020.

Decision (amendment 4): Pete's call, it ships; the screen does not refuse it (7 past exact contests; the AEF-7 change is
within 1 SE and comes from 4 seats of one election). Switch left at "0" in `published_flags.R` for the parent to flip,
because the derived Senate files must first be available to the daily run (see the deployment note in the report).

AEF-7 seat screen of the FIRST (defective, amendment 5) arm, kept as the record only: +0.0035 (SE 0.0034); sa2026
+0.0359, fed2025 +0.0085, nsw2023 +0.0012, wa2025 +0.0008, vic2022 -0.0001, qld2024 -0.0006, fed2022 -0.0047.
