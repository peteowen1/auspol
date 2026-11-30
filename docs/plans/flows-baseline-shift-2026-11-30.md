# Preference flows as baseline + election shift (plan, 30 Nov 2026)

## Rules this work must never break

1. **Time-forward only.** Every baseline, blend weight, prior spread and carry-over fraction used to forecast election E
   is fitted on elections before E's polling day. Leave-one-out is not time-forward (CLAUDE.md, leakage).
2. **No cliffs.** Thin cells shrink toward the blend by their contest and vote count; shifts shrink toward zero (or the
   carried value) by how much is counted. No `min_n` switch-on point.
3. **One code path** for the forecast (`fit_seats_full.R`, all six harnesses) and the night model, behind one switch in
   `scripts/published_flags.R`, off until measured on all 22 pairs.

## What Pete decided (walk, 30 Nov ~7:30am; AskUserQuestion)

- Flow for excluded party X between surviving pair A v B = **baseline + this election's shift for A v B**, on the logit
  scale, applied at EVERY exclusion where A and B both survive, not only between the final two.
- **Shift per pair, shrunk toward a party-pull model** (one pull per party per election; pair shift = gap in pulls).
  Pulls alone fail on vic2026: they imply +0.54 for Coalition v One Nation against +1.35 measured.
- **Thin-cell baseline**: a fitted blend of the direct past cell, drop-and-rescale, and iteration through the third
  party, with weights allowed to depend on the cell type (how early the exclusion, which party, how many votes flow) and
  contest count. Pete: early exclusions (e.g. Greens to One Nation) may be "less predictive voters"; test it.
- **Carry part of an election's shift into the next forecast**, the fraction measured from consecutive elections.

## Measurement 1 and 2 (done 30 Nov, `scripts/flow_shift_history.R`)

32 elections, 40,616 transfer rows, 30,006 pair events with an earlier-elections baseline. Shift = vote-weighted mean of
(event logit - baseline logit), baseline = same excluded party, pair and survivor count (2, 3, 4+) pooled over EARLIER
elections. Output: `C:/night28/swung/flowshift/flow-shift-history-tf.csv` (147 election x pair rows on 3+ seats).

| Pair | Elections | Spread of true shift (tau, logit) | Largest |
|---|---|---|---|
| Labor v Coalition | 31 | 0.21 | nt2016 +0.53 |
| Labor v Greens | 31 | 0.27 | vic2010 +0.78 |
| Coalition v Greens | 31 | 0.27 | nsw2011 +0.75 |
| Labor v One Nation | 18 | 0.28 | nsw2019 +0.79 |
| Coalition v One Nation | 18 | 0.33 | fed2016 -1.04 |
| Greens v One Nation | 18 | 0.43 | fed2013 -0.86 |

Carry-over (slope of shift on the same pair's previous shift, precision-weighted): **previous election in the same place
0.47 (se 0.07, 108 pairs, r 0.45)**; previous election anywhere 0.16 (se 0.08, 141 pairs, r 0.21).

What it says:
- **vic2026's Coalition v One Nation shift (+1.35) is about four times the usual spread** and bigger than any of the 18
  past elections. A prior sized from history would have let the count move it only slowly; the night model needs the
  prior wide enough, or heavy-tailed, so a shift this size is reached within the first few counted seats.
- **Carry-over is real within a jurisdiction (about half), weak across.** For NSW 2027 the carried value comes from
  nsw2023, not from Victoria. Recent federal Coalition v One Nation shifts ran the OTHER way (fed2022 -0.82, fed2025
  -0.50), so carrying across jurisdictions would have pointed vic2026 the wrong way.

## Carry-over with both sources in one regression (Pete, 30 Nov ~8:30am: "use both and weight accordingly")

`scripts/flow_shift_carry.R`, 147 election x pair rows, scored time-forward (each election from a fit on earlier ones),
error of the predicted shift on the logit scale, precision-weighted; lower is better.

| Carry from | Error | Change v same place only (per election, SE) |
|---|---|---|
| Nothing (shift starts at 0) | 0.294 | |
| Same place only | 0.261 | |
| Elsewhere, last 3 years only | 0.285 | |
| **Same place + elsewhere last 3 years** | **0.257** | -0.0036 (0.0032), better in 17 of 28 |
| Same place + elsewhere latest single election | 0.263 | -0.0008 (0.0024), 18 of 28 |
| All three | 0.266 | -0.0027 (0.0055), 13 of 28 |

**Adopted: both, weights fitted: 0.43 x same place previous + 0.23 x vote-weighted mean of the pair's shifts elsewhere
in the 3 years before.** The gain over same-place-only is within one SE; it goes in on Pete's call, and the weights
are refitted time-forward at every target so the data can move them. The single latest elsewhere election adds nothing
once the 3-year mean is in (fitted -0.06).

## Step 3 prototype: the shift through the count, replayed on vic2026 (30 Nov ~8:45am)

`scripts/night_side/what_swung/shift_replay.py`, 293 saved fetches. Prior: Student t (3 df), centre = carried value,
scale = the pair's historical spread. Coalition v One Nation carried -0.20 (vic2022 -0.23, elsewhere -0.42: the wrong
way). It still reached the final-count answer (+1.35) early:

| Time 28 Nov | Seats counted for the pair | Shift (90% interval) | Labor voters to the Coalition |
|---|---|---|---|
| 6:28pm | 0 | -0.19 (-0.96 to +0.57) | 57% |
| 7:01pm | 8 | +0.47 (+0.21 to +0.75) | 72% |
| 7:31pm | 11 | +1.10 (+0.93 to +1.29) | 83% |
| 7:59pm | 13 | +1.59 (+1.39 to +1.81) | 89% |
| 10:30pm | 15 | +1.32 (+1.17 to +1.48) | 86% |
| 8:58pm 29 Nov | 15 | +1.33 (+1.18 to +1.49) | 86% |

The live model held the history figure (about 45% to the Coalition) until 10:29pm.
**Fault to fix before building it in: the early intervals are too narrow.** Labor v Coalition read -0.59 (-0.69 to
-0.49) at 7:31pm and -0.09 at 7:59pm. Before seat totals existed, the two-candidate share came from the booths that had
a two-candidate count while the first preferences came from every counted booth, so the two describe different
voters; and the first booths in are not typical. The per-seat spread (1.5 points) needs to be larger early, or the
first preferences matched to the same booths as the two-candidate count.

### Fault fixed: booth-matched counts (30 Nov ~10:05am)

`booth_matched.R` (77 fetches to 10:30pm 28 Nov) gives first preferences from ONLY the voting centres with a
two-candidate count; `shift_replay.py` uses them before seat totals existed (`MATCHED=0` reproduces the prototype).
How often the 90% range held the final shift (fetches before 10:29pm with any counted seat for the pair; aim 90%):

| Pair | Unmatched | Booth-matched |
|---|---|---|
| Coalition v One Nation | 9 of 69 | 62 of 62 |
| Labor v Coalition | 9 of 62 | 36 of 59 |
| Labor v Greens | 16 of 60 | 52 of 52 |
| Labor v One Nation | 38 of 54 | 49 of 49 |
| All | 29% | 90% |

Coalition v One Nation is now +1.31 (+1.05 to +1.59) at 7:31pm and +1.35 from 7:59pm (final +1.32 to +1.35).
Labor v Coalition is still too sure early (61%): the first booths in are not typical; widen the per-seat spread while
few booths are in, before building it in.

## Step 3 built: `flow_shift` switch in the night model (30 Nov 10:45am, OFF by default)

`R/night_flow_shift.R` + `night_run_update(flow_shift=)` (on with `NIGHT_FLOW_SHIFT=1`); tests
`tests/testthat/test-night-flow-shift.R`. Replayed on all 47 saved fetches (6:12pm 28 Nov to 9:04pm 29 Nov) from the
ORIGINAL pre-election state, no hand edit (`replay70/replay_fs.sh`, `compare_fs.py`; 0 failures). Score: per fetch, the
sum over seats of -log(chance given to the live model's 30 Nov favourite), averaged over the 46 fetches all three have
(lower is better; the reference is itself a flow-corrected model, so this flatters both corrected versions):

| Version | Mean score |
|---|---|
| Published on the night | 32.0 |
| Today's code, Coalition v One Nation set to 70/30 by hand | 14.1 |
| Today's code, flow_shift on, no hand edit | 14.1 |

From 6:46pm 28 Nov the switch matches the hand edit. Final fetch: switch 74/4/9/1, hand 74/5/8/1. Disagreement with the
live model at the end: Williamstown (switch Greens 67%; live Labor 90%) and Murray Plains (switch more sure). The
Williamstown flip comes from the Labor v Greens shift (-0.57 from 7 inner-city seats, mostly Liberal voters'
preferences) being applied to Socialist, independent and West Party votes: the case for per-party deviations (Pete's
party-pull call). Not yet built: early per-seat spread fitted on past elections, party pulls, the forecast-pipeline
side. Not merged; not live.

### Party pulls (`NIGHT_FLOW_SHIFT=pulls`) replayed, 30 Nov 1pm: WORSE than the pair version

Every third fetch (16), same score as above (lower is better): pulls 22.3, pair 16.0, hand 70/30 15.0. Pulls found One
Nation -1.12 and Greens +0.54 (Labor 0) and no class departure over 0.2, so the Greens' pull from the inner-city Labor v
Greens seats reached every seat with Labor and the Greens alive: Greens favourites 9-12 (pair 9-11, live model 8) and
Williamstown Greens 92-96% (pair 64-93%, live model Labor 90%). The data cannot tell "every voter shifted" from "only
Liberal voters shifted" where Liberal voters supply most of the preferences, and the class departures, shrunk to 0,
lose that argument. Kept OFF; the pair version stays the candidate. What would settle Williamstown: the VEC's full
distributions (Socialist and independent preferences counted separately), or how-to-vote cards for those candidates.

## Step 1 result: thin-cell baseline blend (30 Nov ~8:45am, `scripts/flow_baseline_blend.py`, 47 s)

10,920 exclusion events, 29 target elections wa2005 to sa2026, each predicted from earlier elections only; settings chosen
per cell type (survivors 2/3/4+ x major/minor excluded party) on earlier targets only. Score: vote-weighted
cross-entropy of where the excluded votes actually went (bits per vote, lower is better), per-election mean change
against the INCUMBENT, which is an approximation of the cell table with its 3-event cliff (`build_flow_matrix()` style),
NOT the production XGBoost flow trees.

| Arm (nested, time-forward) | Bits per vote | Change v incumbent (SE), better in |
|---|---|---|
| Incumbent (direct if 3+ events, else rescale, else pooled) | 1.2475 | |
| Equal weights, shrink instead of the cliff, rescale only | 1.2461 | -0.0020 (0.0006), 23 of 29 |
| Equal weights, shrink, rescale + iterate | 1.2461 | -0.0020 (0.0006), 20 of 29 |
| Weights fitted (votes^a, 4-year half-life, same-place x3), rescale only | 1.2403 | -0.0054 (0.0014), 21 of 29 |
| Weights fitted, iterate only | 1.2409 | -0.0054 (0.0014), 21 of 29 |
| Everything fitted | 1.2412 | -0.0051 (0.0014), 21 of 29 |
| Everything fitted, no recency decay | 1.2458 | -0.0035 (0.0013), 18 of 29 |

- **Iteration against rescaling: no measurable difference** on 29 elections, either alone or blended.
- **What does help: shrinking thin cells instead of the 3-event cliff, recent elections weighted more (half-life ~4
  years chosen everywhere), the same jurisdiction weighted ~3x, and votes^0.5 rather than full vote weighting.**
- Sizes are small: share error 10.89 -> 10.71 points overall; on thin cells (5% of votes) 18.05 -> 17.46.
- Early exclusions are far noisier, as Pete guessed: share error ~19 points with 4+ survivors against ~7 with 2.
- Open: the production flow is the XGBoost trees on top of the cell table (`AUSPOL_XGB_FLOWS=1`, time-forward rate
  features). The real test is the trees retrained with this baseline under them, scored the same way. Not run.

## Still to build, in order

1. Thin-cell baseline blend, fitted time-forward, weights by cell type and count (Pete's call 2).
2. Party-pull pooling of pair shifts (call 1).
3. The shift updater on the night: logit shift per pair, prior from step above (tau per pair, heavy tails), carried
   value from the same jurisdiction at 0.47, updated from counted seat totals.
4. Wire into `fit_seats_full.R` and the six harnesses behind one switch; screen on AEF-7, ship on all 22.
