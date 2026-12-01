# Booth-by-booth flow projection: hide-and-predict result (2 Dec 2026)

Status as at 2 Dec 2026: done. No arm ships; no switch built.
Pre-registration (with amendments): [plans/prereg-booth-flow-projection-2026-12-02.md](../plans/prereg-booth-flow-projection-2026-12-02.md).

## Answer

Projecting each unseen booth's preference flow from the seen booths does not beat what the model does now.

- **B, the seat's own flow by vote type** (the core of the idea): worse than the shipped formula in every design.
  It is +0.071 points pooled on the masked replay (SE 0.031) and worse in the under-30% bin in both designs. It
  over-reads small, unrepresentative units. In Benambra at 9:28pm, the mobile early centre's 163 votes went 70% to
  one side, and B carried that onto EVC 1 and EVC 2's 8,000 others' votes. A sampling-only standard error cannot
  see that the mobile centre is a different kind of voter.
- **C, neighbour booths by this year's first-preference profile**: a consistent but tiny gain over A1 in every
  design (0.009 to 0.017 points). It passes the rule against A1 only on the masked replay. Against what ships (M)
  it fails on both prereg'd designs: +0.018 masked, worse under 30%; -0.023 (SE 0.033) as published.
- **D = B + C**: worse than M on the masked replay (+0.061, SE 0.031). No pass anywhere.
- **The 3CP half (two seats, tiny)**: every approach puts Labor third at every checkpoint in Ivanhoe and
  Williamstown, as the workbook does. The 3CP to 2CP step has no truth: Ivanhoe's by-booth 2CP page holds the VEC's
  indicative Labor v Liberal pair, not the 3CP top two (Liberal v Greens), and Williamstown has no published 2CP pair.

## Side findings (not what was asked; recorded so they are not lost)

1. **The shipped vote-type offsets (NTO2) are close to a no-op.** They are re-mixed over the counted units' own
   type mix, which undoes them. M against A0 is -0.001 points pooled on the masked replay (SE 0.001).
2. **When the 2CP count lags the first-preference count by vote type, the offsets hurt.** On the as-published
   pages (2CP frozen at under 2% while first preferences ran on), M is 0.142 points worse than A0, which has the
   offsets off (SE 0.053). The live model used the VEC seat totals there from 10:30pm 28 Nov, so this did not reach
   the published number after that.
3. **Cross-seat type offsets estimated early in the night are noise.** Labor v Liberal's early-vote offset read
   +0.095 at 8:29pm, from a few mobile centres, and -0.052 by Sunday. Applying them to the unseen early votes (A1)
   costs 0.52 points in the under-30% bin of the masked replay (SE 0.08).

## Two-candidate tables

MAE is the mean absolute error of the seat's final two-candidate share, in points (lower is better). `d_X` is the
mean paired difference in absolute error, arm X minus M (the shipped formula), with the SE clustered on seat in
brackets (negative = arm better). First preferences of unseen votes are the ORACLE: each unit's latest count. That
isolates the flow step. Unseen votes are two-candidate votes still to come, summed over seat-snapshots.

The model's own per-booth first-preference projection was NOT run. It needs the night state re-run per snapshot,
and the loop's booth projection is not callable per unit from the saved pages without that. So there is no
"model-projected" column.

### Masked replay (units hidden in the order their first preferences were counted; 86 seats, 644 seat-snapshots)

| bin (% of seat counted) | seats | seat-snapshots | unseen votes | MAE M | MAE A0 | MAE A1 | MAE B | MAE C | MAE D |
|---|---|---|---|---|---|---|---|---|---|
| under 30 | 77 | 149 | 4,194,887 | 1.896 | 1.896 | 2.419 | 2.494 | 2.390 | 2.464 |
| 30-60 | 66 | 115 | 2,219,378 | 1.376 | 1.376 | 1.122 | 1.266 | 1.116 | 1.259 |
| 60-85 | 56 | 132 | 963,644 | 0.581 | 0.580 | 0.540 | 0.551 | 0.538 | 0.546 |
| 85+ | 62 | 248 | 854,645 | 0.327 | 0.325 | 0.220 | 0.218 | 0.220 | 0.218 |
| pooled | 86 | 644 | 8,232,554 | 0.929 | 0.929 | 0.956 | 1.000 | 0.947 | 0.991 |

Paired difference against M, in points (SE); negative is better:

| bin | d_A0 | d_A1 | d_B | d_C | d_D |
|---|---|---|---|---|---|
| under 30 | +0.000 (0.000) | +0.523 (0.082) | +0.598 (0.098) | +0.494 (0.082) | +0.568 (0.099) |
| 30-60 | +0.000 (0.000) | -0.254 (0.062) | -0.110 (0.092) | -0.260 (0.060) | -0.117 (0.092) |
| 60-85 | -0.001 (0.001) | -0.040 (0.080) | -0.029 (0.080) | -0.043 (0.080) | -0.035 (0.080) |
| 85+ | -0.002 (0.002) | -0.107 (0.027) | -0.109 (0.027) | -0.107 (0.027) | -0.109 (0.027) |
| pooled | -0.001 (0.001) | +0.026 (0.026) | +0.071 (0.031) | +0.018 (0.026) | +0.061 (0.031) |

```
Rscript scripts/night_side/what_swung/booth_flow_parse.R <dir>      # once: 10 snapshots -> CSVs (~40 s each)
Rscript scripts/night_side/what_swung/booth_flow_score.R <dir> masked
```

### As published (seen = units with by-booth 2CP votes at the snapshot; 84 seats, 461 seat-snapshots)

| bin | seats | seat-snapshots | unseen votes | MAE M | MAE A0 | MAE A1 | MAE B | MAE C | MAE D |
|---|---|---|---|---|---|---|---|---|---|
| under 30 | 47 | 252 | 9,006,720 | 2.910 | 2.718 | 2.947 | 2.963 | 2.923 | 2.939 |
| 30-60 | 17 | 33 | 513,505 | 1.430 | 1.032 | 1.296 | 1.403 | 1.246 | 1.349 |
| 60-85 | 9 | 16 | 98,645 | 0.679 | 0.708 | 0.616 | 0.801 | 0.622 | 0.807 |
| 85+ | 71 | 160 | 186,873 | 0.268 | 0.241 | 0.228 | 0.240 | 0.225 | 0.238 |
| pooled | 84 | 461 | 9,805,743 | 1.810 | 1.668 | 1.804 | 1.831 | 1.787 | 1.814 |

Paired difference against M, in points (SE); negative is better:

| bin | d_A0 | d_A1 | d_B | d_C | d_D |
|---|---|---|---|---|---|
| under 30 | -0.193 (0.098) | +0.037 (0.048) | +0.053 (0.049) | +0.013 (0.052) | +0.029 (0.053) |
| 30-60 | -0.399 (0.292) | -0.134 (0.134) | -0.028 (0.188) | -0.184 (0.135) | -0.081 (0.184) |
| 60-85 | +0.029 (0.142) | -0.063 (0.080) | +0.121 (0.162) | -0.057 (0.084) | +0.127 (0.163) |
| 85+ | -0.028 (0.037) | -0.041 (0.036) | -0.028 (0.040) | -0.043 (0.036) | -0.030 (0.040) |
| pooled | -0.142 (0.053) | -0.006 (0.031) | +0.021 (0.033) | -0.023 (0.033) | +0.004 (0.035) |

```
Rscript scripts/night_side/what_swung/booth_flow_score.R <dir> pages
```

The six frozen-page snapshots (28 Nov 8:29pm to 30 Nov 8am) hold the same 2CP count. With five of the six removed
(post hoc, amendment 4), A1 (-0.053, SE 0.029) and C (-0.066, SE 0.030) pass against M. The prereg'd reading and
the masked replay both refuse them.

## Decision-rule verdicts

Rule: pooled MAE better than the baseline by more than 1 SE, and no counted-% bin worse by more than 1 SE.

| arm | as published (prereg) v M | masked replay v M | as published v A1 | masked v A1 |
|---|---|---|---|---|
| A0 (one seat flow, offsets off) | PASSES -0.142 (0.053) | fails -0.001, under 30 worse | fails, 85+ worse | fails |
| A1 | fails -0.006 (0.031) | fails +0.026 | baseline | baseline |
| B | fails +0.021 | fails +0.071, under 30 worse | fails +0.027, under 30 worse | fails +0.044 |
| C | fails -0.023 (0.033) | fails +0.018, under 30 worse | fails -0.017, 60-85 worse | PASSES -0.009 (0.004) |
| D | fails +0.004 | fails +0.061 | fails | fails |

```
Rscript scripts/night_side/what_swung/booth_flow_verdict.R <dir>    # reads the scorer's score-pages.csv, score-masked.csv
```

A0's pass is not a booth-level arm. It is the shipped formula with `NIGHT_TCP_TYPE_OFFSET=0`, and it passes only
in the frozen-pages regime, which the seat totals path covered live. On the masked replay it is identical to M. It
is recorded as side finding 2, not as a ship.

C's masked pass against A1 is 0.009 points of two-candidate share. That is too small to change a seat's
probability, and it fails against what ships. The composition check in the prereg's unacceptability clause was
not run, because nothing reached shipping.

## Dry run

The planted +0.10 flow on postal and early votes in 43 seats was masked-replayed. The slope of the prediction's
shift on the truth's shift (1 = fully recovered):

| M | A0 | A1 | B | C | D |
|---|---|---|---|---|---|
| 0.553 | 0.554 | 0.705 | 0.738 | 0.704 | 0.737 |

B moves the right way and recovers the most, but only 74%. A planted seat's unseen early votes get its own gap only
once that seat has an early centre 90% counted, and the big EVC piles finish last. The instrument works. The ceiling
on B is how little of each seat's early count is complete early.

## The three-candidate seats (2 seats: description, not a decision)

The truth is the VEC 3CP workbooks (printed 1 Dec 9pm). Seen order is when each unit's first preferences first
appeared (`C:/night28/booth-seen.csv`); the 3CP recount's own order is not archived. Of the workbook units, 22 of
24 (Ivanhoe) and 27 of 29 (Williamstown) join by name; MAV and Provisional do not and are left out.

The next table gives the MAE of the three 3CP shares, in points (lower is better), and the gap between second and
third. Every row puts Labor third, which is correct in both seats.

| seat | counted | unseen votes | A0 seat-wide | B by type | C neighbour | 2nd-3rd gap (A0) |
|---|---|---|---|---|---|---|
| Ivanhoe | 14% | 26,325 | 0.974 | 0.974 | 0.960 | 3.54 |
| Ivanhoe | 27% | 22,386 | 1.003 | 1.003 | 0.975 | 3.49 |
| Ivanhoe | 42% | 17,869 | 0.572 | 1.087 | 0.468 | 3.13 |
| Ivanhoe | 68% | 9,946 | 0.299 | 0.245 | 0.253 | 3.17 |
| Williamstown | 15% | 22,886 | 1.479 | 0.393 | 1.438 | 8.03 |
| Williamstown | 25% | 20,139 | 1.820 | 0.520 | 1.760 | 8.76 |
| Williamstown | 42% | 15,531 | 0.643 | 0.195 | 0.524 | 6.96 |
| Williamstown | 68% | 8,700 | 0.145 | 0.321 | 0.224 | 6.04 |
| Williamstown | 79% | 5,794 | 0.125 | 0.458 | 0.125 | 6.19 |

```
Rscript scripts/night_side/what_swung/booth_flow_3cp.R <dir>
```

By-type helps Williamstown early and hurts Ivanhoe at 42% and Williamstown late. Two seats cannot separate that
from noise.

The 3CP to 2CP half is unscoreable. Both seats' 3CP top two are Liberal v Greens. Ivanhoe's by-booth 2CP page holds
the VEC's election-night indicative pair (Labor 64.71 v Liberal 35.29), and Williamstown's has no pair. There is no
count of how Labor's votes split between Liberal and Greens to score against.

## Limits

- Truth is the latest snapshot (2 Dec 10:21am, about 90% counted), not a certified final count.
- Oracle first preferences throughout. The ranking is about the flow step only.
- Masked replay: piles count as seen only at 90%, so postal votes are almost never seen. B's postal lane is untested
  there; on the as-published pages postal is seen from 30 Nov 8pm.
