# Pre-registration: Victoria 2026 in the One Nation flow history, and a survivor-conditioned Senate rate

Status as at 1 Dec 2026: done, awaiting Pete's calls (prereg committed BEFORE any score; results and decision at the end).

## Rules this work must never break

1. Time-forward: an election's rows reach a target only if its polling day is before the target's. vic2026's own
   count can never reach a vic2026 forecast or backtest.
2. Both new switches at "0" are byte-identical to the shipped model.
3. Never write under `output/`.

## Why

With the shipped Senate anchor (`AUSPOL_ONP_FLOW_SENATE=1`), Victoria 2026's 14 Coalition v One Nation seats sat at a
mean Coalition two-candidate share of 54.0 against a count of 60.6. Everyone else's preferences went about 81% to the
Coalition in the count against about 71% implied by the same voters' Senate ballots. Two general fixes so the next
election (NSW, 13 March 2027) starts closer to what Victoria showed:

- **Fix 1, `AUSPOL_ONP_FLOW_TCP_HIST`**: Victoria 2026 joins the One Nation flow history for later elections.
- **Fix 2, `AUSPOL_ONP_FLOW_SENATE_COND`**: where Labor or the Greens also survive beside the Coalition and One Nation,
  the anchor starts from the Senate rate conditioned on the same survivors, not the pairwise rate.

Pete's stated view (on record): One Nation preference flows to the Coalition are now high (he said 60-70%; the
Victorian count was about 80%), and recent elections (sa2026, vic2026) matter most.

## What I have already seen (declared so it cannot be explained away later)

- From the previous prereg (`prereg-onp-senate-house-gap-2026-12-01.md`): multi-survivor cells' Senate-to-House gap
  is less negative against the conditioned Senate rate (Greens -1.60 against the pairwise rate, -1.10 conditioned;
  independents -0.65 to -0.38; other -0.65 to -0.40; small right -0.55 to -0.44). The House sends LESS to the Coalition
  than the pairwise rate in those cells, and the conditioned rate is LOWER than the pairwise rate. **Expected direction,
  stated now: fix 2 lowers the Coalition's share in multi-survivor cells, so it moves Victoria's 14 seats AWAY from the
  count (60.6), and should lower the error on past multi-survivor steps.**
- Step counts (scratch count of `output/xgb-flows-v1-features.csv`, built 15 Sep): 2,270 steps in 806 seats have the
  Coalition and One Nation both alive with a third class excluded. Only 11 are Labor-excluded (6 of them final two:
  fed2016, fed2019, fed2025, qld2024 and two in sa2026). The hundreds are Greens, independent and other exclusions.
- Victoria 2026 composites (`scripts/build_tcp_composite_flows.R`, output below): 14 Coalition v One Nation seats, mean
  everyone-else share to the Coalition 81.1% against a Senate mix of 71.2% (mean logit shift +0.62); 5 Labor v One
  Nation seats, mean share to Labor 48.3% against a Senate mix of 49.8% (shift -0.12).

## Fix 1: what data exists for Victoria 2026, and what is missing

The VEC has NOT published district distributions of preferences (the source of every earlier Victorian row in the
flow file, `scripts/fetch_preferences_vic.R`). The 1 Dec 7:23am capture of the downloads page
(`external/reference/vec/2026/state-pages-dop/`) carries first preferences by voting centre for every district, and
"No downloads available yet" under every region's "Distributions of preferences". Three-candidate indicative counts
cover two seats (Ivanhoe, Williamstown), neither with One Nation.

What exists: first preferences by class (booth results, 88 districts, 3.29 million votes, snapshot 30 Nov 9:07pm) and
the two-candidate count (86 seats, VEC district pages, built 1 Dec 5:52pm), both copied into
`external/elections/vic2026-tcp-inputs/`. For a seat counted A v One Nation, the share of every other candidate's
votes that ended with A is measured; the split of that by excluded class is not. Built: per seat, one common logit
shift on the Senate class rates (fed2025, Victoria, share ranking A above One Nation) solved so the
first-preference-weighted rates reproduce the seat's count exactly; one row pair per class with `surv = "A+ONP"`
(`external/elections/tcp-composite-flows.csv`, 170 rows, 19 seats). They join the One Nation calibration's history
(and the Senate-to-House gap's) inside `onp_flow_cal()`, never the trees, and only for targets after vic2026. When the
VEC distributions are in the flow file, the composite rows are skipped (election already in the history).

Not done, and why: the flow feature file is not rebuilt. `scripts/fit_xgb_flows_v1.R` computes leave-one-election-out
rate features, so new rows would shift every earlier election's features, and the per-class split here is imputed,
not counted; it is not tree training data.

## Fix 2: the conditioned rate

`senate_cond_rates()`: among Senate papers of class f, those whose highest-ranked of {Coalition, One Nation, the
cell's surviving Labor and/or Greens} is the Coalition or One Nation; share with the Coalition above One Nation. Same
+0.5/+1 pseudo-count as the shipped rate; with no extra survivor it equals the shipped rate exactly (tested). The
four-order files rank only COAL, ALP, GRN and ONP, so a surviving independent or other cannot be conditioned on: such
cells take the conditioning on whatever Labor/Greens survivors they have (partial) or the pairwise rate (none), and
the log line OSC1 counts each. With the gap switch on, the gap is measured against the same conditioned rate.

## Measurement

**Fix 2, primary: step-level flow error** (`scripts/score_onp_senate_cond.R`). Every step in the flow file where the
Coalition and One Nation both survive and Labor and/or the Greens also survive (the cells the arm changes), in every
election with a ballot-level Senate file before it (fed2019 on). Predicted Coalition share of the Coalition + One
Nation part = r0 + E/(E+20) (r_hist - r0), time-forward history (half-life 2), r0 pairwise (base) or conditioned
(arm); error |predicted - actual| in points, weighted by the step's votes reaching the pair; per election, then the
mean over elections; change clustered on election.

**Fix 2, guard: AEF-7 seat-winner log loss** (`quick_arm.R "AUSPOL_ONP_FLOW_SENATE_COND=1"`, baseline the published
config), not worse by more than 1 SE clustered on election; per election reported.

**Fix 1: no backtest can score it.** Every AEF-7 and flow-scorer election is before vic2026, so a correct
time-forward arm reads exactly 0.0000 everywhere. That run (`quick_arm.R "AUSPOL_ONP_FLOW_TCP_HIST=1"`) and a Victoria
rerun identical to the shipped row are the leak proof, not evidence of benefit. Its forward payoff is reported as
nsw2027's starting Coalition v One Nation split by class, before and after (`scripts/onp_flow_start_nsw2027.R`).

**Victoria 2026 after the fact** (`scripts/night_side/what_swung/rerun_onp_cond.R 100000`; polling-day state, seed
42, 100,000 sims): the Labor-excluded cell, the Greens-excluded cell with Labor alive, and the 14 seats' mean
Coalition share against 60.6. Reported, not decisive.

**Also reported (coordinator, 1 Dec):** the step and seat counts per election, and whether pooling final-two and
multi-survivor steps on a conditioned Senate rate changes the Labor-excluded Senate-to-House gap estimate (Labor-only
against a cross-class pooled one; the latter borrows from other classes).

## Decision rules

**Fix 2** (the standard rule, `docs/PRE-REGISTRATION-RULES.md`): ships only if the primary is better by more than 1 SE
with 3+ elections scored; the guard is not worse by more than 1 SE; with each election dropped in turn the primary
stays better; no AEF-7 election worse by more than 2 SE of its own paired seat differences. Otherwise it stays "0" and
goes to Pete with the split.

**Fix 1**: no score can decide it. Recommended to ship if (a) the AEF-7 arm is exactly 0.0000 in every election,
(b) the Victoria composite arm equals the shipped arm exactly, (c) the tests pass, including the guard failing on the
target's own rows. Then it is Pete's call, with the size of the nsw2027 change stated plainly. Expected size, stated
now: small. The history pull is E/(E+20); one more election moves the start by a fraction of the history change.

**What would make an apparent win unacceptable, in advance:**
- an arm that did not apply (no OSC1 / OTC1 line where expected): void, not a result;
- a fix 2 primary win carried by one election (dropping it flips the sign): reported as that election's evidence;
- a fix 1 arm that moves ANY pre-vic2026 election: a leak, and the switch is not shippable until found.

## Limits, stated now

- Fix 1's per-class split is imputed; only each seat's composite is measured. The Labor-excluded row it adds for
  vic2026 is Labor's ultimate destination (including votes passed to Labor earlier), treated as a final-two exclusion.
- The two input files are different snapshots; shares link them. Two-candidate coverage against first preferences:
  Narracan 0.50, Melton 0.21, Lowan 1.37 (the booth file is short there); all others 0.75-1.02.
- The quick_arm cache key covers `external/reference/` but not `external/elections/`; a rebuilt composite file needs
  `--no-reuse` on any arm run with `AUSPOL_ONP_FLOW_TCP_HIST=1`.
- Fix 2 cannot condition on independents or others.

## Amendment 1 (1 Dec, evening, written BEFORE any score of it): the shipped anchor misses the shared flow tables

Found by the coordinator (and checked): `AUSPOL_ONP_FLOW_SENATE=1` moves only each seat's own override cells. In the 14
Victorian Coalition v One Nation seats, GRN|LNP+ONP, IND|LNP+ONP and OTH|LNP+ONP have no per-seat cell, so the
simulator falls back to the shared conditional table, the superset table or the pooled row, none anchored: the Greens
split stayed at 50.8% to the Coalition against a Senate rate of 84.6%. Only ALP|LNP+ONP moved (55.5 to 72.0).

New switch `AUSPOL_ONP_FLOW_SENATE_SHARED` (default "0", needs the anchor; `R/onp_flow_shared.R`): the same anchored
split (Senate rate, history pull, and the gap / conditioning switches when on) is applied to every
Coalition-and-One-Nation key of the shared conditional and superset tables; every such key in neither table (it would
fall to the pairwise or pooled row) gets that row, anchored, written into the superset table, which the simulator
treats as a fallback exactly like the pooled row (same smoothing and extra noise), so only the split moves. Applied
where the final simulation is called: `seat_state_sim()` (every harness) and `scripts/fit_seats_full.R`.

Expected direction, stated now: Victoria's 14 seats move TOWARD the count (the Senate rates for the Greens, 84.6%, and
Labor, 74.5%, sit far above the unanchored 50.8% and 55.5%). Measured like fix 2: AEF-7 guard (decides, with the same
rule), Victoria after the fact (reported). No step-level primary: the step scorer already scores the anchored split,
which is what this switch makes the simulator use. Decision: it repairs a shipped switch so that it does what Pete
chose; recommended to ship if the AEF-7 guard is not worse by more than 1 SE, then Pete's call.

## RESULT (1 Dec 2026, evening)

### Evidence count: steps where the Coalition and One Nation are both still in the count

Distribution-of-preferences steps (one excluded candidate's votes) with the Coalition (LNP or NAT) and One Nation both
alive and a third class excluded, from `output/xgb-flows-v1-features.csv` (built 15 Sep, no vic2026). "Multi, full" =
the other survivors are only Labor / Greens (the conditioned rate covers them fully); "partial" = also an independent
or other. Counts, not rates; more is more evidence.

| Election | Steps | Seats | Final-two steps | Multi, full | Multi, partial | Labor-excluded steps (of them final two) | Senate file before |
|---|---|---|---|---|---|---|---|
| fed2004 | 135 | 56 | 0 | 18 | 117 | 0 (0) | no |
| wa2005 | 47 | 29 | 0 | 7 | 40 | 0 (0) | no |
| fed2007 | 37 | 21 | 0 | 1 | 36 | 0 (0) | no |
| fed2010 | 15 | 8 | 0 | 2 | 13 | 0 (0) | no |
| fed2013 | 9 | 7 | 0 | 0 | 9 | 0 (0) | no |
| fed2016 | 52 | 15 | 1 | 23 | 28 | 1 (1) | no |
| wa2017 | 126 | 35 | 0 | 49 | 77 | 0 (0) | yes |
| nsw2019 | 43 | 12 | 0 | 12 | 31 | 0 (0) | yes |
| fed2019 | 159 | 58 | 1 | 74 | 84 | 1 (1) | yes |
| qld2020 | 241 | 87 | 0 | 90 | 151 | 0 (0) | yes |
| wa2021 | 118 | 38 | 0 | 11 | 107 | 0 (0) | yes |
| fed2022 | 352 | 120 | 0 | 85 | 267 | 0 (0) | yes |
| vic2022 | 15 | 3 | 0 | 3 | 12 | 0 (0) | yes |
| nsw2023 | 49 | 17 | 0 | 26 | 23 | 0 (0) | yes |
| qld2024 | 176 | 83 | 1 | 87 | 88 | 1 (1) | yes |
| wa2025 | 113 | 39 | 0 | 41 | 72 | 0 (0) | yes |
| fed2025 | 360 | 131 | 1 | 110 | 248 | 2 (1) | yes |
| sa2026 | 223 | 47 | 4 | 56 | 159 | 6 (2) | yes |
| **total** | **2,270** | **806** | **8** | | | **11 (6)** | 1,975 steps in 12 elections |

`Rscript scripts/score_onp_senate_cond.R` (SCS1 table)

Pete's instinct is right that there are hundreds of instances (2,270 steps in 806 seats), but almost all are Greens,
independent and other exclusions with Labor still alive: Labor is usually in the final two, so only 11 steps exclude
Labor while the Coalition and One Nation are both alive. The calibration's history rate (`onp_pair_rates()`) already
pools every survivor set; the previous prereg's "5 exclusions in 4 elections" was its final-two pool only.

### Fix 2: step-level flow error (primary)

Vote-weighted |predicted - actual| Coalition share of the votes reaching the Coalition or One Nation, points, lower is
better; steps where Labor and/or the Greens also survive (where the arm acts); time-forward history and Senate file;
change = conditioned minus pairwise. Bias = predicted minus actual (positive = too much to the Coalition).

| Election | Steps | Seats | Error, pairwise | Error, conditioned | Bias, pairwise | Bias, conditioned | Change |
|---|---|---|---|---|---|---|---|
| wa2017 | 126 | 35 | 14.76 | 14.54 | +5.19 | +2.29 | -0.21 |
| nsw2019 | 43 | 12 | 17.65 | 16.52 | +10.69 | +8.81 | -1.13 |
| fed2019 | 158 | 58 | 18.60 | 17.49 | +14.76 | +13.12 | -1.11 |
| qld2020 | 241 | 87 | 16.61 | 13.28 | +15.28 | +11.29 | -3.33 |
| wa2021 | 110 | 38 | 19.31 | 18.07 | +6.89 | +4.01 | -1.24 |
| fed2022 | 352 | 120 | 24.91 | 22.99 | +22.12 | +19.70 | -1.92 |
| vic2022 | 15 | 3 | 12.53 | 13.63 | -4.11 | -6.70 | +1.10 |
| nsw2023 | 49 | 17 | 17.66 | 14.93 | +13.95 | +9.71 | -2.73 |
| qld2024 | 175 | 83 | 13.44 | 12.24 | +6.00 | +3.53 | -1.20 |
| wa2025 | 113 | 39 | 11.11 | 10.95 | +1.29 | -2.11 | -0.17 |
| fed2025 | 358 | 131 | 14.32 | 12.46 | +12.14 | +8.98 | -1.86 |
| sa2026 | 190 | 47 | 15.77 | 12.14 | +14.27 | +8.83 | -3.64 |
| **mean of 12** | **1,930** | | **16.39** | **14.94** | | | **-1.45 (SE 0.39)** |

`Rscript scripts/score_onp_senate_cond.R` (SCS2-SCS4). 11 of 12 elections better; dropping each election in turn the
change stays between -1.25 and -1.69. All steps with both alive (final two included, unchanged by construction): -1.34
(SE 0.35).

The remaining bias is large: in multi-survivor cells the House gives the Coalition 2-20 points LESS than even the
conditioned Senate rate. Conditioning removes about a quarter of it.

### Fix 2: AEF-7 guard

Seat-winner log loss, arm minus baseline (published config), lower is better, SE clustered on election; 1,000 sims,
681 seats (seats per election in brackets):

| Pooled change (SE) | sa2026 (47) | fed2025 (150) | nsw2023 (93) | vic2022 (88) | wa2025 (59) | fed2022 (151) | qld2024 (93) |
|---|---|---|---|---|---|---|---|
| -0.0001 (0.0002) | -0.0022 | -0.0004 | -0.0001 | 0.0000 | +0.0001 | +0.0003 | +0.0005 |

`Rscript scripts/quick_arm.R "AUSPOL_ONP_FLOW_SENATE_COND=1"` (Q3). Arm applied in all 7 (OSC1 in every arm run.log,
e.g. fed2025: 150 final-two splits, 1,050 fully conditioned, 4,950 partly). Share predictions unchanged (flows only).
quick_arm does not print per-election paired SEs, so the "no election worse by 2 SE" clause is NOT CHECKED; the
largest worsening, qld2024 +0.0005 on 93 seats, is the size of the noise in every other flow arm screened today.

### Fix 1: leak proof

`Rscript scripts/quick_arm.R "AUSPOL_ONP_FLOW_TCP_HIST=1"`: byte-identical to baseline in 7 of 7 elections (every cell
share and every win probability), change +0.0000 (SE 0.0000); every arm run printed "OTC1 <election>: two-candidate
composite history: no earlier election to add". Unit tests: vic2026 as target cannot see its own or nsw2027's rows;
`assert_hist_before()` stops on the target's rows.

### Fix 1: what it does for NSW 2027

Coalition share of the Coalition + One Nation part, percent, at the start of a final-two cell, by excluded class.
Senate = NSW Senate 2025 pairwise; hist = House history rate (half-life 2 years), E = elections measuring it; start =
Senate + E/(E+20) (hist - Senate). "neff" = elections counted at their recency weight (`AUSPOL_ONP_FLOW_CAL_NEFF=1`,
closer to Pete's view that recent elections matter most; not shipped).

| Excluded | Senate | Senate, Labor alive | Hist before (E) | Hist after (E) | Start before | Start after | Start before, neff | Start after, neff |
|---|---|---|---|---|---|---|---|---|
| Labor | 68.6 | - | 61.8 (5) | 69.4 (6) | 67.3 | 68.8 | 68.1 | 68.7 |
| Greens | 81.9 | 73.2 | 56.9 (16) | 64.1 (17) | 70.8 | 73.7 | 78.4 | 78.8 |
| Independent | 35.8 | 29.8 | 52.3 (17) | 57.9 (18) | 43.4 | 46.3 | 38.1 | 39.6 |
| Other | 52.3 | 46.5 | 39.5 (16) | 39.5 (16) | 46.6 | 46.6 | 50.5 | 50.5 |
| Small right | 36.6 | 33.8 | 40.9 (18) | 40.9 (18) | 38.6 | 38.6 | 37.2 | 37.2 |

`Rscript scripts/onp_flow_start_nsw2027.R` (after amendment 2: one class per seat). The payoff is small, as stated in advance: NSW's Labor-excluded start
moves 67.3 to 68.8, inside Pete's 60-70 and well short of Victoria's ~80 (NSW's own Senate rate, 68.6, sits below
Victoria's 74.5). The history pull E/(E+20) caps what one election can do.

### Labor-excluded Senate-to-House gap under each pooling (coordinator's question)

Logit gap, House share to the Coalition minus Senate; mean over elections (SE, n elections). Negative = the House
gives the Coalition less than the Senate ballots say.

| Pooling | nsw2027 (same for vic2026), without vic2026 | nsw2027 with vic2026 composites |
|---|---|---|
| Labor-excluded, final two only, pairwise (the shipped gap fit's cell) | -0.21 (0.17, 4) | -0.05 (0.21, 5) |
| Labor-excluded, final two + multi, pairwise | -0.28 (0.20, 4) | -0.10 (0.24, 5) |
| Labor-excluded, final two + multi, conditioned | -0.28 (0.20, 4) | -0.10 (0.24, 5) |
| every class, final two + multi, conditioned (borrows from other classes) | -0.31 (0.11, 12) | -0.24 (0.12, 13) |
| every class, final two only, pairwise | -0.21 (0.17, 4) | -0.05 (0.21, 5) |

`Rscript scripts/score_onp_senate_cond.R` (SCS5). Pooling final-two and multi-survivor Labor steps moves the
Labor-excluded estimate only a little (-0.21 to -0.28), and conditioning does not move it at all: the multi-survivor
Labor steps all have an independent as the other survivor, which the Senate files cannot rank. Pooling across classes
tightens the SE (0.17 to 0.11) by borrowing the Greens' and others' gaps and keeps the sign negative. Adding Victoria
pulls every estimate toward zero; none turns positive.

## Amendment 2 (1 Dec, evening, AFTER seeing the nsw2027 numbers; a visible change, original text above left as written)

Review of the first build: each composite row is a class's ULTIMATE destination. For the class excluded last into the
final two that is the House quantity of a real final-two exclusion; for the Greens, independents and others excluded
earlier it is mostly Labor's split passed on, not their own direct split between the Coalition and One Nation, which
is what the history pull feeds in multi-survivor cells. The first build wrote every class (170 rows) and lifted the
Greens', independents' and others' history by 5-7 points for nsw2027, in cells where the step score shows the House
already gives the Coalition too much. `scripts/build_tcp_composite_flows.R` now writes one class per seat, the
largest remaining one (excluded last): Labor in 8 of the 14 Coalition v One Nation seats, the Greens in 4
(Eildon, Gippsland East, Mildura, Narracan), an independent in 2 (Ovens Valley, Shepparton), and the Coalition in all
5 Labor v One Nation seats; 38 rows, 19 seats (TCB3 in the build log). Every class still enters the shift solve. The leak-proof screen above ran on the first build; the reader is
unchanged, so it still holds (it never reaches an earlier election either way). Not done: a dry run of the
imputation on sa2026, where real per-class splits exist.

The composites also move the Labor v One Nation calibration for later targets (the Coalition rows of the 5 Labor v One
Nation seats; mean share to Labor 48.3% against a Senate mix of 49.8%).

### Victoria 2026 after the fact (all switches; reported, not decisive)

Polling-day state (`C:/night28/replay70/orig/`), 100,000 sims, seed 42, gap "0". Labor-excluded / Greens-excluded =
the per-seat cells ALP|LNP+ONP and GRN|ALP+LNP+ONP (Coalition share of Coalition + One Nation, median over 88 seats);
GRN|LNP+ONP = the cell the 14 seats fall back to (no per-seat cell); 14 seats = mean simulated median Coalition
two-candidate share in the Coalition v One Nation pairing (count 60.5, frozen 1 Dec 5:52pm copy; higher is closer);
win prob = mean Coalition win probability over the 14 (the Coalition won all 14; higher is better).

| Arm (COND:TCP:SHARED) | Labor-excluded | Greens-excluded, Labor alive | GRN\|LNP+ONP (fallback) | 14 seats, mean Coalition | Win prob |
|---|---|---|---|---|---|
| shipped (0:0:0) | 72.0% | 72.3% | 50.8% (superset) | 54.0 | 0.758 |
| shared tables anchored (0:0:1) | 72.0% | 72.3% | 72.3% | **55.7** | **0.852** |
| conditioned rate (1:0:0) | 72.0% | 65.6% | 50.8% | 53.8 | 0.748 |
| conditioned + shared (1:0:1) | 72.0% | 65.6% | 72.3% | 55.5 | 0.840 |
| composites (0:1:0) | identical to shipped (RC4: TRUE) | | | | |
| all three (1:1:1) | identical to 1:0:1 (RC4: TRUE) | | | | |
| **count** | ~80% | | | **60.5** | won 14 |

`Rscript scripts/night_side/what_swung/rerun_onp_cond.R 100000 "0:0:0,0:0:1,1:0:0,1:0:1,0:1:0,1:1:1"` (RC1, RC4,
RC5). The shipped row reproduces the earlier 72.0% / 54.0 / 0.758, so the `onp_flow_cal()` refactor changed nothing
there. The shared-table fix moved 37 of 78 conditional cells and 128 of 489 superset cells and wrote 14 fallback rows
(OSH2); ALP|GRN+LNP+ONP, which had no cell anywhere (pooled row, 80.4% to the Coalition), now takes the anchored 72.0%.
Re-anchoring the per-seat overrides after the how-to-vote step changed nothing in Victoria beyond rounding (OSH3: every
seat had its own overrides, so no unanchored table copies). As declared, conditioning moves Victoria AWAY from the
count (0.2 points); the shared fix moves it TOWARD (1.7 points), and still leaves the 14 seats about 5 points short.

### Amendment 1 (shared tables): AEF-7 guard, and the per-election clause for both arms

Seat-winner log loss, arm minus baseline (published config), lower is better; paired SE over the election's seats
(t = change / SE; the rule refuses an election worse by more than 2 SE). 1,000 sims.

| Election (seats) | Shared tables: change (paired SE) | Conditioned rate: change (paired SE) |
|---|---|---|
| sa2026 (47) | +0.0079 (0.0098) | -0.0022 (0.0026) |
| fed2025 (150) | -0.0003 (0.0004) | -0.0004 (0.0003) |
| fed2022 (151) | +0.0002 (0.0001) | +0.0003 (0.0002) |
| qld2024 (93) | -0.0001 (0.0001) | +0.0005 (0.0005) |
| vic2022 (88) | -0.0001 (0.0001) | 0.0000 (0.0000) |
| nsw2023 (93) | 0.0000 (0.0000) | -0.0001 (0.0002) |
| wa2025 (59) | 0.0000 (byte-identical) | +0.0001 (0.0002) |
| **pooled, SE clustered on election** | **+0.0005 (0.0006)** | **-0.0001 (0.0002)** |

Shared: `AUSPOL_QUICK_DIR=$TEMP/auspol-quickarm-onpcond Rscript scripts/quick_arm.R "AUSPOL_ONP_FLOW_SENATE_SHARED=1" --slots=1`
(Q3); paired SEs from the cached allprobs files (scratch `paired_ll.R <quick dir> a1b4e23b4125 b3645fad12c0`;
conditioned: `<default quick dir> 32f617de2aee 2de68c5a8d21`). Largest |t|: shared fed2022 1.7, conditioned fed2025
-1.8; no election worse by 2 SE in either arm.

The shared-table arm's sa2026 loss is almost all MacKillop (One Nation won; winner probability 0.31 -> 0.21) and
Hammond (0.34 -> 0.30), against Flinders (Coalition-held, 0.69 -> 0.82): anchoring the fallback cells gives the
Coalition more of everyone else's preferences, which is right for Victoria 2026 and costs the seats One Nation won in
South Australia. Off-switch identity: every baseline sa2026 `allprobs.csv` since 9:45am today has the same md5
(e77f068402), including the ones run on this code, so the refactor and hooks change nothing when off.

### Amendment 3 (1 Dec, evening, after the shared-table screen): Liberals and Nationals anchored jointly on the shared path

Checking why re-anchoring moved 135 of 151 fed2022 seats' overrides (OFS3) found a defect in the SHIPPED anchor: with
both the Liberals and Nationals alive, `onp_flow_cal_apply()` sets the Liberal:One Nation split, then the
National:One Nation split, and the second undoes the first's ratio (a 0.30 / 0.30 / 0.40 cell at a 75% rate becomes
0.525 / 0.356 / 0.119: the Liberals end at 82% against One Nation, not 75%), and every re-application drifts further.
Fixed on the shared path only (`joint_coal = TRUE`): the Coalition's combined share against One Nation is set once and
the Liberal:National ratio kept, which is idempotent (tested). The shipped per-seat path is unchanged; recommendation:
make the joint version the only one when the shared switch ships. Victoria is unaffected (the Nationals are counted
as LNP there). The shared-table screen above was rerun on the fixed code: see the next table.

Rerun of the shared-table screen on the joint-Coalition code (`AUSPOL_QUICK_DIR=$TEMP/auspol-quickarm-onpcond Rscript
scripts/quick_arm.R "AUSPOL_ONP_FLOW_SENATE_SHARED=1"`, baseline ac51302a02d7, arm 2a93c9920d82): identical to the
table above to four decimals (pooled +0.0005, SE 0.0006; sa2026 +0.0079, paired SE 0.0098). NOT TRACED: re-anchoring
the per-seat overrides still changes 135 of 151 fed2022 and 123 of 150 fed2025 seats beyond rounding (OSH3; 0 in every
state election), so something in the federal harness leaves per-seat Coalition v One Nation cells unanchored after
`onp_flow_cal()`; it is not the how-to-vote copy (every federal seat has its own override, XF9). It may be the
Liberal/National order (OSH3 compares the one-pair-at-a-time cells with the joint result, which that cause would also
show); not separated. Its effect is inside the federal rows of the table above. Also NOT MEASURED: whether the anchored
split is closer to the counts than the shared-table cells it overwrites (37 of 78 conditional cells in Victoria). The
step score shows the anchored split gives the Coalition 2-22 points too much in multi-survivor steps, so in such cells
the switch may make the flows worse; sa2026's loss is consistent with that.

Shared + conditioned together (`quick_arm.R "AUSPOL_ONP_FLOW_SENATE_SHARED=1 AUSPOL_ONP_FLOW_SENATE_COND=1"`, before
the joint fix; Victoria and the state elections are unaffected by it): pooled +0.0003 (SE 0.0004); sa2026 +0.0049
(paired SE 0.0088), fed2025 -0.0008 (0.0003), fed2022 +0.0003 (0.0002), qld2024 +0.0004 (0.0005), others within
0.0001. No election worse by 2 SE.

## DECISION (1 Dec, evening; all three stay "0" until Pete calls them)

| Switch | Pre-registered rule | Result | Recommendation |
|---|---|---|---|
| `AUSPOL_ONP_FLOW_SENATE_COND` | primary better by > 1 SE (3+ elections), guard not worse by > 1 SE, drop-one stays better, no election worse by 2 SE | primary -1.45 points (SE 0.39, 12 elections, 11 better); guard -0.0001 (SE 0.0002); drop-one -1.25 to -1.69; worst election t +1.6 | **PASSES. Ship.** It moves Victoria 0.2 points further from the count, as declared. |
| `AUSPOL_ONP_FLOW_SENATE_SHARED` | guard not worse by > 1 SE (amendment 1) | +0.0005 (SE 0.0006); no election worse by 2 SE; sa2026 +0.0079 (One Nation winners MacKillop, Hammond); Victoria 54.0 -> 55.7, win prob 0.758 -> 0.852 | **PASSES the rule; Pete's call.** It makes the shipped switch do what he chose, at a small, not significant cost on AEF-7 carried by South Australia's One Nation wins. The federal re-anchoring effect is not traced. |
| `AUSPOL_ONP_FLOW_TCP_HIST` | leak proof exact, tests pass | AEF-7 byte-identical 7 of 7; Victoria arms identical (RC4); guard tests fail on the target's own rows | **Pete's call, small payoff:** nsw2027 final-two starts: Labor-excluded 67.3 -> 68.8, Greens-excluded 70.8 -> 73.7 (Greens history 56.9 -> 64.1), independent-excluded 43.4 -> 46.3 (history 52.3 -> 57.9), others unchanged. The Greens and independent moves rest on 4 and 2 seats where that class ran third on first preferences (booth file; not checked against the VEC pages) and on an imputed split. Retire once the VEC distributions are in the flow file. |
