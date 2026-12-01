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

## AMENDMENT 2 (added AFTER the first scoring run below, on review; sensitivities only, never decisive)

A review of the first RESULT found four things. Added as visible sensitivities; the registered clauses are unedited and
the original numbers stay in the RESULT, marked where superseded.

1. **Bug fixed, source 5 rerun:** the Morgan archive's `LNP` column already includes the Nationals (rows sum to 100
   without `NAT`; 101.5-104 with it). The extraction added `NAT` again, shrinking the minor share in all 97 fed2007
   readings. Fixed in `scripts/flow_polls_extract.R`; source 5 re-scored. This is a correction, not a choice.
2. **Optional preferential:** `fpu_implied_minor_flow()` assumes every minor vote reaches a major. Report source 5 with
   optional-preferential elections removed (nsw2015 is the only one scored).
3. **Target and baseline:** the state targets are the estimator's output, not the answer key. Re-score source 6 and
   B-fedstate against `output/flows-key-table.csv` (key flow `a / (1 - e)`, weighted by the class's first-preference
   votes) where the key exists; and add the shipped `estimate_flow()` on the anchor's flow file, as at the day before
   polling day (B-ship), compulsory-preferential elections only.
4. **Victoria 2026's other pair:** report, from the 2022 and 2025 Victorian Senate full orders, the share of each class's
   ballots ranking the Coalition above One Nation (the split the night model and `AUSPOL_FLOW_CARRY_PRIOR` deal in).

Also corrected: within an election, cells are weighted, but each election counts once in the pooled mean, so a noisy
election such as sa2026 counts as a full election (the prereg's "count for little" is true only within it).

## RESULT

(written after scoring, below this line; nothing above is edited after commit)

**PARTLY SUPERSEDED: read "RESULT, after amendment 2" at the end first.** The source-5 numbers below carry the Morgan
Nationals double count (fed2007), and the recommendation to screen `AUSPOL_STATE_FLOWS_AEC` is withdrawn there (that
switch reaches no seat). Check codes were renamed FPS -> PUH after this was written (FPS collided with
`scripts/fetch_preferences_sa2018.R`).

Scored 1 Dec 2026 by `scripts/score_flow_polls_uh.R` (log tables FPS0-FPS8; per-election rows in
`external/reference/upper-house/derived/flow-polls-uh-scores-by-election.csv`). Targets: 44 elections, 200 class cells.
All numbers below: **d_ce = arm minus baseline cross-entropy per minor-party vote, lower is better; SE clustered on
election; MAE in flow points, lower is better.**

### Verdicts (short)

| Source | Registered test | Elections | d_ce (SE) | Better in | Verdict |
|---|---|---:|---|---:|---|
| 5 polls, respondent-allocated | B-mean5 + poll shift vs B-mean5 (primary) | 11 | +0.0062 (0.0096) | 4 of 11 | no help; not wired |
| 6 Senate ballots | Senate vs B-mean5, state elections (primary) | 13 | -0.0117 (0.0105) | 9 of 13 | passes clause 1 only; **fails** leave-one-out and the key-backed check; loses to B-fedstate |
| 6 Senate ballots | Senate vs B-fedstate (House by state, same federal election) | 13 | +0.0098 (0.0066) | 7 of 13 | worse |
| 6b district first preferences | previous election's reading vs B-mean5 | 2 | +0.0922 (0.0835) | 0 of 2 | worse; mostly unusable (slopes negative) |
| 6c Vic LC distributions | vic2018 transfers vs B-mean5 on vic2022 | 1 | +0.0155 | 0 of 1 | worse; ticket-driven |
| unregistered, reported | B-fedstate vs B-mean5, same cells | 13 | **-0.0219 (0.0156)** | **11 of 13** | the strongest reading here (see below) |

**Recommendation: wire neither source.** The one clear positive in this lane is not a new source: the AEC House flow
for the same state at the latest federal election (B-fedstate, already built as `AUSPOL_STATE_FLOWS_AEC`, off,
prereg `prereg-state-flows-aec-2026-10-30.md`) beats today's mean-of-five in 11 of 13 state elections, and every
leave-one-out stays better by more than 1 SE (t -1.23 to -1.65). The Senate reading's gain over mean-of-five is that same
federal-state signal, delivered less precisely. Recommended next step for the coordinator: screen
`AUSPOL_STATE_FLOWS_AEC=1` at seat level under its own prereg (flow-level evidence only here; not a shipping result).

### Source 5: inventory (what exists, per election) and what was used

Respondent-allocated (RA) readings found on disk, by the election they precede (fieldwork date against
`election-cycles.csv`); "180 d" = within 180 days of polling day (the primary window):

| election | readings (180 d) | source |
|---|---|---|
| fed2007 | 97 (22) | Roy Morgan archive 2004-07, both measures + primaries (`polls/archive/morgan_rows.csv`) |
| fed2010 | 2 (1) | Poll Bludger text / extracted poll |
| fed2013 | 47 (17) | Poll Bludger text (both measures quoted; Morgan mostly) |
| fed2016 | 47 (9) | Poll Bludger text |
| fed2019 | 5 (1) | Poll Bludger text |
| fed2022 | 0 | none found |
| fed2025 | 234 (57) | BludgerTrack poll table (RA + primaries; 50 also last-election) + 1 text |
| fed2028 | 104 | BludgerTrack + text (not scorable yet) |
| nsw2015 | 3 (3) | Poll Bludger extracted polls labelled RA |
| qld2017 | 5 (3) | text + extracted |
| qld2024 | 1 (1) | text |
| vic2014 | 2 (2) | text + extracted |
| wa2017 | 2 (1) | extracted |
| vic2026 | 4 (report only) | Poll Bludger posts: Resolve Dec 2025, RedBridge Feb and Sep 2026, Freshwater Mar 2026 |

Every other state election: no RA figure found in the poll files (AE's `poll-data-*.csv` carry one unlabelled `@TPP`;
BludgerTrack's vic2026 table has no RA column; Wikipedia's poll pages label the method only in a handful of footnotes,
not parsed). Direct "where will your preference go" questions: 3 usable mentions in 4,935 posts (Galaxy 2011 Greens,
an LNP internal 2020 at 65% of One Nation to the LNP), not enough to score.

The text parser (`fpu_parse_ra_sentence()`) was checked against the structured sources where the same poll appears
in both: 28 matched pairs, gap identical in 24, sign agreeing in 26 (PRX2); a sign-flipped sentence flips the leader
(PRX3). Unused: the pollster's own last-election figure as the base (clause-4 check, below), Morgan's Victorian 2026
figures (Wikipedia does not say how Morgan allocated; not used), DemosAU's Victorian two-party (a stated formula, 75% of
One Nation to the Coalition, not respondents).

### Source 5: scores

Pooled shift `D` (flow points, + = more minor-party preferences to Labor than at the previous election) against what
happened (`D_act`); err = D180 - D_act, closer to 0 is better; err_zero is the error of assuming no shift:

| election | n180 | D180 | D_act | err180 | err_zero |
|---|---:|---:|---:|---:|---:|
| fed2007 | 22 | 7.8 | -0.7 | 8.5 | 0.7 |
| fed2010 | 1 | 5.3 | -1.3 | 6.6 | 1.3 |
| fed2013 | 17 | 2.3 | 6.0 | -3.7 | -6.0 |
| fed2016 | 9 | -1.0 | -1.5 | 0.5 | 1.5 |
| fed2019 | 1 | 0.0 | -2.3 | 2.3 | 2.3 |
| fed2025 | 57 | -0.9 | -0.4 | -0.5 | 0.4 |
| nsw2015 | 3 | 12.5 | 4.5 | 8.0 | -4.5 |
| qld2017 | 3 | -20.0 | -17.6 | -2.4 | 17.6 |
| qld2024 | 1 | -3.7 | 0.6 | -4.3 | -0.6 |
| vic2014 | 2 | -0.5 | 6.6 | -7.1 | -6.6 |
| wa2017 | 1 | -2.4 | -2.7 | 0.4 | 2.7 |

The poll reading beats "no shift" in 4 of 11 (fed2013, fed2016 marginally, qld2017 by 15 points, wa2017) and loses
badly where the readings come from one firm with a house lean (fed2007 Morgan face-to-face, +7.8 against -0.7) or from
one to three polls. At class level (primary, B-mean5 + D vs B-mean5): d_ce +0.0062 (SE 0.0096), better in 4 of 11,
MAE 8.33 vs 7.84; leave-one-out t from -1.14 (drop nsw2015) to +0.90. Secondary: B-last + D vs B-last -0.0012
(SE 0.0092), 4 of 11; whole-cycle readings +0.0128 (SE 0.0099), worse. Clause 4: with the pollster's own last-election
figure as the base, 8 elections, -0.0013 (SE 0.0018), 2 of 8 better: same direction, so the result is the polls, not our
flow table. Eleven elections clears the ten-election floor; it is a no, from 11 elections, not an undecided.

What it would take to be useful: a correction for each firm's lean in its RA figure (Morgan's 2007 face-to-face RA was
about 8 points too kind to Labor) fitted time-forward, which needs more labelled readings than exist for any firm but
Morgan. The one case where it clearly worked is a party re-entering (One Nation, Queensland 2017): a single minor party
dominating the change makes the one equation nearly identify that party's flow.

### Source 6: inventory

- **AEC Senate formal preferences, every ballot:** 2016, 2019, 2022, 2025 x all 8 states and territories = 32 files,
  fetched as received to `external/reference/upper-house/raw/aec-senate/` (MANIFEST.csv with sha256; plus the four
  `SenateFirstPrefsByStateByVoteTypeDownload` files for group names). Parsed by `scripts/senate_major_order.py`
  (2016 and 2019+ layouts); every file's ballot count equals the AEC's formal total. Before 2016 (group tickets) most ballots
  were ticket votes; whether the AEC published below-the-line files for 2013 and earlier was NOT checked.
- **State upper houses on disk (first preferences only, no orders):** NSW 2019/2023 by district (ATL groups),
  SA 2022 statewide only and 2026 by district, WA 2021/2025 by district: already parsed by
  `scripts/build_other_upper_houses.R` into `output/other-upper-house-fp.csv` (the coordinator's note that they were
  unparsed was out of date; read here, not rebuilt). Victorian LC 2018/2022 distributions (`output/council-dist-*`)
  are group-ticket counts.
- **Ballot-level state upper-house files: NOT CHECKED beyond one search.** NSWEC publishes LC preference data per ballot
  (confirmed for 2015 on data.nsw.gov.au; 2019/2023 not located or fetched). VEC 2026 (first count without tickets),
  WAEC 2025 and ECSA: not checked. These are the natural next fetch if a ballot-order source is wanted for state
  elections.

### Source 6: scores

Validity (same election, House flow by state vs Senate share ranking Labor over the Coalition; bias = House minus
Senate, points): GRN 32 cells bias -4.4, MAE 4.4, r 0.81; ONP 21 cells +3.8, 4.4, r 0.88; OTH 28 cells -4.6, 5.6,
r 0.18; OTH_RIGHT 31 cells +2.6, 5.2, r 0.33; IND 31 cells +0.9, 7.9, r 0.46. The Senate tracks the House well for the
Greens and One Nation and poorly for the mixed classes, whose membership differs between the two ballots.

State elections (13; F = latest federal election before each), Senate level-corrected by the national House-minus-Senate
gap at F:
- vs B-mean5 (primary): -0.0117 (SE 0.0105), better in 9 of 13, MAE 11.55 vs 12.34. Clause 2 (leave-one-out stays
  better by > 1 SE) FAILS: dropping qld2017, vic2018 or sa2026 leaves t -0.90, -0.90, -0.45. Clause 4 key-backed cells
  only: -0.0108 (SE 0.0137), within 1 SE. So not a pass under the registered rule.
- vs B-fedstate: +0.0098 (SE 0.0066), worse; nsw2023 worse by more than 2 of its own SEs.
- half Senate, half B-fedstate vs B-fedstate: +0.0038 (SE 0.0030), worse.
- Federal (Senate at E-1 for House by state at E, 103 cells over fed2019/2022/2025): +0.0033 (SE 0.0022), worse;
  3 elections, cannot decide.

6b (district ecological): only 4 of 25 class cells gave positive slopes for both majors; nsw2023 and wa2025 worse
(+0.0922, SE 0.0835). 6c (Victorian LC exclusions): transfers follow tickets, e.g. vic2022 One Nation 0.3% to Labor
and other-right 3.4% against House flows of 23.9 and 31.1; vic2022 worse (+0.0155).

### Victoria 2026, from pre-election data only (report; nothing fitted on it)

Flow to Labor, percent of the Labor+Coalition part. The count: One Nation about 20 (80 to the Coalition); our
forecast used 50.

| reading | One Nation | others |
|---|---:|---|
| B-mean5 as at polling day (today's history-only) | 34.6 | OTH 45.6, OTH_RIGHT 34.6, IND 62.6 |
| House, Victoria, 2025 federal (B-fedstate) | 25.0 | OTH 71.5, OTH_RIGHT 35.2, IND 70.4 |
| Senate, Victoria 2025, 182,228 One Nation ballots | **21.2** raw (27.2 level-corrected); 24.8% ranked neither major | OTH 73.4, OTH_RIGHT 36.2 |
| Victorian polls, RA, 3 naming One Nation (RedBridge Feb, Freshwater Mar, RedBridge Sep 2026) | **23.6** (30.6, 24.6, 15.7), with Greens held at 86.8 and others at 43.8 | pooled minors 42.6-48.9 |
| vic2022 LC transfers (tickets) | 0.3 | not usable |

All three pre-election readings that are measurements (House by state, Senate ballots, respondent-allocated polls)
put One Nation's preferences 75-79% to the Coalition, against the 50% the forecast used. The data to get this right
was on disk before polling day; the gap is in which reading the forecast used, not in data. The "Labor about 14% of
others' votes in Williamstown/Ivanhoe" pattern is seat-level and no statewide reading here speaks to it: the Senate
others classes give 36 (right) to 73 (other), i.e. no source predicts 14 for a whole class.

### Wiring, if anyone wants it (not done; another agent owns the flow code)

Nothing from this lane is recommended for wiring. If a Senate fallback for thin cells were wanted later (a class with
Senate groups but too few House candidates in that state for an AEC state flow), the pieces are
`fpu_senate_class_flows()` over `external/reference/upper-house/derived/senate-major-order-<year>-<STATE>.csv`, applied
inside `state_flows_aec()` (`R/flow_model.R`) only for classes the AEC state table lacks, behind a new switch in
`scripts/published_flags.R`, read by `fit_seats_full.R` and all six harnesses. Untested: no cell in the 13 elections
lacked a B-fedstate value where the Senate had one except wa2017 (One Nation), too few to score.
(Superseded below: `state_flows_aec()` feeds only the statewide two-party anchoring, not seats.)

## RESULT, after amendment 2 (1 Dec 2026; supersedes the source-5 numbers and the recommendation above)

Same metrics: d_ce = arm minus baseline cross-entropy per minor-party vote, lower is better; SE clustered on election;
MAE in flow points, lower is better.

### Source 5 after the Morgan fix

fed2007's shift moved from +7.8 to **-7.3** (22 readings in 180 days; actual -0.7; with Morgan's own last-election
figure as the base, -0.5). So the earlier "Morgan leaned 8 points to Labor" was the bug, and is withdrawn. What remains
is that the shift depends heavily on how a poll's "others" are mapped to last election's classes (ours -7.3 vs Morgan's
own -0.5 from the same 22 polls); the pollster's own last-election figure is the cleaner base where it exists.

| test | elections | d_ce (SE) | better in | note |
|---|---:|---|---:|---|
| PRIMARY: B-mean5 + D vs B-mean5 | 11 | +0.0077 (0.0097) | 4 | within 1 SE |
| B-last + D vs B-last | 11 | -0.0066 (0.0065) | 4 | better by just over 1 SE; leave-one-out fails (drop qld2017: t -0.30) |
| whole-cycle D vs B-mean5 | 11 | +0.0105 (0.0099) | 2 | worse |
| pollster's own base vs B-mean5 (clause 4) | 8 | -0.0013 (0.0018) | 2 | within 1 SE |
| PRIMARY without optional-preferential (nsw2015 out) | 10 | -0.0014 (0.0037) | 4 | within 1 SE |

**Verdict: UNDECIDED, leaning no.** Not "a no from 11 elections": nsw2015 (optional preferential, where the reading is
mis-scaled) carries the primary's sign, and 7 of the 11 elections rest on 1-3 polls. No arm is better by more than 1 SE
under leave-one-out. Not wired. What would decide it: more labelled respondent-allocated readings per state election
(the Wikipedia poll pages' footnotes and the news archive, unparsed here) and a time-forward correction for each
firm's house lean.

### Source 6 against the answer key and the shipped estimator

| test | target | elections | d_ce (SE) | better in |
|---|---|---:|---|---:|
| Senate vs B-mean5 | answer key | 10 | +0.0011 (0.0028) | 5 |
| Senate vs B-fedstate | answer key | 10 | +0.0047 (0.0017) | 1 (worse; every leave-one-out t > +2.3) |
| B-fedstate vs B-mean5 | answer key | 10 | -0.0026 (0.0026) | 7 (within 1 SE) |
| Senate vs B-ship (shipped `estimate_flow()` as at) | estimates, compulsory-preferential | 11 | -0.0055 (0.0043) | 8 (leave-one-out fails: drop vic2018 t -0.84, sa2018 -0.97, wa2025 -0.94) |
| B-fedstate vs B-ship | estimates, compulsory-preferential | 11 | -0.0064 (0.0034) | 8 (every leave-one-out t <= -1.43) |

**Verdict on the Senate reading: no.** Against the answer key it adds nothing over mean-of-five and is worse than the
AEC House flow for the same state in 9 of 10 elections. Not wired.

**On B-fedstate (the AEC House flow for the state at the latest federal election):** it beats the shipped scalar
estimator in 8 of 11 compulsory-preferential state elections, robust to leave-one-out, but against the answer key its
edge over mean-of-five is within 1 SE (7 of 10). **And the scalar flow does not reach the seats:** the 2026-10-31
RESULT of `prereg-state-flows-aec-2026-10-30.md` found `AUSPOL_STATE_FLOWS_AEC` byte-identical on every seat of 7
elections, because statewide scalar flows only anchor the statewide draws; the seats' flows come from
`build_flow_matrix()`. So the earlier recommendation to screen that switch is withdrawn. If the federal-by-state
reading is to be used, it has to enter `build_flow_matrix()`'s pairwise cells (a different, larger change, owned by
the flow-code agent).

### Victoria 2026, the other pair (Coalition vs One Nation)

The brief's "our 50%" for One Nation was not verified here: the scalar Labor-v-Coalition flow as at polling day
(B-mean5) is 34.6 to Labor, and PETE-ASKED-FOR records 33.7 statewide and roughly 30 backed out of Mulgrave's seat
flow. The 50% figures in the register concern a different pair, how other parties' voters split between the Coalition
and One Nation. For that pair the Victorian Senate ballots give, before the election (percent ranking the Coalition
above One Nation, of each class's ballots that rank either):

| class | Senate 2022 | Senate 2025 (n ballots) |
|---|---:|---|
| Labor | 74.4 | 74.5 (663,077) |
| Greens | 88.5 | 84.6 (154,691) |
| other (left/centre minors) | 58.0 | 53.0 (192,416) |
| other right | 33.0 | 41.6 (206,867) |
| independents | 30.4 | 61.9 (4,019) |

Compare the live night model's party-by-party split (PETE-ASKED-FOR, 30 Nov: Labor voters about 80% to the Coalition,
small right parties about 68%): the Senate agrees on Labor voters and disagrees on the small right, whose Senate voters
put One Nation first more often than not. Report only; not fitted, not wired.

### Available vs used (final)

- **Polls:** used every respondent-allocated figure found in the Morgan archive, BludgerTrack, Poll Bludger post text
  (both measures in one sentence, 165 sentences) and Poll Bludger's extracted polls (11 labelled RA). Not used: polls'
  Labor-v-One Nation and Coalition-v-One Nation respondent-allocated figures (the parser drops "over One Nation" pairs;
  they are the direct reading for the pair above, for 2026 only); Wikipedia footnotes; Morgan's Victorian 2026 figures
  (method unlabelled on disk).
- **Senate:** the ballot files carry division, vote-collection point and every group's full order. This lane kept only
  state x first-preference group x Labor-above-Coalition (plus the Victorian full orders already collapsed by
  `scripts/parse_senate_formal_prefs.py`). Division-level readings and every other pair are buildable from the same
  raw files without a refetch.
- **State upper houses:** first preferences only on disk; NSWEC ballot-level LC files exist (2015 confirmed) and were
  not fetched; VEC 2026, WAEC 2025, ECSA not checked.
