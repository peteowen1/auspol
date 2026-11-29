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

## Still to build, in order

1. Thin-cell baseline blend, fitted time-forward, weights by cell type and count (Pete's call 2).
2. Party-pull pooling of pair shifts (call 1).
3. The shift updater on the night: logit shift per pair, prior from step above (tau per pair, heavy tails), carried
   value from the same jurisdiction at 0.47, updated from counted seat totals.
4. Wire into `fit_seats_full.R` and the six harnesses behind one switch; screen on AEF-7, ship on all 22.
