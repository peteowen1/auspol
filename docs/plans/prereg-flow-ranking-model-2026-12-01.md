# Pre-registration: one ranking model for preference flows (`AUSPOL_FLOW_RANKING`)

Status as at 1 Dec 2026: live (written and committed BEFORE any score of the new model).

## Rules this work must never break

1. Time-forward: an exclusion or a Senate ballot file reaches a target election only if its polling day is before the
   target's. The fitter stops if handed anything else, and a test proves it.
2. `AUSPOL_FLOW_RANKING` at "0" is byte-identical to the shipped model.
3. Never write under `output/`. Victoria 2026's counts are never fitted for a vic2026 forecast.

## What Pete asked for (1 Dec 2026, about 6:30pm)

Replace the preference-flow fallback chain (exact cell, then superset, then pairwise, then pooled) with ONE fitted
model of each party's voters' full ranking of the candidates, so that every exclusion at every stage, and the Senate
ballot orders, are evidence about the same rankings. "Let's test this."

## What I have already seen (declared)

- `python -I scripts/flow_baseline_blend.py`, rerun unchanged today: 10,997 exclusion events in 32 elections, of which
  9,501 (35,304,969 votes) sit in the 29 target elections wa2005 to sa2026. Incumbent 1.2475 bits per vote; the 30 Nov
  fitted-weights arms 1.2403 (rescale only) and 1.2412 (everything fitted), each -0.005 against the incumbent with SE
  0.0014 over 29 elections. So the paired per-election SE is about 0.0014 bits, and the smallest effect this test can
  see reliably is about 0.004 bits.
- From the 30 Nov plan: iteration and rescaling score the same on average; shrinkage instead of the 3-event cliff, a
  4-year half-life, same place x3 and votes^0.5 are what helped.
- The previous agent's Senate-to-House gaps (Greens about -1.35 logit when more candidates remain) and Pete's four
  Victorian figures below. Nothing else: no score of any ranking model exists yet.
- Slice sizes, counted without scoring (scratch count over the same event build):

| Slice (29 targets) | Events | Votes | Elections |
|---|---|---|---|
| All | 9,501 | 35,304,969 | 29 |
| One Nation excluded | 791 | 4,368,364 | 17 |
| One Nation among the survivors (not the excluded) | 2,220 | 5,060,425 | 17 |
| Coalition and One Nation both alive, a third class excluded | 2,135 | 4,799,747 | 17 |
| Labor, Greens or Coalition excluded, One Nation alive | 378 | 1,645,687 | 15 |
| Labor excluded, One Nation alive | 12 | 106,865 | 5 |
| No earlier event of the exact cell | 124 | 434,206 | 25 |
| Under 3 earlier events (where the incumbent uses its fallback) | 282 | 806,482 | 28 |
| Under 10 earlier events | 665 | 1,752,351 | 29 |

Counts are events and votes (bigger means more evidence); they are not scores.

The fallback chain itself covers 2.3% of the votes. A model that only fixed the fallback, by as much as 0.05 bits
there, would move the overall figure by about 0.001, under the 0.004 this test can see. So the overall figure will be
moved mostly by weighting and shrinkage, not by the ranking structure; the slices are where the ranking structure
shows. **The Labor-excluded One Nation slice (12 events, 5 elections) cannot decide anything and is reported only.**

## The model

Classes: ALP, LNP, GRN, ONP, IND, OTH, OTH_RIGHT (the transfer files' classes; NAT is read as LNP).

For each excluded class X, its voters are a MIXTURE of G latent groups. Group g has a share pi_g and a worth for every
class, theta_g[k] = mu[k] + delta_g[k]. A voter in group g, choosing among the survivors S, picks k with probability
exp(theta_g[k]) / sum over S (Plackett-Luce). The predicted split of X's votes over S is the pi-weighted sum of the
groups' splits. With G = 1 this is "drop and rescale" (the independence assumption). With G over 1 the split between B
and C depends on whether A is still there, because the groups that would have chosen A differ from the rest.

Evidence, all in one likelihood per excluded class:

- **Every exclusion of X at every stage**: the observed split over its survivors, weight
  votes^0.5 x 0.5^(age / 4 years) x 3 if the same jurisdiction x s if four or more survivors (s = stage weight).
- **Senate ballots** (`external/reference/upper-house/derived/senate-four-order-*.csv`, fed2016 to fed2025, by state):
  for ballots whose first preference is class X, the order in which they rank Labor, the Coalition, the Greens and One
  Nation (their own party removed; unranked parties are treated as not observed). Each ranking is a chain of choices
  under the same groups, so the joint orders identify the groups. Each (Senate election, state) block has weight
  lambda x ballots^0.5 x the same recency and same-place factors (same place = the target's state; every state for a
  federal target). The Senate worths carry an offset gamma[k] per class, fitted with the House data and shrunk to 0,
  because Senate papers describe first-preference voters and a House pile also holds inherited ballots.
- **Shrinkage, no cliffs**: delta toward 0 (prior sd 0.5: thin evidence falls back to G = 1), mu toward a pooled
  all-classes vector plus an own-class term (sd 1), gamma toward 0 (sd 0.5), mixing logits toward equal (sd 1.5).
  Fixed in advance, listed in `docs/CONSTANTS.md` if the switch is wired.
- **Thick cells keep their own count**: final split = w x direct cell + (1 - w) x model, w = n / (n + k), n = earlier
  events of the exact cell, direct cell weighted like the evidence above. k = infinity is the model alone.

Fitting is deterministic (fixed start, L-BFGS). Every cell, seen or not, has a prediction.

**Known limits, stated now.** (1) The pile X holds at exclusion includes ballots inherited from earlier exclusions;
the model treats the pile as X's own voters, as the incumbent does. (2) Candidate-level effects (how-to-vote cards,
personal votes, seat primaries) are not in it; the production flow trees have them. (3) Exhausted ballots are left out
of the score, as in the 30 Nov framework.

## Arms (fixed before scoring)

Eleven model settings, each fitted time-forward for each of the 29 targets:

| Setting | Groups G | Senate weight lambda | Stage weight s |
|---|---|---|---|
| c01, c02 | 1 | 0 | 1, 0.5 |
| c03, c04 | 1 | 1 | 1, 0.5 |
| c05, c06 | 2 | 0 | 1, 0.5 |
| c07, c08 | 2 | 1 | 1, 0.5 |
| c09, c10 | 2 | 4 | 1, 0.5 |
| c11 | 3 | 1 | 1 |

Scored arms. "Nested" means: for target E, the setting (one for the whole model) and then k per cell type (survivors
2 / 3 / 4+ crossed with major / minor excluded class, as on 30 Nov; k from 0.5, 1, 2, 4, 8, 16, 32, infinity) with the
lowest summed cross-entropy over EARLIER targets only. First target, or a cell type with no earlier score: c07, k = 4.

| Arm | What it is |
|---|---|
| INC | The script's incumbent: direct cell if 3+ events, else rescale, else pooled; votes-weighted, all elections equal. An approximation of the cell table, NOT the production trees + One Nation calibration + Senate anchor. |
| W30 | 30 Nov reference inside the new scorer: weights fixed at votes^0.5, 4 years, x3; direct cell shrunk (k nested) toward rescale, else pooled. |
| PL1 | Settings c01, c02 (one group, House only), nested, direct cell shrunk toward the model. The anchor: it should land near W30. |
| MIXH | c05, c06 (two groups, House only), nested. |
| **RANK (primary)** | c07 to c11 (groups + Senate), nested. |
| RANK-alone | The same nested setting with k = infinity (the model with no direct cell). Reported. |

## Metric

Vote-weighted cross-entropy of where the excluded votes went (bits per vote, lower is better), the 30 Nov framework's
`score()` unchanged (floor 0.001, exhausted left out), same events, same targets. Change against INC = mean over
elections of each election's vote-weighted difference, SE across elections (the independent unit).

Slices, each scored the same way over the elections that have such events: One Nation excluded; One Nation among the
survivors; Coalition and One Nation both alive with a third class excluded (also as the two-way split between them);
Labor / Greens / Coalition excluded with One Nation alive; no earlier event of the exact cell; under 3; under 10.

## Decision rule

1. **Primary**: RANK better than INC on all events by more than 1 SE.
2. **Not one election's quirk**: still better by more than 1 SE with each election dropped in turn. Each election's
   share of the gain is reported, not a refusal.
3. **One Nation guard**: RANK not worse than INC by more than 1 SE on "One Nation excluded", nor on "One Nation among
   the survivors".
4. **No election materially worse**: no election worse by more than 2 SE of its own paired seat differences.
5. **Worth wiring**: RANK not worse than W30 by more than 1 SE.

All five pass: wire the switch (below) and screen on AEF-7. Any fails: stop at the flow-level table and report.

**Dry run of the rule on known cases**: the 30 Nov script's own output is the case with a known answer. Its fitted arm
reads -0.0051 (SE 0.0014), better in 21 of 29: clause 1 says pass, as it should. The incumbent against itself is 0:
clause 1 says no pass.

## What would make an apparent win unacceptable

- **The win is the weights, not the ranking model.** RANK against W30 and against PL1 is reported beside the headline.
  If RANK is not better than both by more than 1 SE, the report to Pete says in those words that the groups and the
  Senate ballots add nothing measurable at flow level, even if clauses 1 to 5 pass.
- **PL1 far from W30** (worse by more than 2 SE): a plain one-group model is rescaling with the same weights, so that
  gap means a bug. Fix it before reading any other number.
- **A One Nation slice worse by more than 1 SE** (clause 3), whatever the overall figure says.
- **Refits not byte-identical**, or the leak test (target-and-later rows poisoned, predictions must not move) failing.
- **What the rule cannot see**: production flows are the trees with the calibration and the Senate anchor on top, not
  INC; a flow-level win over INC does not say the forecast improves. Only the seat screen says that.

## Victoria 2026 (reported, never fitted, no design change after seeing it)

Pete's figures from booth counts: Labor voters put the Coalition over One Nation about 83% (model then 55%); Greens
about 100% (51%); Coalition voters put Labor over One Nation 12% (27%); One Nation voters put Labor over the Coalition
0 to 3% (27%). The model fitted on everything before 28 Nov 2026 is printed for the same four cells, each setting. It
is one election and four numbers: it decides nothing, and nothing in the model is changed after reading it.

## If it passes: the switch and the seat screen

`AUSPOL_FLOW_RANKING` (default "0", in `scripts/published_flags.R` and `docs/CONSTANTS.md`), applied in
`seat_state_sim()` so all harnesses and `fit_seats_full.R` share one code path, fitted on the fly from tracked inputs
(no file under `output/`). Two arms, each prints how many cells it filled or replaced:

- **"fill"**: the model replaces only the lookup-table fallback (cells the per-seat trees do not emit: the shared
  conditional table, superset, pairwise and pooled rows). Trees, how-to-vote override, One Nation calibration and Senate
  anchor untouched, so no tree retraining is needed.
- **"all"**: the model's cells replace the trees' per-seat cells too; the how-to-vote override stays. The One Nation
  calibration and Senate anchor run inside the tree function and so do not act (the model has the Senate ballots in it).

Screen: `scripts/quick_arm.R` on AEF-7 (seat log loss, SE clustered on election). Better by more than 1 SE with no
election worse by more than 2 SE of its own: recommend the all-22 deciding run. Within 1 SE: report to Pete with the
flow-level table. Worse by more than 1 SE: stop. Retraining the trees on the model's rates as a feature is a third arm,
not run in this session unless both arms above are within 1 SE and time allows.

---

# RESULT 1: flow level (1 Dec 2026, about 7pm; everything above this line is unedited)

Built: `R/flow_ranking.R` (the model), `scripts/fit_flow_ranking.R` (time-forward fits, 5 minutes for 11 settings x 29
targets), `scripts/flow_ranking_score.py` (the 30 Nov framework's events, targets and `score()`; its incumbent reproduces
1.2475 exactly). Tests: `tests/testthat/test-flow-ranking.R`.

## All events

Vote-weighted cross-entropy of where excluded votes went, bits per vote, LOWER is better. 9,501 exclusion events,
35,304,969 votes, 29 target elections wa2005 to sa2026, each predicted from earlier elections only. "Change" = mean over
the 29 elections of each election's vote-weighted difference against the incumbent (negative = better), SE across
elections.

| Arm | Bits per vote | Change v incumbent (SE) | Elections better / worse |
|---|---|---|---|
| INC: script incumbent (direct cell if 3+ events, else rescale, else pooled) | 1.2475 | | |
| W30: 30 Nov reference (weights votes^0.5, 4 years, same place x3; cell shrunk toward rescale) | 1.2399 | -0.0062 (0.0012) | 25 / 4 |
| PL1: ranking model, one group, House only, cell shrunk toward it | 1.2299 | -0.0225 (0.0097) | 26 / 3 |
| MIXH: two groups, House only | 1.2295 | -0.0233 (0.0100) | 27 / 2 |
| **RANK (primary): groups + Senate ballots** | **1.2290** | **-0.0233 (0.0096)** | 26 / 3 |
| RANK-alone: the same model with no direct cell at all | 1.2295 | -0.0236 (0.0104) | 28 / 1 |

Arm against arm, same statistic (negative = first named is better): RANK v W30 -0.0171 (0.0094); RANK v PL1 -0.0008
(0.0004), better in 20, worse in 9; RANK v MIXH -0.0000 (0.0007); PL1 v W30 -0.0163 (0.0094); RANK-alone v RANK -0.0003
(0.0009).

```
powershell.exe -Command 'Rscript "scripts/fit_flow_ranking.R"'     # C:/night28/swung/flowshift/ranking/pred-*.csv, 5 min
python -I scripts/flow_ranking_score.py                            # every table here; 7 s
```

## The decision rule

Each clause as written above, with the number it was judged on.

| Clause | Result | Verdict |
|---|---|---|
| 1 Primary: RANK better than INC by more than 1 SE | -0.0233 (SE 0.0096) | PASS |
| 2 Leave one election out | weakest with nt2020 dropped: -0.0141 (SE 0.0029) | PASS |
| 3 One Nation guard: One Nation excluded | -0.0060 (SE 0.0025), 17 elections | PASS |
| 3 One Nation guard: One Nation among the survivors | -0.0567 (SE 0.0238), 17 elections | PASS |
| 4 No election worse by more than 2 SE of its own seat differences | none | PASS |
| 5 RANK not worse than W30 by more than 1 SE | -0.0171 (SE 0.0094) | PASS |
| Anchor: PL1 not worse than W30 by more than 2 SE | -0.0163 (SE 0.0094), better | ok |

Shares of the vote-weighted gain (reported): fed2013 29%, fed2016 15%, fed2025 15%, fed2022 11%.

**All five pass, so the switch is wired and screened (Result 2).**

## What the win is made of (the "unacceptable win" section, answered)

- **Nearly all of it is ONE group, not the mixture.** A plain one-group ranking model (every exclusion of a class at
  every stage pooled into one worth vector, weighted and shrunk) is -0.0225. The groups add -0.0008 (SE 0.0004, about
  2 SE, tiny). The Senate ballots, AS USED HERE, add nothing measurable at flow level (RANK v MIXH -0.0000, SE 0.0007).
  **That is not a negative result on the Senate.** Every setting left the Senate offset free, so the Senate papers
  could only shape the groups and could never set a level; the version where the Senate sets the level (the shipped
  anchor's idea, inside this model) was not built or scored. Untested, not refuted.
- **The clean comparison is RANK against W30 (-0.0171, SE 0.0094; -0.0077, SE 0.0023 without the three events), not
  against the incumbent.** The weights (votes^0.5, 4-year half-life, same place x3) were chosen on 30 Nov with all 29
  targets in view; RANK and W30 share them, so their difference is free of that choice and the gap to INC is not.
- **Why one group beats W30**: both use the same weights; W30 predicts a thin cell from the cells with one more
  survivor, the model predicts it from every cell that class has ever been excluded into. That is Pete's "use 4 into 3
  to infer 3 into 2 ... way more data", and it is where the gain is: cells with under 3 earlier events improve by
  0.27 bits against 0.07 for W30.
- **POST HOC (not in the prereg, labelled as such)**: three events (22,497 votes: two in nt2020, one in fed2016, all
  Labor excluded) are cells where the incumbent gave under 0.1% to a class that then received votes; they cost it
  0.0030 of its 1.2475 bits and inflate the SE. Without those three events: RANK -0.0139 (SE 0.0028) against the
  incumbent, -0.0077 (SE 0.0023) against W30; PL1 -0.0131 (0.0027); RANK v PL1 still -0.0008 (0.0004). The result
  does not rest on them. The simulator smooths such zeros, so production never pays that full cost. (Scratch rerun of
  the scorer with those events flagged; not a committed script.)
- **What this cannot see**: INC is the cell table, not the production trees + calibration + Senate anchor.

## Slices

Same statistic per slice: the incumbent's bits per vote, then each arm's mean per-election change against it (SE);
negative = better, LOWER is better. Elections = those with such events.

| Slice | Events | Votes | Elections | INC bits | W30 | PL1 | RANK | RANK-alone |
|---|---|---|---|---|---|---|---|---|
| **One Nation excluded** | 791 | 4,368,364 | 17 | 1.2787 | -0.0054 (0.0021) | -0.0058 (0.0031) | -0.0060 (0.0025) | -0.0066 (0.0023) |
| **One Nation among the survivors** | 2,220 | 5,060,425 | 17 | 1.9050 | -0.0231 (0.0054) | -0.0549 (0.0234) | -0.0567 (0.0238) | -0.0571 (0.0243) |
| **Coalition and One Nation both alive, third class excluded** | 2,135 | 4,799,747 | 17 | 1.9288 | -0.0190 (0.0049) | -0.0483 (0.0237) | -0.0509 (0.0240) | -0.0513 (0.0245) |
| **Labor / Greens / Coalition excluded, One Nation alive** | 378 | 1,645,687 | 15 | 1.4337 | -0.0381 (0.0139) | -0.0934 (0.0585) | -0.0990 (0.0566) | -0.0894 (0.0605) |
| Labor excluded, One Nation alive (cannot decide) | 12 | 106,865 | 5 | 1.9314 | -0.2223 (0.1472) | -1.0118 (0.6471) | -1.0142 (0.6465) | -1.0144 (0.6464) |
| No earlier event of the exact cell | 124 | 434,206 | 25 | 2.0561 | -0.0362 (0.0201) | -0.4144 (0.1537) | -0.4233 (0.1529) | -0.4233 (0.1529) |
| Under 3 earlier events (incumbent's fallback) | 282 | 806,482 | 28 | 1.8844 | -0.0742 (0.0259) | -0.2627 (0.0778) | -0.2719 (0.0773) | -0.2710 (0.0775) |
| Under 10 earlier events | 665 | 1,752,351 | 29 | 1.6087 | -0.0398 (0.0130) | -0.1643 (0.0505) | -0.1696 (0.0509) | -0.1719 (0.0513) |

Without the three floor events (post hoc): One Nation among the survivors RANK -0.0365 (0.0073), W30 -0.0233 (0.0054);
under 3 earlier events RANK -0.1934 (0.0607); no earlier event RANK -0.2170 (0.0775).

The two-way split between the Coalition and One Nation in those 2,135 events (bits per vote reaching either, lower is
better; change against INC, SE over 17 elections): INC 1.0572; W30 1.0281, -0.0170 (0.0054); PL1 0.9811, -0.0686
(0.0433); RANK 0.9734, -0.0735 (0.0437), better in 14 of 17.

```
python -I scripts/flow_ranking_score.py        # tables FRQ6, FRQ7; C:/night28/swung/flowshift/ranking/score-slices.csv
```

## Victoria 2026: the model does NOT reach what the count showed (reported only)

Share of the excluded class's votes to the first-named party, from the model alone fitted on everything before 28 Nov
2026. Neither direction is "better"; the measured column is the target.

| Cell | Measured (Pete, booth counts) | Production model then | One group (c01) | RANK setting (c11) |
|---|---|---|---|---|
| Labor excluded: Coalition over One Nation | about 83% | 55% | 60% | 62% |
| Greens excluded: Coalition over One Nation | about 100% | 51% | 55% | 62% |
| Coalition excluded: Labor over One Nation | 12% | 27% | 31% | 37% |
| One Nation excluded: Labor over the Coalition | 0 to 3% | 27% | 28% | 32% |

```
powershell.exe -Command 'Rscript "scripts/fit_flow_ranking.R" --targets=vic2026'   # then table FRQ10 of the scorer
```

Plain reading: on the two "who do they put over One Nation" cells the model is a little closer than production was
(62 against 55 and 51) and well short of the count; on the other two it is further away. History before 28 Nov says
about 60%, and the model reports history. Victoria 2026 was a shift about four times the usual size (30 Nov plan),
which no model of past rankings contains. The Senate ballots did not pull these cells because the Senate offset
(gamma) absorbs the difference between Senate and House levels: the Senate papers shape the groups, they do not set
the level. The shipped Senate anchor (72% on the Labor cell) is closer than this model on that cell. As pre-registered,
nothing in the model was changed after reading this. A version with the Senate offset held near zero (so the Senate
sets the level) is the obvious next arm; it is NOT built or scored.

---

# RESULT 2: the switch and the AEF-7 seat screen (1 Dec 2026, 7:45pm)

Wired: `AUSPOL_FLOW_RANKING` ("0" default; `scripts/published_flags.R`, `docs/CONSTANTS.md`), applied in
`seat_state_sim()` (all seven harnesses) and `fit_seats_full.R`, fitted on the fly from the tracked transfer and Senate
files for each target (earlier elections only; about 3 seconds; nothing under `output/`).

**One departure from the plan above, stated plainly**: the switch uses the model ALONE (the prereg's RANK-alone, setting
c11: three groups, Senate weight 1), not RANK's blend with the direct cell. At flow level the two are the same
(RANK-alone v RANK -0.0003, SE 0.0009), the model alone needs no per-cell-type k constants, and c11 is the setting the
nested time-forward choice picked for every target from wa2008 on, so no hyperparameter was chosen with knowledge of an
AEF-7 election.

What each arm applied, from its own log lines:

- `FRK2`, every election: 399 modelled cells over 7 parties; 347 to 372 added to the shared table (the fallback rows
  are no longer reached), the table's own 27 to 52 kept ("fill") or replaced ("all").
- "all": the per-seat trees were off (no `XF9 per-seat xgb flows override built` line in any arm log, one in each
  baseline log).
- **"all" is the model alone in five elections and a mix in the two federal ones.** The first "all" run was wrong:
  with the trees off, the how-to-vote step copies the WHOLE old table into every seat it touches, and a seat's own
  cells are read before the shared table, so the old table hid the model in every seat of fed2022, fed2025, sa2026
  and vic2022. Fixed (`flow_ranking_unshadow()`, prints `FRK3`) and rerun; the table below is the rerun. After the
  fix: sa2026 and vic2022 keep one cell per seat (the card's own), nsw2023, qld2024 and wa2025 have no per-seat cells
  at all, but **in fed2022 and fed2025 the federal seat-flow-persistence step had changed about 55 cells per seat
  (8,704 and 7,899 cells kept, 1,413 and 2,151 replaced; the kept counts include a few cells the model does not
  cover), and those stay old-table values plus the persistence shift.** Putting the model UNDER that step means
  hooking each harness where it builds its flow table, which is not done.

## Seat-winner log loss, AEF-7

Seat-winner log loss at 1,000 simulations, baseline and arm on the same seed; LOWER is better, change = arm minus
shipped (negative = better). 681 seats in 7 elections. Per-election "own SE" is from that election's paired seat
differences; the pooled SE is clustered on election.

| Election | Seats | Shipped | "fill" change (own SE) | "all" change (own SE), rerun |
|---|---|---|---|---|
| fed2022 | 151 | 0.2332 | +0.0004 (0.0013) | -0.0025 (0.0056) |
| fed2025 | 150 | 0.2821 | -0.0004 (0.0006) | -0.0028 (0.0050) |
| nsw2023 | 93 | 0.1946 | -0.0018 (0.0011) | -0.0016 (0.0035) |
| qld2024 | 93 | 0.2667 | -0.0004 (0.0005) | +0.0114 (0.0115) |
| sa2026 | 47 | 0.2386 | +0.0130 (0.0171) | -0.0067 (0.0193) |
| vic2022 | 88 | 0.2342 | **+0.0027 (0.0013), worse by more than 2 own SE** | +0.0004 (0.0070) |
| wa2025 | 59 | 0.1922 | -0.0006 (0.0007) | -0.0003 (0.0044) |
| **Pooled** | 681 | 0.2402 | **+0.0009 (SE 0.0011)** | **-0.0003 (SE 0.0020)** |

```
powershell.exe -Command 'Rscript "scripts/quick_arm.R" "AUSPOL_FLOW_RANKING=fill"'
powershell.exe -Command 'Rscript "scripts/quick_arm.R" "AUSPOL_FLOW_RANKING=all AUSPOL_XGB_FLOWS=0 AUSPOL_FLOW_TF=0 AUSPOL_FLOW_MODEL_TAG=none"'
```

Logs in `C:/night28/swung/flowshift/ranking/screen/`: `aef7-all-v2.log` (the rerun, quick_arm's own table: 0.2402 ->
0.2400, -0.0003, SE 0.0020, "within 1 SE"), `aef7-all.log` (the first, shadowed run: +0.0001, SE 0.0019; superseded),
`aef7-fill.log`.

**How clean the runs were.** Another session's `quick_arm.R` shared the default scratch slots during BOTH first runs.
The "fill" call finished all 14 harness runs and then stopped with "3 nodes produced errors; cannot open the
connection" before printing its table; its figures are scored from the two completed caches (baseline `9701fc67061c`,
arm `d910cb902c5e`) with quick_arm's floor (0.0005) and clustered SE. The rerun of "all" used its own scratch root
(`AUSPOL_QUICK_DIR`), one slot. Evidence the shared runs were not contaminated: the seven baseline figures are
identical to four places across the "fill" caches, the first "all" run and the solo rerun; sa2026 "fill" reproduces a
solo run made before any overlap exactly (0.2386 -> 0.2516); quick_arm's HD1 check passed on every run it scored.
"fill" was not rerun solo for the other six elections.

## Verdict by the rule above

- **"fill": do not take further.** Pooled within 1 SE on the wrong side (+0.0009, SE 0.0011) and Victoria 2022 is
  worse by more than 2 SE of its own seat differences. The flow-level gain on thin cells (0.27 bits) does not become
  a seat-level gain: the trees already cover every cell with 3 or more events, and the cells left to the fallback
  rarely decide a seat.
- **"all": a tie (-0.0003, SE 0.0020), no election worse by more than 2 own SE.** With the flow trees, the One Nation
  calibration and the Senate anchor all off, the ranking model (plus the Liberal card cell, plus federal seat
  persistence in the two federal elections) scores the same as the shipped stack on seat winners. By the rule
  ("within 1 SE: report to Pete") this is not a case for the all-22 deciding run as it stands. Queensland 2024 is the
  one election clearly on the wrong side (+0.0114, 1 own SE).
- **Not done**: the model under the federal persistence step; the third arm (trees retrained with the model's rate
  as a feature); the Senate-sets-the-level variant named under Victoria 2026. None is built.

`AUSPOL_FLOW_RANKING` stays "0".

Checks at commit time (1 Dec, 8pm): `scripts/check_like_ci.R` exits 1 on one test, `test-check-code-collisions.R`, for the
code OFS9 printed by both `R/onp_flow_senate.R` and `R/onp_flow_shared.R` (another session's files, not this change); every
other test passes (6,589 passed, 51 skipped, with no anchor data). Because that stop comes first, its R CMD check half
was run by hand on a clean copy of the package files: 0 errors, 0 warnings.

---

# AMENDMENT 1 (1 Dec 2026, about 8:15pm; written and committed BEFORE any score of these arms; nothing above is edited)

Pete's call (AskUserQuestion, about 8:10pm): build the next arm. The Senate ballots SET each excluded class's One
Nation level, instead of a free offset absorbing it, with history shaping around that level; and test stronger
recency for One Nation pairs as a second arm. Then the AEF-7 seat screen of the "all" arm, and Victoria 2026 reported
only.

## What I have already seen (declared)

Everything in Results 1 and 2 above, in particular: the base model (setting c11) puts Victoria 2026's Labor-excluded
Coalition v One Nation cell at 62% against a count of about 83% and a pairwise Senate rate of about 72%; and the other
agent's measurement that in cells with MORE survivors the House sent less to the Coalition than the pairwise Senate
rate (Greens about -1.35 logit). So the stated risk, in advance: a Senate-set level should help cells where exactly
One Nation and one other party are left, and may HURT multi-survivor One Nation cells unless the voter groups absorb
the difference. That is the thing this arm tests.

## The arms

Base: setting c11 (three groups, full Senate orders with their free offset, 4-year half-life), unchanged.

- **Senate level (weight L)**: for excluded class X (not One Nation) and each of P = Coalition, Labor, Greens (not X),
  the Senate ballots of the LATEST federal election dated before the target (the target's state; every state for a
  federal target; a state where no paper ranks One Nation is left out, as `R/onp_flow_senate.R` does) give the share
  of X's first-preference papers ranking P above One Nation among those ranking either. That share enters X's
  likelihood as one more observed two-way split between P and One Nation with NO offset, weight
  L x (papers ranking either)^0.5 x 3 (same place) x the recency factor. With no House evidence the model's P v One
  Nation split is the Senate's; House exclusions with One Nation alive pull it away in proportion to their own weight
  (votes^0.5, recency, place). That balance is the fitted equivalent of E/(E+k): no k is chosen. The groups let the
  same level imply different splits when more candidates survive.
- **One Nation recency (2 years)**: every piece of evidence involving One Nation (One Nation excluded, or among the
  survivors, and the Senate level rows) is weighted with a 2-year half-life instead of 4. Everything else stays at 4.

Five settings, fitted time-forward like the first eleven:

| Setting | Senate level weight L | One Nation half-life |
|---|---|---|
| d1, d2, d3 | 1, 4, 16 | 4 years |
| d4 | 0 (none) | 2 years |
| d5 | 4 | 2 years |

Scored arms, each as the MODEL ALONE (what the switch runs) and with the direct cell (k nested as before):
**SEN** = d1 to d3, setting nested on earlier targets (first target, or no earlier score: d2); **REC** = d4;
**SEN+REC** = d5. Reference: RANK-alone (c11 alone) and INC.

## Metric and rule

Same framework, same `score()`, same slices. The change is targeted at One Nation cells, so:

1. **Primary**: on "One Nation among the survivors" (2,220 events, 17 elections), the arm alone better than RANK-alone
   by more than 1 SE (mean of per-election differences, SE across elections). Reported separately for the cells with
   exactly two survivors and with three or more, because the stated risk is a reversal between them.
2. **Guards**: all events, and "One Nation excluded", not worse than RANK-alone by more than 1 SE.
3. Leave-one-election-out on the primary; no election worse by more than 2 SE of its own seat differences.

Size: in Result 1 the One Nation slice's paired SE without the three outlier events was about 0.007 bits, so an effect
under about 0.007 on that slice cannot be seen. Senate files exist only from fed2016, so the Senate level can differ
from the base only at the 16 targets after 2 July 2016 (13 of them with One Nation events); earlier targets are
identical by construction and count as zero differences.

**What would make an apparent win unacceptable**: a gain on two-survivor One Nation cells bought with a loss of more
than 1 SE on the three-or-more cells (the reversal named above); the win being recency alone when SEN is the arm
claimed (SEN and REC are reported side by side so that is visible); either guard failing. **What the rule cannot see**:
the House pile holds inherited ballots and the Senate papers do not; the flow incumbent is not production.

## Seat screen (Pete asked for it whatever the flow result)

`AUSPOL_FLOW_RANKING_SET` picks the setting for the switch ("c11" default; "d2"; "d5"), registered in
`scripts/published_flags.R` and `docs/CONSTANTS.md`. Screens, "all" arm with the trees off (the same flag set as
Result 2), AEF-7, against shipped: **d2** (L = 4, fixed now so no AEF-7 score chooses it), and **d5** as well unless d5
is worse than d2 by more than 1 SE on the flow-level primary. Verdict as before: better by more than 1 SE with no
election worse by more than 2 own SE means recommend the all-22 deciding run; within 1 SE goes to Pete; worse by more
than 1 SE stops. Also reported: each screened setting against the Result 2 "all" run (c11), since that is the change
this amendment makes.

## Victoria 2026 (reported only, never fitted, no design change after seeing it)

The same four cells, each setting, beside the counts: Labor excluded, Coalition over One Nation about 83%; Greens
about 100%; Coalition excluded, Labor over One Nation 12%; One Nation excluded, Labor over the Coalition 0 to 3% (this
last cell has no Senate level row in these arms, so only the recency arm can move it).

---

# RESULT 3: amendment 1, the Senate sets the One Nation level; One Nation recency (1 Dec 2026, 9:45pm)

Built: `flow_ranking_senate_level()` and the `sen_level` / `hl_onp` arguments of `flow_ranking_fit()`
(`R/flow_ranking.R`), switch `AUSPOL_FLOW_RANKING_SET` ("c11" default, "d2", "d5"), `scripts/flow_ranking_shipped.R`
(the shipped flows at the same exclusion events), `scripts/flow_ranking_score2.py` (every table below).

**Added after the amendment was committed, at Pete's direction (relayed while the fits were being built, before any score was read)**: every arm
is also compared with the SHIPPED configuration (flow trees + One Nation calibration + Senate anchor, what
`scripts/published_flags.R` runs), not only the cell-table incumbent, and a ship recommendation needs the arm to
match or beat the shipped Senate-anchored cells. The original clauses above are unedited.

## 3a. On the amendment's own rule: every arm FAILS

Bits per vote of where excluded votes went, LOWER is better; each arm is the model alone; change = mean over elections
of each election's vote-weighted difference against RANK-alone (setting c11, the model Result 2 screened); negative =
better; SE across elections. 9,501 events, 29 elections; the Senate level can act at the 16 targets after 2 July 2016.

| Slice | Events | Elections | RANK-alone bits | SEN (nested; picks weight 1 every time) | d2 (weight 4) | REC (d4, 2-year One Nation half-life) | SEN+REC (d5) |
|---|---|---|---|---|---|---|---|
| All events | 9,501 | 29 | 1.2295 | +0.0003 (0.0002) | +0.0011 (0.0005) | -0.0001 (0.0003) | +0.0011 (0.0006) |
| **One Nation among the survivors (primary)** | 2,220 | 17 | 1.8507 | -0.0002 (0.0019) | +0.0040 (0.0026) | +0.0017 (0.0012) | +0.0073 (0.0032) |
| ... exactly two left | 39 | 7 | 0.8896 | +0.0194 (0.0165) | +0.0069 (0.0103) | +0.0040 (0.0054) | +0.0114 (0.0107) |
| ... three or more left | 2,181 | 17 | 1.8987 | -0.0005 (0.0018) | +0.0038 (0.0027) | +0.0015 (0.0012) | +0.0069 (0.0034) |
| Coalition and One Nation both alive, third excluded | 2,135 | 17 | 1.8811 | -0.0006 (0.0019) | +0.0034 (0.0026) | +0.0016 (0.0011) | +0.0065 (0.0033) |
| One Nation excluded | 791 | 17 | 1.2658 | 0.0000 | 0.0000 | -0.0003 (0.0018) | -0.0003 (0.0018) |
| Labor / Greens / Coalition excluded, One Nation alive | 378 | 15 | 1.3318 | +0.0007 (0.0031) | +0.0113 (0.0052) | +0.0029 (0.0013) | +0.0166 (0.0059) |
| Labor excluded, One Nation alive (cannot decide) | 12 | 5 | 1.0549 | +0.0242 (0.0223) | +0.0063 (0.0136) | +0.0059 (0.0069) | +0.0135 (0.0147) |

```
powershell.exe -Command 'Rscript "scripts/fit_flow_ranking.R"'     # 16 settings x 29 targets + vic2026, 15 min
python -I scripts/flow_ranking_score2.py                           # tables FRT1, FRT2
```

- **Primary clause (better than RANK-alone on One Nation cells by more than 1 SE): no arm passes.** The nested Senate
  arm is a wash (-0.0002, SE 0.0019) and chooses the SMALLEST Senate weight at every one of the 16 targets; the fixed
  weight 4 (d2) is worse by 1.5 SE; a 2-year One Nation half-life is worse by 1.4 SE; both together worse by 2.3 SE.
- The reversal named in advance did not happen in that form: the Senate level does not help the two-left cells on
  history either (39 events in 7 elections; nothing there is measurable).
- **So, measured on the exclusions of 2016 to 2026 before Victoria, the Senate papers' One Nation level is a slightly
  WORSE guide than the House history, and more recency is slightly worse too.** This is the strongest version built:
  the level enters with no offset, the latest file, the target's own state, weights 1, 4 and 16.
- d5 is worse than d2 on the primary by +0.0032 (SE 0.0011), so by the amendment its seat screen is skipped.

## 3b. Against what ships

**What "ships" moved during this work.** At about 8:45pm Pete shipped three more One Nation flow switches
(`AUSPOL_ONP_FLOW_SENATE_COND`, `_SENATE_SHARED`, `_TCP_HIST`, all "1"). Everything in this section is against THAT
configuration: flow trees + One Nation calibration + Senate anchor, conditioned on survivors, with the anchor also in
the shared tables (`FRH1` prints the switches each run saw). Against the earlier shipped configuration (anchor +
calibration only) the model's margins were about 0.004 larger on the One Nation slices; those files are kept in
`C:/night28/swung/flowshift/ranking/shipped-before-845pm/`.

The shipped flows were computed at the same events for the 21 elections that have a shipped per-seat flow model
(wa2008 to sa2026): the seat's own cell from `xgb_flow_conditional_override_for()` fed the seat's ACTUAL first
preferences, else the time-forward lookup table (shared-table anchor applied) in the simulator's order. 8,142 events,
all matched (7,849 from the seat's own cell). NOT in this comparison: the how-to-vote step, federal seat persistence,
and the re-anchoring of per-seat cells after the how-to-vote step. Every arm and the shipped flows are smoothed 0.15
toward uniform, as the simulator does. Bits per vote, LOWER is better; change = mean per-election difference against
SHIPPED (SE), negative = better than what ships.

| Slice | Events | Elections | SHIPPED bits | RANK-alone (c11) | d2 | REC (d4) | SEN+REC (d5) |
|---|---|---|---|---|---|---|---|
| All matched events | 8,142 | 21 | 1.2422 | -0.0012 (0.0016) | -0.0011 (0.0016) | -0.0015 (0.0016) | -0.0014 (0.0016) |
| **One Nation among the survivors** | 2,136 | 15 | 1.8647 | -0.0128 (0.0073) | -0.0153 (0.0070) | -0.0116 (0.0077) | -0.0137 (0.0073) |
| ... exactly two left | 39 | 7 | 0.9523 | -0.0938 (0.1075) | -0.0899 (0.1085) | -0.0910 (0.1038) | -0.0869 (0.1049) |
| ... three or more left | 2,097 | 15 | 1.9106 | -0.0082 (0.0052) | -0.0108 (0.0049) | -0.0072 (0.0056) | -0.0094 (0.0051) |
| ... elections after the first Senate file only | 2,060 | | | -0.0040 (0.0053) | -0.0071 (0.0051) | -0.0028 (0.0060) | -0.0054 (0.0055) |
| Coalition and One Nation both alive, third excluded | 2,051 | 15 | 1.8955 | -0.0116 (0.0074) | -0.0147 (0.0071) | -0.0104 (0.0079) | -0.0132 (0.0074) |
| **One Nation excluded** | 715 | 15 | 1.2555 | **+0.0085 (0.0031)** | **+0.0085 (0.0031)** | +0.0069 (0.0031) | +0.0069 (0.0031) |
| Labor / Greens / Coalition excluded, One Nation alive | 375 | 13 | 1.3591 | -0.0095 (0.0190) | -0.0135 (0.0200) | -0.0084 (0.0192) | -0.0125 (0.0199) |
| Under 3 earlier events | 206 | 20 | 1.4675 | -0.0518 (0.0256) | -0.0507 (0.0258) | -0.0511 (0.0255) | -0.0506 (0.0257) |

The two-way split between the Coalition and One Nation (2,051 events; bits per vote reaching either, lower is better):
SHIPPED 1.0070; RANK-alone 0.9752, -0.0198 (SE 0.0103), better in 11 of 15 elections; d2 0.9805, -0.0186 (0.0095),
12 of 15; REC 0.9714, -0.0183 (0.0115); d5 0.9787, -0.0170 (0.0101).

```
powershell.exe -Command 'Rscript "scripts/flow_ranking_shipped.R" --vic-state=C:/night28/night-state-vic-2026.rds'   # 8 min
python -I scripts/flow_ranking_score2.py                                                                              # table FRT3
```

- **Where One Nation is among the survivors, the ranking model is ahead of the shipped flows at flow level**: d2 by
  -0.0153 (2.2 SE), the base by -0.0128 (1.8 SE); the Coalition v One Nation split by about -0.019 (1.9 to 2.0 SE).
  Restricted to the elections where the shipped Senate anchor acts, d2 is ahead by 1.4 SE and the base is within
  1 SE. On all matched events every setting is within 1 SE of what ships.
- **Where One Nation is the party excluded, the ranking model is WORSE than what ships** (+0.0085, SE 0.0031, 2.7 SE),
  in every setting. The trees have each seat's primaries and the returning-candidate flags; this model has neither.
  That slice fails "match or beat shipped".
- Under the simulator's smoothing d2 and c11 are within about 0.004 of each other on every slice (the raw-score
  penalty of 3a mostly disappears), so flow-level history does not settle the choice between them.

## 3c. Victoria 2026 (reported only; never fitted; nothing was changed after reading it)

Share of the excluded class's votes to the first-named survivor. Counted = Pete's booth counts (the target); shipped =
the configuration that ships now, from the pre-election first preferences (`C:/night28/night-state-vic-2026.rds`),
mean over 88 seats; Senate = the fed2025 Victorian level row; then the model alone at each setting.

| Cell | Counted | Shipped now | Senate row | c11 (base) | d2 (Senate level) | d4 (recency) | d5 (both) |
|---|---|---|---|---|---|---|---|
| Labor excluded: Coalition over One Nation | about 83% | 72.0% | 74.5% | 62% | **74%** | 63% | 74% |
| Greens excluded: Coalition over One Nation | about 100% | 72.3% (shared table; 54.7% before 8:45pm) | 84.6% | 62% | **84%** | 62% | 83% |
| Coalition excluded: Labor over One Nation | 12% | 27.4% | 26.5% | 37% | **26%** | 37% | 26% |
| One Nation excluded: Labor over the Coalition | 0 to 3% | 26.5% | none | 32% | 32% | 30% | 30% |

```
python -I scripts/flow_ranking_score2.py        # table FRT4 (reads vic2026.csv and shipped-vic2026.csv written by the two R scripts)
```

- The shipped 72.0% on the Labor cell reproduces the other session's figure exactly, which checks this script's
  reading of the shipped configuration.
- **With the Senate level (d2) the model matches or beats shipped on three of the four cells**: Labor 74 against 72
  (count 83), Greens 84 against 72 (count about 100), Coalition 26 against 27 (count 12). Every one is still short of
  the count, as the Senate papers themselves are. The base model (c11) is worse than shipped on all four.
- **On the fourth, One Nation's own voters between Labor and the Coalition, every setting is worse than shipped** (32
  against 26.5; count 0 to 3). The amendment gave that cell no Senate row. One Nation voters' own Senate papers rank
  Labor against the Coalition, so the same construction would cover it; NOT built.
- Stronger recency alone (d4) barely moves any cell (62 to 63, 32 to 30).
- Victoria and history disagree about the Senate level: on 2016 to 2026 exclusions it is no better than history (3a);
  on Victoria 2026 it is 11 to 22 points closer on three cells. One election cannot settle that.

## 3d. Seat screen, AEF-7: the "all" arm at setting d2 against what ships now

Seat-winner log loss at 1,000 simulations, same seed in baseline and arm; LOWER is better, change = arm minus shipped
(negative = better). 681 seats, 7 elections; own SE from each election's paired seat differences, pooled SE clustered
on election. Baseline = the configuration shipped at 8:45pm (trees, calibration, Senate anchor, conditioned,
shared-table anchor, composite history). Arm = the ranking model at d2 with the trees off and the shared-table anchor
off, so none of the shipped One Nation machinery acts on it; the Liberal card cell and, in the two federal
elections, seat-flow persistence still sit on top (as in Result 2).

| Election | Seats | Shipped now | d2 "all" | Change (own SE) |
|---|---|---|---|---|
| fed2022 | 151 | 0.2335 | 0.2309 | -0.0027 (0.0049) |
| fed2025 | 150 | 0.2814 | 0.2790 | -0.0023 (0.0049) |
| nsw2023 | 93 | 0.1945 | 0.1934 | -0.0011 (0.0035) |
| qld2024 | 93 | 0.2671 | 0.2752 | +0.0080 (0.0083) |
| sa2026 | 47 | 0.2435 | 0.2513 | +0.0078 (0.0189) |
| vic2022 | 88 | 0.2342 | 0.2341 | -0.0001 (0.0070) |
| wa2025 | 59 | 0.1923 | 0.1924 | +0.0000 (0.0047) |
| **Pooled** | 681 | 0.2405 | 0.2409 | **+0.0004 (SE 0.0016)** |

```
$env:AUSPOL_QUICK_DIR = "$env:TEMP\auspol-quickarm-ranking"     # its own scratch root, so another session's screen cannot collide
Rscript scripts/quick_arm.R "AUSPOL_FLOW_RANKING=all AUSPOL_FLOW_RANKING_SET=d2 AUSPOL_XGB_FLOWS=0 AUSPOL_FLOW_TF=0 AUSPOL_FLOW_MODEL_TAG=none AUSPOL_ONP_FLOW_SENATE_SHARED=0" --slots=1
```

Log `C:/night28/swung/flowshift/ranking/screen/aef7-all-d2-v2.log` (quick_arm: 0.2405 -> 0.2409, +0.0004, SE 0.0016,
"within 1 SE"; HD1 verified on all 14 runs; every arm log has `FRK1 ... setting d2 ... One Nation level set by the
Senate`, no tree line and no `OSH2`; every baseline log has `OSH2` and `OSC1`).

A first d2 screen (`aef7-all-d2.log`, also +0.0004, SE 0.0017) is SUPERSEDED: the three switches were flipped on disk
while it ran, so five elections ran under the old shipped configuration and two under the new, and in those two the
newly shipped shared-table anchor re-anchored the model's own cells. Against Result 2's c11 "all" arm the d2 arm is
+0.0011 (SE 0.0017) pooled, but that pair spans the two code versions and is indicative only.

## 3e. Verdict

- **By the amendment's own rule the Senate level and stronger recency both fail at flow level** (3a): neither improves
  One Nation cells on 2016 to 2026 history against the base model.
- **Against what ships, at flow level** (3b): ahead where One Nation is among the survivors (d2 by 2.2 SE), level on
  all events, and behind by 2.7 SE where One Nation itself is excluded. "Match or beat shipped" therefore holds on
  one One Nation slice and FAILS on the other.
- **Victoria** (3c): d2 matches or beats shipped on three cells and is worse on the fourth (One Nation's own voters).
- **Seats** (3d): a tie with what ships (+0.0004, SE 0.0016), no election worse by more than 2 of its own SE;
  Queensland 2024 and South Australia 2026 lean the wrong way, both inside their own noise.
- **So: not a ship, and not a case for the all-22 deciding run.** It does not beat what ships on seats, and it fails
  the shipped comparison where One Nation is excluded. `AUSPOL_FLOW_RANKING` stays "0", `AUSPOL_FLOW_RANKING_SET`
  "c11".
- **What it is good for**: one fitted model with nothing bolted on scores level with the whole shipped stack, and is
  ahead of it on the cells with One Nation alive. The two gaps that are named and unbuilt: (1) One Nation's own
  voters' Labor v Coalition level from their Senate papers (the fourth Victorian cell, and the slice it loses on);
  (2) the model as the base the trees sit on, instead of a replacement for them, which is where seat-level
  information would come back in.

Checks at commit time (1 Dec, 9:55pm): `scripts/check_like_ci.R` exit 0 on the tree holding commit 15175e61 and later:
6,620 passed, 51 skipped, 0 failed with no anchor data; R CMD check 0 errors, 0 warnings, 4 notes. (The OFS9 collision
recorded under Result 2 was fixed by the other session in 6ba40b6a.)

---

# AMENDMENT 2 (1 Dec 2026, about 11:05pm; written and committed BEFORE any score of these arms; nothing above is edited)

Pete's call (about 11pm, "go"): build item 1 of Result 3's unbuilt list. One Nation voters' own Labor v Coalition
level (and Greens v Coalition) from their Senate papers, entering the ranking fit like the d2 level rows. Score against
what ships NOW, then the AEF-7 seat screen of the "all" arm, and Victoria 2026 reported only.

## What I have already seen (declared)

Results 1 to 3. In particular: the model loses to shipped where One Nation is the party excluded (+0.0085 bits, SE
0.0031, 715 events), and puts Victoria's One Nation voters 32% to Labor over the Coalition against a shipped 26.5%.
On history the d2 Senate level was slightly WORSE than plain history for the other classes, and the nested choice took
the smallest Senate weight at every target; so the stated expectation is that these rows also do little or slight harm
on history, and move Victoria's fourth cell toward the Senate figure. I have NOT looked at what One Nation voters'
Senate papers say.

## The arm

Base: setting d2 (three groups; the Senate sets each other class's One Nation level, weight 4; 4-year half-lives).
Added: for excluded class One Nation and P = Labor, the Greens, the latest federal Senate election dated before the
target (target's state; every state for a federal target; a state where no paper ranks One Nation is left out) gives
the share of One Nation first-preference papers ranking P above the Coalition among those ranking either (ranked
beats unranked: the definition of `R/onp_flow_senate.R`). Each enters One Nation's likelihood as one more observed
two-way split between P and the Coalition with no offset, weight L x (papers ranking either)^0.5 x 3 x recency.

| Setting | Other classes' One Nation level | One Nation voters' own level weight L |
|---|---|---|
| e1 | weight 4 (as d2) | 4 |
| e2 | weight 4 | 16 |
| e3 | weight 4 | 64 |

e1 is "like the d2 rows" and is the setting the seat screen runs, fixed now. e2 and e3 are scored at flow level and
shown for Victoria so the dose is visible; **OWN** = e1 to e3 with the weight nested on earlier targets (default e1).

## Metric, rule, and what ships

Same framework and `score()`. Every flow row in the results shows the events, SEATS (distinct election and seat),
votes and elections it rests on (Pete's rule).

1. **Primary, against what ships now** (trees + calibration + Senate anchor, conditioned, shared, composite history;
   the 21 elections with shipped per-seat flows; every arm smoothed 0.15 as the simulator does): on "One Nation
   excluded" the arm is not worse than SHIPPED by more than 1 SE. That is the slice the model lost on; this arm exists
   to close it.
2. **Against the model it extends**: on "One Nation excluded" (all 29 targets, raw score), e1 alone better than d2
   alone by more than 1 SE. Reported for e2, e3 and OWN too.
3. **Guards**: against SHIPPED, "One Nation among the survivors" and all matched events not worse by more than 1 SE;
   against d2, all events not worse by more than 1 SE. (These rows touch only One Nation's own exclusions, so the
   other slices should not move at all; if they do, that is a bug.)
4. Leave-one-election-out on clause 2; no election worse by more than 2 SE of its own seat differences.

**Ship recommendation needs**: clauses 1 and 3 (match or beat what ships on every One Nation slice and overall) AND
the seat screen better than shipped by more than 1 SE with no election worse by more than 2 own SE. Within 1 SE on
seats goes to Pete as a tie; worse stops. Clause 2 failing while 1 passes is reported as "matches shipped, but the
Senate rows are not what did it".

Size: "One Nation excluded" against shipped had SE 0.0031 over 15 elections, so a change under about 0.003 bits on that
slice cannot be seen. The rows can act only at targets after 2 July 2016.

**What would make an apparent win unacceptable**: a gain on "One Nation excluded" that comes with any OTHER slice
moving (it cannot, by construction); a gain that appears only at weight 64 and reverses at 4 (then the screened
setting e1 is not the one that won); the Victorian cell moving while history gets worse by more than 1 SE (reported
as the same history-against-Victoria disagreement as Result 3, not as a win). **What the rule cannot see**: inherited
ballots in the House pile; the shipped comparison leaves out the how-to-vote step and federal seat persistence.

## Seat screen

"all" arm, `AUSPOL_FLOW_RANKING_SET=e1`, trees off and the shared-table anchor off (the flag set of Result 3d), its
own `AUSPOL_QUICK_DIR`, one slot, against the configuration `scripts/published_flags.R` holds on `dev` now.

## Victoria 2026 (reported only, never fitted, no design change after seeing it)

Pete's correction: the booth-fit "counted" figures in Results 1 and 3 hit 0% and 100% bounds and are NOT
measurements. The comparison from here on uses the supported ranges from the counted two-candidate totals: Labor
out, Coalition over One Nation 83 to 95% (14 seats, about 50,000 votes); Greens out, Coalition over One Nation 85 to
97% (14 seats, about 46,000); Coalition out, Labor over One Nation 9 to 40% (5 seats, about 36,000; weak); One Nation
out, Labor over the Coalition about 10 to 15% (47 seats, about 285,000). Pooled counted figures: everyone else 81.6%
to the Coalition in Coalition v One Nation seats; 44.4% to Labor in Labor v Coalition seats. The earlier tables above
are left as written; this paragraph supersedes their "counted" column.

---

# RESULT 4: amendment 2, One Nation voters' own Senate level (1 Dec 2026, about 11pm)

(The amendment's heading says "about 11:05pm"; the clock at its commit read 10:47pm. The order is what matters: it was
committed, 3cd574ed, before any of these arms was fitted or scored.)

Built: One Nation rows in `flow_ranking_senate_level()` and `flow_ranking_fit(sen_own =)` (`R/flow_ranking.R`), setting
"e1" of `AUSPOL_FLOW_RANKING_SET`, `scripts/flow_ranking_score3.py`. Every row below shows the events, the seats
(distinct election and seat), the votes and the elections it rests on.

## 4a. Against what ships now

What ships: flow trees + One Nation calibration + Senate anchor, conditioned on survivors, anchor also in the shared
tables, composite history (`scripts/published_flags.R` on `dev`; the shipped flows of Result 3b, computed 9:15pm with
all four switches at "1"). The 21 elections with a shipped per-seat flow model; each seat fed its ACTUAL first
preferences; every arm and the shipped flows smoothed 0.15 as the simulator does. Bits per vote, LOWER is better;
change = mean per-election difference against SHIPPED (SE); negative = better than what ships. c11 = base model, d2 =
Senate sets the other classes' One Nation level, e1 / e2 / e3 = d2 plus One Nation voters' own rows at weight 4 / 16 /
64.

| Slice | Events | Seats | Votes | Elections | SHIPPED bits | c11 | d2 | **e1** | e2 | e3 |
|---|---|---|---|---|---|---|---|---|---|---|
| All matched events | 8,142 | 1,915 | 32,394,153 | 21 | 1.2422 | -0.0012 (0.0016) | -0.0011 (0.0016) | **-0.0017 (0.0017)** | -0.0017 (0.0017) | -0.0011 (0.0019) |
| **One Nation excluded** | 715 | 715 | 4,314,913 | 15 | 1.2555 | +0.0085 (0.0031) | +0.0085 (0.0031) | **+0.0039 (0.0052)** | +0.0039 (0.0059) | +0.0071 (0.0067) |
| ... exactly two left | 207 | 207 | 1,964,162 | 13 | 0.9298 | +0.0059 (0.0033) | +0.0059 (0.0033) | +0.0026 (0.0055) | +0.0031 (0.0065) | +0.0060 (0.0075) |
| ... Labor and the Coalition left | 204 | 204 | 1,940,395 | 13 | 0.9287 | +0.0064 (0.0033) | +0.0064 (0.0033) | +0.0030 (0.0055) | +0.0034 (0.0065) | +0.0058 (0.0075) |
| ... three or more left | 508 | 508 | 2,350,751 | 15 | 1.5277 | +0.0102 (0.0047) | +0.0102 (0.0047) | +0.0024 (0.0068) | +0.0018 (0.0075) | +0.0056 (0.0095) |
| One Nation among the survivors | 2,136 | 701 | 5,023,540 | 15 | 1.8647 | -0.0128 (0.0073) | -0.0153 (0.0070) | -0.0153 (0.0070) | -0.0153 (0.0070) | -0.0153 (0.0070) |
| Coalition and One Nation both alive, third excluded | 2,051 | 700 | 4,762,862 | 15 | 1.8955 | -0.0116 (0.0074) | -0.0147 (0.0071) | -0.0147 (0.0071) | -0.0147 (0.0071) | -0.0147 (0.0071) |
| Labor / Greens / Coalition excluded, One Nation alive | 375 | 309 | 1,641,871 | 13 | 1.3591 | -0.0095 (0.0190) | -0.0135 (0.0200) | -0.0135 (0.0200) | -0.0135 (0.0200) | -0.0135 (0.0200) |

```
powershell.exe -Command 'Rscript "scripts/fit_flow_ranking.R" --configs=e1,e2,e3 --tag=e'    # 4 min
python -I scripts/flow_ranking_score3.py                                                     # tables FRU1 to FRU4
```

- **The slice the model lost on is now inside 1 SE of what ships**: One Nation excluded, e1 +0.0039 (SE 0.0052)
  against +0.0085 (SE 0.0031) before. It is still on the wrong side of zero; the gap halved and the noise grew.
- One Nation among the survivors is unchanged, ahead of shipped by 2.2 SE; all matched events -0.0017 (SE 0.0017),
  level with shipped at exactly 1 SE.
- More weight does not help: 16 is the same as 4, and 64 is worse again (+0.0071).

## 4b. Against d2, the model it extends

Each setting as the model alone, raw score, all 29 targets. Change = mean per-election difference against d2 (SE);
negative = better than d2, LOWER is better. OWN = the weight nested on earlier targets (it takes weight 4 at 13 of the
16 targets after the first Senate file).

| Slice | Events | Seats | Votes | Elections | d2 bits | **e1** | e2 | e3 | OWN |
|---|---|---|---|---|---|---|---|---|---|
| All events | 9,501 | 2,298 | 35,304,969 | 29 | 1.2307 | -0.0004 (0.0003) | -0.0000 (0.0005) | +0.0011 (0.0012) | -0.0003 (0.0003) |
| **One Nation excluded** | 791 | 791 | 4,368,364 | 17 | 1.2658 | **-0.0031 (0.0024)** | -0.0011 (0.0035) | +0.0058 (0.0072) | -0.0024 (0.0026) |
| ... exactly two left | 209 | 209 | 1,965,134 | 14 | 0.9357 | -0.0025 (0.0025) | -0.0006 (0.0037) | +0.0042 (0.0055) | -0.0017 (0.0026) |
| ... Labor and the Coalition left | 206 | 206 | 1,941,367 | 14 | 0.9347 | -0.0025 (0.0025) | -0.0005 (0.0037) | +0.0041 (0.0054) | -0.0017 (0.0026) |
| ... three or more left | 582 | 582 | 2,403,230 | 17 | 1.5357 | -0.0053 (0.0035) | -0.0029 (0.0058) | +0.0072 (0.0145) | -0.0046 (0.0036) |
| One Nation among the survivors | 2,220 | 751 | 5,060,425 | 17 | 1.8592 | 0 | 0 | 0 | 0 |

The slices these rows cannot touch moved by exactly 0, as they must.

## 4c. The rule

| Clause | e1 | Verdict |
|---|---|---|
| 1 One Nation excluded, not worse than SHIPPED by more than 1 SE | +0.0039 (SE 0.0052) | PASS |
| 2 One Nation excluded, better than d2 by more than 1 SE | -0.0031 (SE 0.0024) | PASS (1.3 SE) |
| 3 Guards against SHIPPED: One Nation among the survivors; all matched events | -0.0153 (0.0070); -0.0017 (0.0017) | PASS |
| 3 Guard against d2: all events | -0.0004 (SE 0.0003) | PASS |
| 4 Leave one election out on clause 2 | weakest without wa2017: -0.0008 (SE 0.0009) | **FAIL** |
| 4 No election worse than d2 by more than 2 own SE | fed2022 +0.0008 (own SE 0.0002), wa2025 +0.0004 (own SE 0.0001) | **FAIL** (both moves are under 0.001 bits) |

- Clause 2's gain rests on one election: without wa2017 it is inside 1 SE. So the reading the amendment set out for
  this case applies in part: **e1 matches what ships on One Nation's own exclusions, but the evidence that the Senate
  rows are what did it is one election deep.**
- The unacceptable-win checks: the gain does not appear only at weight 64 (it is largest at 4 and gone by 64); no
  other slice moved.

## 4d. Victoria 2026 (reported only; never fitted; nothing changed after reading it)

Share of the excluded class's votes to the first-named survivor. Supported range = from the counted two-candidate
totals, with the seats and votes it rests on (Pete's correction; the booth-fit figures in Results 1 and 3 are not
measurements). Shipped = what ships now, mean over 88 seats, from the pre-election first preferences. Senate = the
fed2025 Victorian row. Then the model alone at each setting.

| Cell | Supported range | Rests on | Shipped now | Senate row | c11 | d2 | **e1** | e2 | e3 |
|---|---|---|---|---|---|---|---|---|---|
| Labor out: Coalition over One Nation | 83 to 95% | 14 seats, about 50,000 votes | 72.0% | 74.5% | 62.4% | 73.6% | **73.6%** | 73.6% | 73.6% |
| Greens out: Coalition over One Nation | 85 to 97% | 14 seats, about 46,000 votes | 72.3% | 84.6% | 62.3% | 83.8% | **83.8%** | 83.8% | 83.8% |
| Coalition out: Labor over One Nation | 9 to 40% (weak) | 5 seats, about 36,000 votes | 27.4% | 26.5% | 36.6% | 26.2% | **26.2%** | 26.2% | 26.2% |
| One Nation out: Labor over the Coalition | about 10 to 15% | 47 seats, about 285,000 votes | 26.5% | 21.2% | 31.9% | 31.9% | **29.4%** | 25.7% | 22.8% |

Pooled counted figures (Pete): everyone else 81.6% to the Coalition in Coalition v One Nation seats; 44.4% to Labor
in Labor v Coalition seats.

- Against the ranges: no setting and not the shipped flows reach the Labor-out range (83 to 95); e1 at 83.8 is just
  under the Greens-out range where shipped is 72.3; every figure is inside the weak Coalition-out range; **on the
  cell with by far the most votes behind it (One Nation out, 47 seats, 285,000 votes, 10 to 15%) everything is too
  high for Labor: shipped 26.5, e1 29.4, and the Senate papers themselves say 21.2.**
- So on that cell e1 is still WORSE than shipped (29.4 against 26.5). The rows moved it 2.5 points; it takes weight
  16 to pass shipped (25.7) and weight 64 to approach the Senate figure (22.8), and on history those weights are no
  better (16) or worse (64). The Senate papers cannot reach 10 to 15% at any weight.

## 4e. Seat screen, AEF-7: NOT RUN (memory)

The e1 screen was started at 10:54pm (own `AUSPOL_QUICK_DIR`, one slot) and I stopped it myself two minutes later,
during its first federal harness run: available memory fell to 1,222 MB, under the 1,500 MB floor set for tonight
(kernel pool leak; with nothing of mine running the machine had 2.3 to 2.7 GB free, and one harness run takes about
1.2 GB of that). Only the process tree I started was stopped; the live night loop logged its 10:48pm cycle and was
not touched. No seat result exists for e1.

To run it when memory allows (about 30 minutes at one slot):

```
$env:AUSPOL_QUICK_DIR = "$env:TEMP\auspol-quickarm-ranking"
Rscript scripts/quick_arm.R "AUSPOL_FLOW_RANKING=all AUSPOL_FLOW_RANKING_SET=e1 AUSPOL_XGB_FLOWS=0 AUSPOL_FLOW_TF=0 AUSPOL_FLOW_MODEL_TAG=none AUSPOL_ONP_FLOW_SENATE_SHARED=0" --slots=1
```

What can be said without it: e1 differs from d2 only in One Nation's own exclusions, and d2's screen against the same
shipped configuration was a tie (+0.0004, SE 0.0016; Result 3d). One Nation is excluded before the final two mostly
in seats it does not win, so a large seat-level move from these rows would be a surprise; that is an expectation, not
a measurement.

## 4f. Verdict

- **Flow level, against what ships now: e1 matches or beats it on every slice** (clauses 1 and 3 pass). The One
  Nation-excluded gap that failed in Result 3 is now inside 1 SE (+0.0039, SE 0.0052; 715 seats, 4.3 million votes),
  though still on the wrong side of zero. One Nation among the survivors stays ahead by 2.2 SE (701 seats, 5.0 million
  votes).
- **Against d2**: better on One Nation's own exclusions by 1.3 SE, but that rests on one election (leave-one-out
  fails without wa2017).
- **Victoria**: three cells as d2 (at or above shipped, short of the supported ranges on Labor-out); on the cell with
  the most votes behind it, One Nation out, e1 is 29.4% against shipped 26.5% and a supported range of 10 to 15%:
  still worse than what ships.
- **Seats: not measured.** The amendment's ship test needs the seat screen better than shipped by more than 1 SE, so
  **there is no ship recommendation, and none can be made tonight.** `AUSPOL_FLOW_RANKING` stays "0",
  `AUSPOL_FLOW_RANKING_SET` "c11".
- **What I would expect and cannot confirm**: a seat-level tie, like c11 and d2 before it. Three settings of this
  model have now tied the shipped stack on seats while beating it on One Nation-alive flows; the route to a seat-level
  gain is more likely the model as the base under the trees (seat information comes back in) than another Senate row.
- **The Victorian One Nation-out cell is not a Senate problem**: the Senate papers say 21%, the count says 10 to 15%,
  history says about 32%. Only an election-level shift (the 30 Nov shift-updater line) or Victoria's own count entering
  the history for later elections moves that; neither is this model's job.

Checks for amendment 2 (commit 3132e4db), 1 Dec 11pm: NOT fully run. `scripts/check_like_ci.R` was started under a memory guard
and stopped itself at 1,399 MB available (floor 1,500). What did run: `tests/testthat/test-flow-ranking.R`, 96 passed, 0
failed (twice: before the commit, and again under the guard); `devtools::document()` before the commit. The new log codes
(FRK4, FRU0 to FRU5) were checked by grep to be unused elsewhere; the collision test itself was not rerun. The last full
pass (exit 0) was on the tree of 15175e61.
