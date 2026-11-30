# Prereg: pollsters' preference data and upper-house ballots as pre-election flow sources (lane C, 1 Dec 2026)

Plan: `docs/plans/more-flow-data-2026-12-01.md`, sources 5 and 6. Its four rules bind this lane: general across
elections and judged time-forward on past elections only (Victoria 2026 is an after-the-fact report, never used to fit or
choose); one heavy R job at a time; nothing under `output/`, HEAD never moved, no process killed; this file committed
before the first measurement.

**Committed before any poll-implied shift or any Senate-derived order was computed.** What I had already SEEN when
writing it: the actual flow tables (`output/aec-tpp-flows.csv`, `output/flows-estimated.csv`, the anchor
`preference-estimates.csv`), about forty sample sentences from Poll Bludger posts that mention respondent-allocated
preferences, the column lists of the poll files, and the first rows of one 2016 Senate ballot file. No flow
prediction, no gap, no per-election number.

## What each source is

- **(5) Pollsters' preference data.** A poll that publishes a respondent-allocated two-party figure (respondents say
  where their preference goes) beside its primaries tells us how minor-party voters say they will split NOW, before the
  election. The gap from the last-election-flows figure is a direct reading of how flows have moved.
- **(6) Upper-house ballots.** The AEC publishes every Senate ballot paper (2016 onward). For the voters whose first
  preference is party P, the share who rank Labor above the Coalition is an individual-ballot measure of P's flow.

## Targets ("what actually happened")

- **Federal:** the AEC's official two-party flow by party class, national and by state (`output/aec-tpp-flows.csv`,
  rows `national_class` and `state_party` aggregated to class by votes). 2007-2025. Official, not estimated.
- **States:** `output/flows-estimated.csv` (the results-based estimate the flow code builds), converted to Labor's share
  of the ballots that reach a major party, `flow_alp / (100 - exhaust)`, so optional-preferential NSW (and Qld before
  2016) is on the same two-party footing as a poll. Cells weighted by `1 / max(se_flow, 1)^2` (no cut-off; noisy cells
  such as sa2026 count for little). `answer_key_available` is reported per cell.
- Classes: GRN, ONP, OTH, OTH_RIGHT, IND (the flow code's classes).

## Baselines ("today's history-only flow")

- **B-last:** the same region's flow for the class at the previous election (carry-forward).
- **B-mean5:** the method `estimate_flow()` ships, the mean of the five most recent flows for the class pooled across
  regions, using only elections whose polling day is before the target's (time-forward), from the same target tables.
- **B-fedstate** (source 6, state targets only): the AEC House flow for the class in that state at the most recent
  federal election before the state election. This is the federal-to-state borrowing a new source has to beat.

## Source 5: the test

Per poll with primaries and a respondent-allocated (RA) Labor two-party figure:
`f_ra = 100 * (RA - ALP) / (100 - ALP - LNP)` (primaries renormalised to exclude undecided): the pooled share of
minor-party voters naming Labor ahead. Last-election reading at the poll's own minor-party mix:
`f_prev = sum_c fp_c * flow_{E-1,c} / sum_c fp_c` (poll "others" mapped to the vote-weighted mean of OTH, OTH_RIGHT, IND
at E-1). **Poll shift `d = f_ra - f_prev`.** Where a poll gives only RA and last-election two-party figures (text, no
primaries), `d = 100 * (RA - PREV) / m` with `m` the minor-party share from the mean of AE's polls within 30 days.

Election shift `D` = mean of `d` over polls whose fieldwork midpoint is within the **180 days** before polling day
(secondary: whole cycle; last 60 days). Polls assigned to elections by date against `election-cycles.csv`, never by
blog category.

**Primary splitting rule (one equation, one rule):** every class moves by the same `D` flow points,
`f_hat_c = base_c + D`, clamped to [1, 99]. Secondary, reported only: the same shift on the logit scale.

Arms: **A-mean5 = B-mean5 + D** against B-mean5 (primary pair: today's method with and without the poll reading);
A-last = B-last + D against B-last (secondary).

Also reported, the one-number test that needs no splitting rule: predicted pooled shift `D` against the actual pooled
shift `D_act = sum_c V_c (flow_{E,c} - flow_{E-1,c}) / sum_c V_c` (V = class votes at E), error in points.

## Source 6: the tests

From each Senate ballot file (state x federal election, 2016-2025): for ballots whose first group is in class c, the
share ranking the Labor group above every Coalition group, among ballots that rank at least one of them (`s_c`); the
share ranking neither is reported as Senate exhaust. ATL ballots order groups; BTL ballots order groups by first
appearance of each group's candidate. Group names mapped to classes with the same party lists the flow code uses.

- **V (same election, validity only, not a forecast):** `s_c` against the House flow for that state, class and
  election. Reported: bias, MAE, correlation, n cells.
- **T-state (the pre-election use, primary for source 6):** target = state election flows. Arm **A-senate =
  s_c(state, F) + b_c(F)**, F = the latest federal election before the state election, `b_c(F)` = national House minus
  Senate gap for the class at F (House votes weighted) so the Senate supplies the pattern and the House the level.
  Compared against B-mean5 (primary) and B-fedstate, B-last (secondary). Targets: every state election with a federal
  Senate file before it and a flows-estimated row: nsw2019, nsw2023, qld2017, qld2020, qld2024, sa2018, sa2022, sa2026,
  vic2018, vic2022, wa2017, wa2021, wa2025 (13 elections).
- **T-fed (secondary):** House flow (state, c, E) for fed2019/2022/2025, arm `s_c(state, E-1) + b_c(E-1)` against
  B-last at state level (House (state, c, E-1)).

## Metrics and decision rule

Per cell (election x class): absolute error in points, and **per-vote cross-entropy**
`-[a ln p + (1 - a) ln(1 - p)]`, `a` actual and `p` predicted share to Labor, `p` clamped to [0.01, 0.99]. Within an
election, cells are averaged with weights (federal: class votes; states: `1/max(se,1)^2`). Lower is better for both.

1. **Primary:** cross-entropy, arm minus its paired baseline, mean over elections, SE = sd of per-election differences
   / sqrt(n elections). Better by more than 1 SE passes. MAE reported beside it, never a vote.
2. **Leave-one-election-out:** the primary stays better by more than 1 SE with each election dropped; each election's
   share reported.
3. **No election materially worse:** no election worse by more than 2 SE of its own paired cell differences.
4. **What makes an apparent win unacceptable (named now):** a win carried by cells whose target is an estimate the
   answer key does not support (`answer_key_available = FALSE`) while key-backed cells get worse; for source 5, a win
   that reverses sign when the pollster's own last-election figure replaces ours in `d` (the gap would then be our
   flow table, not the poll).
5. **Count first.** Source 5 will score few elections (federal mostly). **With fewer than ten scored elections the test
   cannot decide either way.** In that case I report the per-election numbers with n polls, the direction count (better
   in k of n), leave-one-out, and say plainly that it is undecided; no claim of "does not work" and no shipping claim.
   A recommendation then names what was available, what was used, and what more data would decide it.

## Victoria 2026 (report only, pre-election data only)

What each source would have said for One Nation (count: about 80% to the Coalition; our forecast 50%) and for other
minor parties (Labor about 14% of others' votes in Williamstown/Ivanhoe; history 21-22%): source 5 from Victorian
state polls with an RA figure before 28 Nov 2026; source 6 from the 2025 Victorian Senate ballots.

## AMENDMENT 1 (added before either is measured; the clauses above are unedited)

The coordinator asked (1 Dec, after the commit above) for two more upper-house readings so the test covers every state
election held. Both are added as SECONDARY source-6 arms under the same metrics and rule; neither replaces the Senate arm.

- **6b. State upper-house first preferences against lower-house ones, by district** (`output/other-upper-house-fp.csv`,
  read only: NSW 2019/2023, SA 2026, WA 2021/2025 have district rows; SA 2022 is statewide only and drops out). These
  are first preferences, not preference orders. Reading: in districts where class c ran no lower-house candidate,
  regress `share_lower(k) - share_upper(k)` on `share_upper(c)` across districts (district formal votes as weights),
  for k = Labor and Coalition; `r_c = b_ALP / (b_ALP + b_LNP)` when both slopes are positive, else not usable. It is
  "where c's voters go when c is absent from the ballot", an ecological proxy for the flow. Uses: same-election
  validity; time-forward arm `r_c` from the previous election in that state (nsw2019 -> nsw2023, wa2021 -> wa2025)
  against B-mean5 and B-last.
- **6c. Victorian Legislative Council distributions of preferences** (`output/council-dist-2018.csv`, `-2022.csv`,
  read only). For each count that excludes a candidate of class c while at least one Labor and one Coalition candidate
  are still in, the ballot papers passed to Labor against Coalition candidates, pooled per class. **These elections used
  group voting tickets, so most transfers follow the party's lodged ticket, not its voters' own orders**; it is a
  reading of party deals, reported as such. Uses: vic2018 reading -> vic2022 flows (time-forward arm), vic2022 reading
  for the Victoria 2026 report.

## RESULT

(written after scoring, below this line; nothing above is edited after commit)
