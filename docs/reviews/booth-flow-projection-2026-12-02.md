# Booth-by-booth flow projection: hide-and-predict result (2 Dec 2026)

Status as at 2 Dec 2026: done. No booth-level arm ships; no switch built. One question is open for Pete (see the end).
Pre-registration (with amendments): [plans/prereg-booth-flow-projection-2026-12-02.md](../plans/prereg-booth-flow-projection-2026-12-02.md).

## Answer

Projecting each unseen booth's preference flow from the seen booths adds nothing measurable over one seat-wide flow.

- **C, neighbour booths by this year's first-preference profile**: the same small gain over A1 in every design,
  0.009 to 0.017 points of two-candidate share. Against the model's own function (`night_tcp_obs()`), on the
  published pages it passes the pooled rule (-0.053, SE 0.036). But 85% of that gain comes from seats 85%+ counted,
  and it is worse under 30% (+0.020). The prereg's unacceptability clause ("only appears at 85%+ counted") refuses
  it. On the masked replay C barely acts once a seat is past 60%: 25 of 132 seat-snapshots in the 60-85 bin, 14 of
  248 at 85%+.
- **B, the seat's own flow by vote type** (the core of the by-type idea): not shown to help, and its main lane was
  barely tested.
  - B acts in 11 of 252 under-30% seat-snapshots on the pages and 21 of 149 on the masked replay. Postal piles are
    never 90% counted before the end, so on the masked replay B's postal lane never runs.
  - Where it acts it over-reads small, unusual units. In Benambra at 9:28pm the mobile early centre's 163 votes went
    70% to one side, and B carried that onto EVC 1 and EVC 2's 8,000 others' votes. That is a known defect: B's
    standard error is sampling only, while `night_tcp_obs()` uses the spread between units.
  - What B was NOT given: a between-unit variance, and a way to separate mobile centres and "Other early votes" from
    the early-voting centres. A B2 with between-unit variance is a to-do, not a result.
- **D = B + C**: no better than C alone anywhere.
- **The 3CP seats (two seats, tiny)**: every approach puts Labor third at every checkpoint in Ivanhoe and
  Williamstown. The 3CP-to-2CP step has no truth to score against (details below).

What does beat the model's function on the published pages is shared by every arm, including A0, which has no
booth-level flow at all. Keeping each counted unit's own count and projecting only the unseen votes is about 0.12
points better at 85%+ counted (SE 0.04) than applying one flow to the seat's whole first preferences. That is the
"add everything up" half of Pete's idea, and it does not need booth-level flows. It is the open question at the end.

## What exists at booth level today (read from dev 61ea03b2)

- Booth-level PROJECTION exists for first preferences only. Lane F (booth-knn `10,1,10,2`) gives each uncounted
  booth its swing from the counted booths most like it at the reference election. Lane E (`R/night_booth_history.R`)
  adds each booth's history.
- Booth-level FLOW is READ, never projected. `night_tcp_obs()` reads one flow per counted unit (booth, or vote
  type), pools them into ONE seat flow, adds cross-seat vote-type offsets re-mixed over the counted units' types
  (NTO2), and applies that flow to the seat's projected first preferences as a whole.
  - `R/flow_census.R` fits booth flows from Census profiles, but only pre-election scripts call it, never the
    night path.
  - The live log (`C:/night28/run.log`, 2 Dec) shows NTO2 moving seat flows by 0.01 to 0.02 (Preston 0.340 to
    0.355, Yan Yean 0.284 to 0.261). NTS2 shows the booth-level count now kept over the VEC seat totals in 84 seats,
    because the by-booth pages have caught up.
- Three-candidate seats: `R/night_three_cp_booth.R` (take 12) re-weights COUNTED centres' splits of the others'
  votes by each centre's share of the seat's others' votes. It does not project an uncounted centre.

## Side findings (not what was asked; recorded so they are not lost)

1. **The shipped type offsets (NTO2) cost accuracy when the 2CP count lags the first-preference count.** On the
   published pages, the 2CP stayed frozen at under 2% from 28 Nov 7:48pm to 30 Nov while first preferences ran on.
   The model's function was 0.185 points worse under 30% counted than A0, which has the offsets off (SE 0.095).
   - The live model read the VEC seat totals in that period (from 10:30pm 28 Nov, per the code comments). Whether
     the seat-totals path covered every seat is NOT verified here; the run log no longer holds those cycles.
   - On the masked replay M and A0 are equal BY CONSTRUCTION: the scorer's mix there is the seen units themselves.
     That says nothing about NTO2.
2. **Cross-seat type offsets estimated early in the night are noise.** Labor v Liberal's early-vote offset read
   +0.095 at 8:29pm from a few mobile centres, and -0.052 by Sunday. Applying them to the unseen early votes (A1)
   costs 0.52 points in the under-30% bin of the masked replay (SE 0.08).

## Baselines

- **Mm**: `night_tcp_obs()` itself, called with the snapshot's pages and oracle first preferences
  (`booth_flow_m_check.R`), seat totals off. It is scored on the published-pages design only. It needs real pages
  at each snapshot, and the masked replay has none.
- **M**: the scorer's re-implementation of the same booth path. At 30 Nov 8pm it differs from Mm by 0.20 points mean
  absolute (82 seats, largest 1.5 in Greenvale). The two differ because Mm pools early centres into one unit and
  drops absent and provisional votes, as the live loop does.
- Neither is the published number. The published number takes this flow through `night_apply_tcp()`, combined with
  the prior's draws, flow pooling and pair calibration, and none of that is replayed here.

## Two-candidate tables

MAE is the mean absolute error of the seat's final two-candidate share, in points (lower is better).
- `d_X` is the paired difference in absolute error, arm X minus the baseline named, with the SE clustered on seat
  in brackets. Negative means the arm is better.
- First preferences of unseen votes are the ORACLE (each unit's latest count), which isolates the flow step.
- Unseen votes are two-candidate votes still to come, summed over seat-snapshots.
- The model's own per-booth first-preference projection was not attempted, so there is no "model-projected" column.

Truth is each seat's latest by-booth 2CP count, over the units it covers. Where that count covers only part of a seat
(Melbourne, about 4,900 votes), the seat is scored on that part.

### Published pages against the model's function Mm (prereg schedule: 84 seats, 461 seat-snapshots)

The six frozen-page snapshots (28 Nov 8:29pm to 30 Nov 8am) hold the same 2CP count; they are in this table as
prereg'd. 13 seats are dropped at each frozen snapshot because their counted pair differed from the final pair.

| bin (% of seat counted) | seat-snapshots | MAE Mm | MAE M | d_A0 | d_A1 | d_B | d_C | d_D |
|---|---|---|---|---|---|---|---|---|
| under 30 | 252 | 2.903 | 2.910 | -0.185 (0.095) | +0.044 (0.048) | +0.060 (0.048) | +0.020 (0.053) | +0.036 (0.052) |
| 30-60 | 33 | 1.337 | 1.430 | -0.305 (0.277) | -0.041 (0.144) | +0.066 (0.200) | -0.091 (0.142) | +0.012 (0.193) |
| 60-85 | 16 | 0.977 | 0.679 | -0.269 (0.261) | -0.361 (0.206) | -0.176 (0.245) | -0.355 (0.204) | -0.170 (0.242) |
| 85+ | 160 | 0.355 | 0.268 | -0.115 (0.042) | -0.128 (0.042) | -0.115 (0.046) | -0.130 (0.042) | -0.117 (0.046) |
| pooled | 461 | 1.840 | 1.810 | -0.172 (0.050) | -0.036 (0.034) | -0.009 (0.035) | -0.053 (0.036) | -0.026 (0.037) |

```
Rscript scripts/night_side/what_swung/booth_flow_parse.R <dir>      # once: 10 snapshots -> CSVs (~40 s each)
Rscript scripts/night_side/what_swung/booth_flow_score.R <dir> pages
Rscript scripts/night_side/what_swung/booth_flow_m_check.R <dir>    # Mm, and the table above (BMC2)
```

The 85+ row is nearly the same for every arm, A0 included, so the 85%+ gain is the add-up, not a booth-level flow.
Seats and unseen votes per bin for this design are in the next table, which has the same seat-snapshots.

### Published pages against M (84 seats, 461 seat-snapshots)

| bin | seats | seat-snapshots | unseen votes | MAE M | MAE A0 | MAE A1 | MAE B | MAE C | MAE D |
|---|---|---|---|---|---|---|---|---|---|
| under 30 | 47 | 252 | 9,006,720 | 2.910 | 2.718 | 2.947 | 2.963 | 2.923 | 2.939 |
| 30-60 | 17 | 33 | 513,505 | 1.430 | 1.032 | 1.296 | 1.403 | 1.246 | 1.349 |
| 60-85 | 9 | 16 | 98,645 | 0.679 | 0.708 | 0.616 | 0.801 | 0.622 | 0.807 |
| 85+ | 71 | 160 | 186,873 | 0.268 | 0.241 | 0.228 | 0.240 | 0.225 | 0.238 |
| pooled | 84 | 461 | 9,805,743 | 1.810 | 1.668 | 1.804 | 1.831 | 1.787 | 1.814 |

### Masked replay against M (86 seats, 644 seat-snapshots)

Units are hidden in the order their first preferences reached 90% of their latest total. A seen unit carries its
latest 2CP count.

| bin | seats | seat-snapshots | unseen votes | MAE M | MAE A0 | MAE A1 | MAE B | MAE C | MAE D |
|---|---|---|---|---|---|---|---|---|---|
| under 30 | 77 | 149 | 4,194,887 | 1.896 | 1.896 | 2.419 | 2.494 | 2.390 | 2.464 |
| 30-60 | 66 | 115 | 2,219,378 | 1.376 | 1.376 | 1.122 | 1.266 | 1.116 | 1.259 |
| 60-85 | 56 | 132 | 963,644 | 0.581 | 0.580 | 0.540 | 0.551 | 0.538 | 0.546 |
| 85+ | 62 | 248 | 854,645 | 0.327 | 0.325 | 0.220 | 0.218 | 0.220 | 0.218 |
| pooled | 86 | 644 | 8,232,554 | 0.929 | 0.929 | 0.956 | 1.000 | 0.947 | 0.991 |

Paired difference in absolute error against M, in points (SE clustered on seat); negative means the arm is better:

| bin | d_A1 | d_B | d_C | d_D |
|---|---|---|---|---|
| under 30 | +0.523 (0.082) | +0.598 (0.098) | +0.494 (0.082) | +0.568 (0.099) |
| 30-60 | -0.254 (0.062) | -0.110 (0.092) | -0.260 (0.060) | -0.117 (0.092) |
| 60-85 | -0.040 (0.080) | -0.029 (0.080) | -0.043 (0.080) | -0.035 (0.080) |
| 85+ | -0.107 (0.027) | -0.109 (0.027) | -0.107 (0.027) | -0.109 (0.027) |
| pooled | +0.026 (0.026) | +0.071 (0.031) | +0.018 (0.026) | +0.061 (0.031) |

```
Rscript scripts/night_side/what_swung/booth_flow_score.R <dir> masked
```

### Where each arm acted (the prereg's NOT TESTED clause)

The counts are seat-snapshots where the arm changed an unseen vote's flow by more than 0.0001. A cell where the arm
acts in only a few seat-snapshots is untested there, not "no effect".

| design, bin | seat-snapshots | B acts | C acts | have unseen election-day booths |
|---|---|---|---|---|
| pages, under 30 | 252 | 11 | 118 | 252 |
| pages, 30-60 | 33 | 27 | 20 | 29 |
| pages, 60-85 | 16 | 16 | 2 | 11 |
| pages, 85+ | 160 | 158 | 77 | 124 |
| masked, under 30 | 149 | 21 | 130 | 140 |
| masked, 30-60 | 115 | 54 | 59 | 65 |
| masked, 60-85 | 132 | 87 | 25 | 26 |
| masked, 85+ | 248 | 102 | 14 | 16 |

```
Rscript scripts/night_side/what_swung/booth_flow_exposure.R <dir>
```

## Decision-rule verdicts

The rule: pooled MAE better than the baseline by more than 1 SE, and no counted-% bin worse by more than 1 SE.

| arm | pages v Mm (model function) | pages v M | masked v M | masked v A1 |
|---|---|---|---|---|
| A0 (one flow, offsets off) | passes -0.172 (0.050) | passes -0.142 (0.053) | fails (equal by construction) | fails |
| A1 | passes -0.036 (0.034) | fails -0.006 | fails +0.026, under 30 worse | baseline |
| B | fails -0.009 | fails +0.021 | fails +0.071 | fails +0.044 |
| C | passes -0.053 (0.036) | fails -0.023 | fails +0.018, under 30 worse | passes -0.009 (0.004) |
| D | fails -0.026 | fails +0.004 | fails +0.061 | fails +0.035 |

```
Rscript scripts/night_side/what_swung/booth_flow_verdict.R <dir>    # M and A1 baselines; Mm from booth_flow_m_check.R
```

Each pass is refused by a prereg'd clause:
- **A1 and C against Mm**: almost all the gain is at 85%+ counted, and both are worse under 30%. That is the
  "only appears at 85%+" clause.
- **A0 against Mm and M**: the gain comes from the six frozen-page snapshots under 30% counted (side finding 1).
  A0 is not a booth-level arm.
- **C against A1 on the masked replay**: 0.009 points, and it fails against M.

The composition check (does C survive once the unseen booth's own first-preference mix is used?) was not run,
because nothing reached shipping.

## Dry run

A +0.10 flow was planted on postal and early votes in 43 seats, then masked-replayed. The table gives the slope of
each arm's prediction shift on the truth shift (1 = fully recovered):

| M | A0 | A1 | B | C | D |
|---|---|---|---|---|---|
| 0.553 | 0.554 | 0.705 | 0.738 | 0.704 | 0.737 |

B moves the right way, but on the planted seats alone its MAE is worse than A1's (0.902 against 0.866). This dry
run does NOT show that B's instrument works. It shows that B's lane rarely gets complete early or postal piles to
learn from, and that it over-reads the small ones it does get.

## The three-candidate seats (2 seats: description, not a decision)

- **Truth**: the VEC 3CP workbooks (printed 1 Dec 9pm). These are a part-recount: 30,599 of Ivanhoe's 35,319
  first-preference votes and 26,920 of Williamstown's 37,346.
- **Seen order**: an ordinary booth counts as seen when its first preferences first appeared; a pile (postal, early
  centre) when its count stopped changing (`C:/night28/booth-seen.csv`). The first version used the pile's first
  appearance, which credited its final split to its first batch; that leak is fixed in the table below. The 3CP
  recount's own order is not archived.
- **Join**: 22 of 24 units (Ivanhoe) and 27 of 29 (Williamstown) join by name. MAV and Provisional do not and are
  left out.

The table gives the MAE of the three 3CP shares, in points (lower is better). Every row puts Labor third, which is
right in both seats. The last column is the projected gap between second and third, in points.

| seat | counted | unseen votes | A0 seat-wide | B by type | C neighbour | 2nd-3rd gap (A0) |
|---|---|---|---|---|---|---|
| Ivanhoe | 14% | 26,325 | 0.974 | 0.974 | 0.960 | 3.54 |
| Ivanhoe | 27% | 22,386 | 1.003 | 1.003 | 0.975 | 3.49 |
| Ivanhoe | 42% | 17,826 | 0.554 | 0.592 | 0.454 | 3.11 |
| Ivanhoe | 68% | 9,903 | 0.289 | 0.271 | 0.246 | 3.16 |
| Williamstown | 15% | 22,886 | 1.479 | 0.393 | 1.438 | 8.03 |
| Williamstown | 25% | 20,139 | 1.820 | 0.520 | 1.760 | 8.76 |
| Williamstown | 44% | 15,190 | 1.737 | 0.442 | 1.641 | 8.82 |
| Williamstown | 58% | 11,215 | 0.913 | 0.662 | 0.747 | 7.46 |
| Williamstown | 80% | 5,521 | 0.617 | 0.533 | 0.528 | 7.44 |

```
Rscript scripts/night_side/what_swung/booth_flow_3cp.R <dir>
```

In the three-candidate count, by-type (B) is better in Williamstown at every checkpoint (postal and early voters
there split very differently from election-day voters) and mixed in Ivanhoe. Two seats cannot separate that from
noise.

The 3CP-to-2CP half is unscoreable. Both seats' 3CP top two are Liberal v Greens. Ivanhoe's by-booth 2CP page holds
the VEC's election-night indicative pair (Labor 64.71 v Liberal 35.29), and Williamstown publishes no pair. So there
is no count of how Labor's votes split between Liberal and Greens.

## Limits

- Truth is the latest snapshot (2 Dec 10:21am, about 90% counted), not a certified final count.
- Oracle first preferences throughout, so this tests the flow step only.
- Neither baseline is the published number; see Baselines.

## Open for Pete

The add-up gain is not booth-level flows and was not pre-registered as an arm, so it was not built. It is: keep each
counted booth's own 2CP and project only the unseen votes, instead of one flow over the seat's whole first
preferences. It is worth about 0.1 points at 85%+ counted against the model's function, and it is shared by every
arm. Two options:

- A full-path replay through `night_apply_tcp()` with a pre-registered arm.
- Leave it, since at 85%+ counted 0.1 points rarely changes a call.
