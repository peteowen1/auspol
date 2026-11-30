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

## RESULT

(filled after the screens)
