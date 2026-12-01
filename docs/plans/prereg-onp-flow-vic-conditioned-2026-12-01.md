# Pre-registration: Victoria 2026 in the One Nation flow history, and a survivor-conditioned Senate rate

Status as at 1 Dec 2026: live (written and committed BEFORE any score of either arm).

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
