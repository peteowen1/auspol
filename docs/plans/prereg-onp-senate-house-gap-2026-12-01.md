# Pre-registration: Senate-to-House gap in the Coalition v One Nation split (`AUSPOL_ONP_FLOW_SENATE_GAP`)

Written 1 Dec 2026, committed BEFORE any score of the arm (flow-only, AEF-7 or Victoria after the fact).

## Rules this work must never break

1. Time-forward: the gap used for target T comes only from House counts of elections BEFORE T, each compared with the
   Senate file before THAT election. No target or later election, ever.
2. `AUSPOL_ONP_FLOW_SENATE_GAP=0` is byte-identical to the shipped model.
3. Never write under `output/`.

## Why

`AUSPOL_ONP_FLOW_SENATE=1` (shipped 1 Dec, `R/onp_flow_senate.R`) starts every Coalition v One Nation split from the
Senate ballots. In the 14 Victorian 2026 Coalition v One Nation seats the count sent everyone else's preferences about
81% to the Coalition, against about 71% implied by the same voters' Senate ballots (first-preference weighted). Pete:
"make the model better in general". The question: do House voters rank One Nation differently from their own Senate
ballots, by a stable, class-dependent amount we can estimate from past contests and apply from NSW 2027 on?

## What I have already seen (declared so it cannot be explained away later)

Before writing this I measured the raw gap (logit House share to the Coalition minus logit Senate share), from
`output/xgb-flows-v1-features.csv` (25 elections, built 15 Sep; it does NOT include vic2026) and the Senate four-order
files. Scratch scripts, not committed as results.

**Exclusion level, final two only (survivors exactly Coalition + One Nation):** 5 exclusions in 4 elections, all Labor
excluded. Gap +0.26 (fed2019), -0.44 (fed2025), -0.21 (qld2024), -0.47 (sa2026, 2 exclusions). Mean about -0.2, SE
about 0.17. House LOWER than Senate, the opposite of Victoria 2026.

**Exclusion level, more than two left** (301 cells; mostly Labor also surviving), vote-weighted gap against the
pairwise Senate rate the anchor applies: Greens -1.60 (12 elections), independents -0.65 (10), other -0.65 (12), small
right -0.55 (12). Against the Senate rate conditional on the same survivors (top-ranked of the survivors on the Senate
paper): -1.10, -0.38, -0.40, -0.44. So part of the multi-survivor gap is the anchor using a pairwise rate where the
House quantity is conditional on NOT going to Labor; all classes remain negative even like for like.

**Seat level, everyone-else composite** (the quantity seen in Victoria; House = share of non-Coalition, non-One-Nation
votes that ended with the Coalition, Senate = first-preference-weighted Senate pairwise rates):

| Election | Seats (Coalition v One Nation finals) | House | Senate-implied | Mean logit gap |
|---|---|---|---|---|
| fed2019 | 1 (Maranoa) | 57.5 | 65.0 | -0.31 |
| fed2025 | 1 (Maranoa) | 49.3 | 61.4 | -0.50 |
| qld2024 | 1 (Southern Downs) | 52.8 | 62.1 | -0.38 |
| sa2026 | 4 | 66.7 | 67.9 | -0.06 |
| vic2026 (count, after the fact; not in the fit) | 14 | 81.4 | 71.2 | **+0.59** |

So history and Victoria 2026 genuinely disagree (the instrument reproduces the brief's ~82% for Victoria). **Expected
direction, stated now: a time-forward gap for vic2026 is negative, so the switch will move the Victorian Labor-excluded
cell DOWN from 72.0%, away from the count (~80%).** This is the time-forward answer, not a bug.

## The arm

Gap measured where the anchor acts: for each earlier election e (with a Senate file before it), each excluded class
f, and each cell type t, the logit of the House share to the Coalition among votes reaching the Coalition or One
Nation, minus the logit of the Senate pairwise rate `senate_onp_rates(e)` for f. Types: `final2` (survivors exactly
Coalition + One Nation) and `multi` (anything else with both alive). One observation per (election, class, type),
pooled over that election's seats and survivor sets (vote-weighted within the election, equal weight across elections:
an election is one draw).

Fit, per type, partial pooling (CLAUDE.md): cell mean m_f = mean over elections; se_f = s / sqrt(n_f), s the pooled
within-cell standard deviation across elections (cells with 2+ elections; if none, s = 0.5 logit, stated as a prior);
type mean mu = precision-weighted mean of the m_f with weights 1/(se_f^2 + tau^2); tau^2 = max(0, variance of the m_f
minus mean se_f^2) (method of moments; 0 when there is one cell); shrunk g_f = mu + tau^2/(tau^2 + se_f^2) (m_f - mu). A
class with no observation takes mu. A type with no observation at all: no shift (0). Printed per class with SE, n
elections and the elections used (log code OSG*).

Applied in `onp_flow_cal_apply()`'s anchored step: r_base = plogis(qlogis(r_sen) + g_{f,t}), then the shipped history
pull r = r_base + w (r_hist - r_base) unchanged. Switch values: `0` off (byte-identical), `1` both types, `final2` and
`multi` one type each (so the two pools' effects are separable). Requires `AUSPOL_ONP_FLOW_SENATE=1`; any other
combination stops at startup.

## Measurement

1. **Primary (flow fix): flow-only One Nation final-two error**, `scripts/score_onp_senate_gap.R` (copied from
   `scripts/score_onp_flow_senate.R`): each seat's ACTUAL primaries counted with the per-seat flows, Senate anchor on
   in both arms, gap 0 v arm; |predicted One Nation share of the final two - actual|, points, lower is better, on seats
   whose actual final two was One Nation v Labor or the Coalition and reproduced under both arms. Change clustered on
   election. The scorer stops if the arm's OSG log line is missing (the flow override sits in a tryCatch). Pairs:
   fed2019, fed2022, fed2025, qld2020, qld2024, sa2026, nsw2019, nsw2023, wa2017, wa2021, wa2025, vic2018, vic2022.
2. **Guard: AEF-7 seat-winner log loss** (`quick_arm.R "AUSPOL_ONP_FLOW_SENATE_GAP=1"`, baseline = the published config,
   which has `AUSPOL_ONP_FLOW_SENATE=1`), not worse by more than 1 SE clustered on election; per election reported.
   `final2` and `multi` screened separately if time allows, one screen at a time.
3. **Victoria 2026 after the fact** (polling-day state `C:/night28/replay70/orig/`, copy of
   `scripts/night_side/what_swung/rerun_senate_flow.R`): the Labor-excluded Coalition v One Nation cell (72.0% with the
   Senate anchor; count about 80%) and the 14 Coalition v One Nation seats' mean Coalition share from our published
   primaries (about 54 with the anchor; count 60.6). Reported, not decisive: vic2026 is the case that prompted this.

**Noise in the primary, stated now:** the Senate-anchor scoring reproduced 28 One Nation finals, 27 of them in sa2026,
SE 0.03 on 2 clusters (meaningless). With the gap undefined for the earliest targets and so few One Nation finals
before 2026, **the flow-only metric probably cannot decide either way.** If fewer than 3 elections carry scored
seats, the primary is reported as information and the decision is the guard plus Pete's call.

## Decision rule (the standard rule, `docs/PRE-REGISTRATION-RULES.md`)

Ships only if: primary better by more than 1 SE (with 3+ elections scored); guard not worse by more than 1 SE; with
each election dropped in turn the primary stays better; no AEF-7 election worse by more than 2 SE of its own paired
seat differences. Otherwise it stays "0" and goes to Pete with the split.

**What would make an apparent win unacceptable, in advance:**
- the arm did not apply (no OSG line, or the gap table empty for a scored target): the run is void, not a result;
- the flow-only gain comes from a target whose gap rests on one earlier election in the type that moved its seats:
  reported as one election's evidence, not a general fix;
- a primary win carried by the `multi` pool while the AEF-7 guard is worse: the multi cells' gap is partly the
  pairwise-versus-conditional mismatch (above), and the right fix for that is a survivor-conditional Senate rate, not a
  fitted shift.

## Limits, stated now

- The `final2` pool is the quantity Victoria showed, and it rests on 5 exclusions in 4 elections (4 seats); it cannot
  confirm or refute the premise. Fallback if too thin to fit: one pooled gap with its SE, reported as such.
- vic2026's own House distribution of preferences is not in the flow feature file (built 15 Sep); for nsw2027 it is a
  past election and its 14 seats would outweigh all earlier history. To do: rebuild `xgb-flows-v1-features.csv` with
  vic2026 once the VEC distribution of preferences is published, then refit. Until then the seat-level composite gap
  with vic2026 included is reported from scratch.

## RESULT (1 Dec 2026, afternoon)

### Fitted gap (time-forward; the same table for vic2026 and nsw2027, since vic2026's House count is not in the flow file)

Logit shift added to the Senate rate (negative = the House sends LESS to the Coalition than the Senate ballots say),
partial-pooled within cell type; SE of the class mean, n elections. 12 earlier elections carry observations: fed2019,
fed2022, fed2025, nsw2019, nsw2023, qld2020, qld2024, sa2026, vic2022, wa2017, wa2021, wa2025 (52 class-election rows).

| Cell type | Excluded class | n elections | Raw mean | SE | Shrunk gap used | Coalition share at a Senate rate of 75% |
|---|---|---|---|---|---|---|
| final two | Labor | 4 (fed2019, fed2025, qld2024, sa2026) | -0.21 | 0.17 | **-0.21** | 71% |
| final two | any other class (type mean) | 4 | | 0.17 | -0.21 | 71% |
| more left | Greens | 12 | -1.35 | 0.15 | **-1.27** | 46% |
| more left | Labor | 2 | -0.84 | 0.36 | -0.74 | 59% |
| more left | other | 12 | -0.41 | 0.15 | -0.43 | 66% |
| more left | independent | 10 | -0.35 | 0.16 | -0.38 | 68% |
| more left | small right | 12 | -0.21 | 0.15 | -0.25 | 70% |
| more left | any other class (type mean) | 12 | | 0.21 | -0.62 | 63% |

Between-class sd tau = 0.42 in the multi pool, 0 in the final-two pool (one class). The final-two pool is the "too thin"
case: 5 exclusions, 4 seats, 4 elections; it cannot confirm or refute a gap of either sign at the size Victoria showed.

### Flow-only primary (`scripts/score_onp_senate_gap.R . <csv> 1`; actual primaries, Senate anchor on in both arms)

One Nation's share of the final two, absolute error in points, lower is better. 36 One Nation final counts in 6
elections; 28 scored (actual pair reproduced under both arms), in **2 elections**:

| Election, final two | Seats | Error gap off | Error gap on | Bias off | Bias on | Better / worse |
|---|---|---|---|---|---|---|
| sa2026 Labor v One Nation | 23 | 3.79 | 3.81 | -1.61 | -1.48 | 10 / 13 |
| sa2026 Coalition v One Nation | 4 | 2.86 | 2.94 | -2.71 | -2.37 | 2 / 2 |
| qld2020 Labor v One Nation (Mirani) | 1 | 23.31 | 23.26 | | | 1 / 0 |
| **pooled** | **28** | **4.35** | **4.38** | -2.54 | -2.39 | |

Change **+0.03 points (SE 0.01, clustered on 2 elections; not meaningful)**; without qld2020 +0.035 (27 seats). Winners
reproduced from actual primaries 34 of 36 in both arms. Fewer than 3 elections scored, so (as pre-registered) the
primary is information only.

### AEF-7 guard (`quick_arm.R`, 1,000 sims, 7 elections, 681 seats; baseline = published, Senate anchor on)

Seat-winner log loss, arm minus baseline, lower is better, SE clustered on election:

| Arm | Pooled change (SE) | sa2026 (47) | fed2025 (150) | nsw2023 (93) | vic2022 (88) | wa2025 (59) | fed2022 (151) | qld2024 (93) |
|---|---|---|---|---|---|---|---|---|
| `1` (both types) | -0.0001 (0.0004) | -0.0036 | -0.0007 | -0.0003 | +0.0001 | +0.0004 | +0.0005 | +0.0011 |
| `final2` | -0.0001 (0.0001) | -0.0012 | 0 | 0 | 0 | 0 | 0 | 0 |
| `multi` | -0.0000 (0.0003) | -0.0025 | -0.0007 | -0.0003 | +0.0001 | +0.0004 | +0.0005 | +0.0011 |

All within 1 SE. `final2` moves only sa2026 (the other six are byte-identical: no simulated count there reaches a
two-left Coalition v One Nation cell often enough to change a winner at 1,000 sims). sa2026 gains in both pools; the
sa2026 One Nation wins (Ngadjuri, Hammond) are where the Senate anchor lost, and a smaller Coalition share gives some back.

### Victoria 2026 after the fact (`scripts/night_side/what_swung/rerun_senate_gap.R 100000`; polling-day state)

| Arm | Labor-excluded cell (to the Coalition) | 14 seats: one count of published primaries, mean Coalition | 14 seats: simulated median Coalition TCP, mean | Mean Coalition win prob (won all 14) |
|---|---|---|---|---|
| Senate anchor alone (shipped) | 72.0% | 57.3 | 54.0 | 0.758 |
| gap `1` | 68.6% | 56.7 | 53.4 | 0.727 |
| gap `final2` | 68.6% | 57.0 | 53.7 | 0.747 |
| gap `multi` | 72.0% | 57.0 | 53.7 | 0.740 |
| **count** | **~80%** | | **60.6** | |

The shipped-arm row reproduces the brief (72.0%, ~54). As declared before scoring, every gap arm moves Victoria AWAY
from the count, by 0.3-0.6 points of Coalition share and 1-3 points of win probability.

### Decision

**Stays "0".** Primary: not assessable (2 elections), and +0.03 points where measured. Guard: within 1 SE for every
arm. Victoria: worse in every arm. No clause passes that would ship it; nothing refuses it either, it simply has no
measurable benefit, and the one large out-of-sample case points the other way.

What the measurement says about the premise: past House counts do NOT show House voters ranking One Nation lower
than their Senate ballots. In the four elections with a two-left Coalition v One Nation count before 2026 the House
sent 0.2 logit LESS to the Coalition than the Senate (seat-composite: -0.31, -0.50, -0.38, -0.06 by election), and
Victoria 2026 sent 0.59 MORE (14 seats). Either Victoria 2026 is new behaviour (One Nation's 2025-26 rise, Labor and
Liberal cards putting One Nation last) or a Victorian quirk; four thin earlier elections cannot tell which. Once the VEC
distribution of preferences for 2026 is in `xgb-flows-v1-features.csv`, the same fit (no code change) will weigh
vic2026's exclusions for nsw2027. Rerun this scorer then.

**CORRECTION (same afternoon, after review):** an earlier version of the line above said "at 14 seats against 4, the
final-two gap would likely turn positive". Wrong: the fit weights each ELECTION once, so vic2026 would be one draw of
five, not 14 seats against 4. On the seat-level composite (table above): without vic2026 the gap is -0.31 per election
(mean of -0.31, -0.50, -0.38, -0.06); with vic2026 it is **-0.13 weighting each election equally** and **+0.32 weighting
each seat equally** (21 seats). For the fit's own Labor final-two cell, vic2026's gap would be about +0.32 (Senate
74.5%, count about 80%), giving an election-weighted mean of about -0.11. The sign for nsw2027 therefore depends on the
unit (election or seat), which is a modelling call for Pete; the shipped fit counts elections.

Side finding for the multi-survivor cells: the anchor applies the PAIRWISE Senate rate where the House quantity is the
split among votes NOT going to a surviving Labor candidate. The survivor-conditional Senate rate (top-ranked survivor
on the Senate paper) is computable from the same four-order files and removes part of that gap (Greens -1.60 -> -1.10).
Not built; a candidate replacement for the `multi` pool rather than a fitted shift.

### Checks that the arms applied (after review)

- Every AEF-7 arm run printed its OSG1 gap table and the OFS1 Senate line in every election (7 OSG1 lines each, 8 in
  sa2026), no OSG9 and no flow fallback (XF4) line; the baseline runs printed none (quick_arm cache run.log files). So
  `final2` leaving six elections byte-identical is not a silent fallback: its fit there was non-zero (fed2022 +0.26 from
  fed2019 alone) and simply moved no simulated winner.
- Cell type: the fit reads it from the survivor string, the apply step from the cell's length. On real override cells
  they agree everywhere: vic2026 4,224, nsw2023 3,627, sa2026 2,162, fed2025 6,900 Coalition + One Nation cells, 0
  disagreements.
