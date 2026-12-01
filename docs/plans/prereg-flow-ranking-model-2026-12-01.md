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
