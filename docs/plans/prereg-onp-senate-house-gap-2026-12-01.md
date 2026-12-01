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
