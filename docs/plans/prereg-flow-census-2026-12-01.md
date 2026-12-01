# Pre-registration: seat-specific preference flows from booth Census profiles (lane B, 1 Dec 2026)

Lane 3 of `docs/plans/more-flow-data-2026-12-01.md` (its four rules bind this). Pete: "make the model better in
general by using more data". Committed BEFORE the first measurement.

## The idea in plain words

Today each pairing's preference flow is close to the same in every seat (pooled history, plus the per-seat flow
trees). But a Green voter in an inner-city booth and a Green voter in a country town may not split their preferences
the same way. Booth two-candidate counts show how the split varies by place. Joined to each booth's Census profile,
a model can learn "booths with more X send more of their minor-party votes to the left-hand candidate", and then
predict a whole seat's flow from where its voters live, in any election.

## Data (read-only; nothing written under `output/`)

- Booth first preferences and two-candidate counts, ordinary booths:
  - state: `output/booths/{vic2006,vic2010,vic2014,vic2018,vic2022,qld2020,qld2024,sa2018,sa2022,sa2026}-booth-{fp,tcp}.csv`;
  - federal, NSW/QLD/SA/VIC divisions: `external/reference/aec/booths/fed{2016,2019,2022,2025}-<STATE>.csv` (first
    preferences by polling place) with `raw-tcp/HouseTcpByCandidateByPollingPlaceDownload-<event>.csv` (two-candidate
    by polling place). 2016 and 2019 two-candidate files, and the missing first-preference states (fed2016-SA,
    fed2019-NSW, fed2022-SA, fed2025-QLD), fetched raw from the AEC on 1 Dec 2026.
- Census: ABS 2021 General Community Profile at SA1 for VIC (on disk since 30 Nov), NSW, QLD and SA (fetched 1 Dec
  2026) in `external/reference/census/sa1-2021/`; SA1 2021 boundaries (national shapefile, same folder).
- Booth coordinates: in the file where present (vic2022, most of qld2020/2024); federal from `pp-fed<year>.csv` by
  PollingPlaceID; otherwise by normalised booth name within the same state, first from any state election file with
  coordinates, then from the federal polling-place lists (newest year first). The match rate is reported per election.
- Elections with no booth two-candidate file (NSW state, WA, and federal for TAS/WA/ACT/NT: no SA1 pack) are out of
  scope and named as such, not silently dropped.

**Caveat, stated in advance:** the 2021 Census is applied to every election (2006-2025). Demographics are features,
not outcomes, so this is not a flow leak, but places changed over 15 years; the older the election the noisier the
join.

## Census join

Each SA1's point-on-surface is assigned to the NEAREST booth (straight-line, GDA2020 / MGA projection per state)
among that election's ordinary booths in the same state that have coordinates (a Voronoi catchment). District
boundaries are not used, because historical boundaries are not on disk for every election. Booths named like an
early-voting, pre-poll, mobile, hospital, special or divisional-office centre are excluded from catchments and from
fitting (they draw from everywhere). A booth's profile is the sum of numerators over the sum of bases across its
catchment. A booth with no SA1 in its catchment takes its seat's vote-weighted mean profile and is flagged.

Features (8), each a share, standardised on the training booths:

| feature | Census table | definition |
|---|---|---|
| age 18-34 | G04 | share of adults 18+ |
| age 65+ | G04 | share of adults 18+ |
| no religion | G14 | "no religion / secular" over persons with religion stated |
| degree | G49B / G04 | bachelor or higher over persons 15+ |
| trades / labourer | G60B / G04 | employed technicians, trades workers and labourers over adults 18+ |
| born overseas | G09 | persons 15+ born overseas over those stating |
| renting | G37 | households renting over households with tenure stated |
| income $1,500+/week | G17C | persons 15+ over those stating |

## Model

For a booth with counted pair (A, B), where A is the more LEFT of the two by the fixed order GRN < ALP < IND < OTH <
LNP < OTH_RIGHT < ONP (so "flow to A" means the same direction in every pairing), and the remaining candidates grouped
by class k:

    TCP share of A  =  (primary of A  +  sum_k  f_k * primary of excluded class k)  /  formal votes
    logit f_k(booth) = a[pairing, k] + u[election, k] + v[seat-election, k] + beta_k . z(booth)

`beta_k` (one slope vector per excluded class, shared across pairings because the orientation is fixed) is the Census
effect. `u` and `v` absorb election-wide and seat-and-candidate quirks in training, so they cannot leak into `beta`;
they are zero for prediction (unknown before the count). `a[pairing, k]` is ridge-shrunk toward a free class mean
`m_k`, which is also the fallback for a pairing not seen in training. Fit: vote-weighted least squares on booth
shares (weight = booth formal votes / mean), ridge penalties `lambda_u = lambda_v = 10` (fixed here), `lambda_a = 10`,
`lambda_beta` chosen per target from {1, 10, 100, 1000} by fitting on all training elections except the most recent
one and scoring that one's booths (time-forward inside the training set; never the target).

Seat prediction: f_k for the seat = the vote-weighted mean of its booths' f_k (weights = that class's booth primary
votes), applied to the seat's total primaries over every vote type the booth files carry.

Two comparison flows, scored on the same seats, same primaries, same truth:

- **B (pooled, no Census):** the same model with `beta = 0`, refitted. Isolates what the Census adds.
- **T (today):** the shipped flows: the per-seat flow trees at the published configuration
  (`xgb_flow_conditional_override_for()` at `AUSPOL_FLOW_TF=1`, tag `tf2`, half-life 2), the time-forward pooled
  transfer matrix where the trees have no key, smoothing 0.15, exactly as `scripts/score_flows_oracle.R` builds them,
  fed the seat's actual class primaries; votes distributed by excluding the smallest class outside the counted pair
  until only the pair remains (the pair is given, so only the flows are tested). Where T cannot be built for an
  election (no trees), that election is scored against B only and says so.

Time-forward: every target is fitted on booth data from elections held strictly before its polling day (state and
federal pooled, all states). Targets: fed2016, vic2010 ... vic2022, sa2018, sa2022, sa2026, fed2019, qld2020, fed2022,
qld2024, fed2025, each with whatever training exists before it (the first, vic2006, is training only).

## Metrics (lower is better)

1. **Primary: seat two-candidate MAE**, points of the formal vote, the counted pair's share of A predicted vs actual,
   over seats with a counted pair of two different classes and at least one excluded class. Per election with n
   seats; pooled with the SE of the paired difference clustered on election.
2. Seat flow error: the vote-weighted flow of all excluded votes to A, predicted vs actual
   ((actual TCP of A - primary of A) / excluded votes), MAE in points.
3. Booth-level two-candidate MAE on the target's booths (reported, not decisive).

Seat log loss (the standard deciding metric) cannot be measured here: this lane may not edit the harnesses. A pass
here is a reason to wire the switch and run the harness screen; it is not a ship.

## Decision rule

Census flows (C) vs B, and C vs T, by the standard rule (`docs/PRE-REGISTRATION-RULES.md`):

- **Recommend wiring** if C beats B on pooled seat two-candidate MAE by more than 1 SE (clustered on election), stays
  better by more than 1 SE with each election dropped in turn, and no election is worse than B by more than 2 SE of
  its own paired seat differences.
- Reported beside it: C vs T on the same terms. If C beats B but not T, the recommendation is to give the Census
  profile to the flow trees as features (the trees already learn per-seat corrections), not to replace them.
- **Unacceptable win, named now:** a gain that comes entirely from pairings with fewer than 3 training seat-elections
  (the fallback mean doing the work, not the Census), or a gain that vanishes when the 2006-2014 elections (furthest
  from the 2021 Census) are dropped from TRAINING (reported as a sensitivity).

## Checks before trusting any number

- Recovery: simulated booths with known `beta` (one class, two features) are fitted and `beta` is recovered within
  2 SE; a deliberately broken input (Census rows shuffled across booths) must lose the gain.
- Every fit prints its training elections, booth count, joined-booth count and feature count.

## Victoria 2026 (after-the-fact check only, never used to fit or choose)

Fitted on every election before 28 Nov 2026 (sa2026 included), the model's flow of non-pair votes to the Coalition in
each Coalition-v-One-Nation seat, against the ~80% count. Reported with the number of training booths that came from
Coalition-v-One-Nation pairings.

## Amendment 1 (before any real-data measurement; found by the simulated recovery test)

The first recovery test returned a slope of 0.43 for a true 0.8: on the share scale the data term (booth residuals
of ~0.01) was tiny beside the penalties, so the ridge swamped the data. The data term is now divided by a nominal
booth residual variance `s2 = 0.02^2`, so each `lambda` is a prior precision on the logit scale (prior sd =
1/sqrt(2 lambda)): `lambda = 10` is sd 0.22 for `a`, `u` and `v`; the `lambda_beta` grid {1, 10, 100, 1000} is
sd 0.71 down to 0.02. With that the test recovers 0.8 within 0.1 and a zero slope within 0.1, and a Census shuffled
across booths loses the slope. Nothing else changes.

## RESULT (1 Dec 2026): REFUSED. The Census profile does not improve seat flows over the pooled model.

**Committed order, stated plainly.** The prereg (`ebae8043`) was committed before any real-data measurement.
Amendment 1 was written before real data but committed with the result. Before the scored run, one probe was seen:
vic2022 alone (C 1.77, B 1.80, T 1.87, on a booth set later found to be wrong). Two data bugs were then fixed, and
neither changed the model or the rule: federal first-preference files carry informal votes as candidate 999 (516 seats
had failed the totals check), and a blank pairing (a Liberal-v-National seat) slipped past the `!is.na` filter. The
scored run is `fc-seat-scores-final.csv` (scripts/flow_census_score.R, tag `final`).

**Files fetched 1 Dec 2026** (raw, as received, under `external/reference/`). `docs/DATA-REGISTRY.md` was regenerated
but counts only top-level files per folder, so these subfolder files are listed here:
- `aec/booths/raw-tcp/HouseTcpByCandidateByPollingPlaceDownload-{20499,24310}.csv` from
  `https://results.aec.gov.au/<event>/Website/Downloads/`;
- `aec/booths/fed2016-SA.csv`, `fed2019-NSW.csv`, `fed2022-SA.csv`, `fed2025-QLD.csv` from
  `.../HouseStateFirstPrefsByPollingPlaceDownload-<event>-<STATE>.csv`;
- `census/sa1-2021/2021_GCP_SA1_for_{NSW,QLD,SA}_short-header.zip` from
  `https://www.abs.gov.au/census/find-census-data/datapacks/download/`, with the fetch time in `FETCHED_UTC-NSW-QLD-SA`.

**Coverage.** Booths with a counted pair, ordinary local booths only. The 2021 SA1 Census is joined by the nearest-booth
catchment within the state.

| election | state(s) | seats | local booths with a count | with coordinates | coordinates by booth name | joined to Census |
|---|---|---:|---:|---:|---:|---:|
| vic2006 | VIC | 88 | 2,091 | 1,677 | 1,677 | 1,509 |
| vic2010 | VIC | 88 | 1,838 | 1,746 | 1,746 | 1,567 |
| vic2014 | VIC | 88 | 1,785 | 1,724 | 1,724 | 1,608 |
| vic2018 | VIC | 88 | 1,792 | 1,733 | 1,733 | 1,620 |
| vic2022 | VIC | 87 | 1,726 | 1,726 | 0 | 1,610 |
| qld2020 | QLD | 93 | 1,420 | 1,420 | 0 | 1,180 |
| qld2024 | QLD | 93 | 1,260 | 1,260 | 0 | 1,104 |
| sa2018 / sa2022 / sa2026 | SA | 47 each | 692 / 689 / 688 | 612 / 612 / 609 | all by name | 535 / 533 / 528 |
| fed2016 | NSW QLD SA VIC | 125 | 5,762 | 5,762 | 0 | 5,368 |
| fed2019 | NSW QLD SA VIC | 125 | 6,027 | 6,027 | 0 | 5,620 |
| fed2022 | NSW QLD SA VIC | 126 | 5,909 | 5,907 | 0 | 5,560 |
| fed2025 | NSW QLD SA VIC | 124 | 5,839 | 5,837 | 0 | 5,512 |

Of 37,541 local booths, 33,612 are fitted (Census-joined, and first preferences agree with the two-candidate total
within 2%). Booths without a catchment are mostly a second booth at the same address.

**Score.** Seat two-candidate MAE, points of the formal vote (lower is better), from actual primaries. C = Census
flows (8 features), B = the same model without the Census, T = shipped flows as `scripts/score_flows_oracle.R` builds
them (see the caveat below). "C-B own SE" is the SE of the paired seat differences within that election.

| election | seats | C | B | T | C-B | C-B own SE | lambda_beta chosen |
|---|---:|---:|---:|---:|---:|---:|---:|
| vic2010 | 88 | 1.83 | 1.85 | 1.87 | -0.01 | 0.06 | 10 (no inner election) |
| vic2014 | 86 | 1.51 | 1.53 | 1.87 | -0.02 | 0.02 | 1000 |
| fed2016 | 124 | 1.19 | 1.28 | 1.39 | -0.09 | 0.05 | 1 |
| sa2018 | 47 | 2.05 | 1.89 | 1.85 | +0.16 | 0.10 | 10 |
| vic2018 | 86 | 1.17 | 1.23 | 1.31 | -0.06 | 0.03 | 1000 |
| fed2019 | 125 | 1.35 | 1.36 | 1.16 | -0.01 | 0.02 | 1000 |
| qld2020 | 93 | 1.21 | 1.39 | 1.58 | -0.18 | 0.04 | 10 |
| sa2022 | 47 | 1.16 | 1.17 | 1.44 | -0.01 | 0.07 | 1 |
| fed2022 | 126 | 1.22 | 1.14 | 1.14 | +0.08 | 0.04 | 100 |
| vic2022 | 83 | 1.68 | 1.63 | 1.87 | +0.05 | 0.04 | 1000 |
| qld2024 | 93 | 1.33 | 1.35 | 1.21 | -0.02 | 0.03 | 1000 |
| fed2025 | 124 | 1.64 | 1.56 | 1.65 | +0.08 | 0.04 | 1000 |
| sa2026 | 43 | 2.51 | 2.49 | 4.41 | +0.03 | 0.06 | 1000 |
| **pooled** | **1,165** | **1.459** | **1.464** | **1.598** | **-0.005 (SE 0.024)** | | |

Seat flow MAE (error in the share of excluded votes reaching the left candidate, points, lower is better): C 5.83,
B 5.89, T 6.21.

**Against the rule.**
- Primary: C-B is -0.005 with a clustered SE of 0.024, nowhere near the 1 SE bar, so it fails.
- Leave-one-election-out: it fails with every election dropped.
- One election is worse than B by more than 2 of its own SEs: fed2025 (+0.08, SE 0.04).
- The pairings with fewer than 3 training seat-elections gain 0.62 points over 21 seats, but that is fallback-mean
  territory (the named unacceptable win), and the other 1,144 seats lose 0.006.

**Checks behind the negative** (`scripts/flow_census_checks.R`):
- Positive control: the join carries real signal. Across 33,780 booths, Green primary share correlates +0.58 with
  degree, +0.41 with no religion and -0.37 with trades; One Nation primary correlates +0.29 with trades and -0.37 with
  degree.
- Ceiling (post-hoc): in-sample, the seat-mean Census profile explains R2 = 0.056 of B's seat miss (MAE 1.46 to 1.40,
  an upper bound). Fitted time-forward as a seat-level OLS correction, it makes things worse: 1.433 to 1.494 over
  1,077 seats.
- Slopes: the signs are stable across the 13 targets. The Green flow to the left candidate rises with no religion
  (+0.15 logit per SD) and degree, and falls with age 65+. The size is small: a 1-SD change moves a seat with 10%
  Greens by about 0.2 two-candidate points, against seat errors of about 1.5. Tuning picked the heaviest shrinkage
  (1000) for 7 of the 13 targets.

**So:** the strongest version built here uses 8 of the SA1 tables' features (age 18-34, age 65+, no religion, degree,
trades and labourers, born overseas, renting, income $1,500+) across 13 elections and 4 states. It finds a real but
small demographic gradient in flows that does not beat the pooled flows at seat level. Not run: the
seat-level-Census arm on electorate Census files (`census-sed-*`, `census-ced-*`), WA/TAS/NT/ACT and NSW state (no
booth two-candidate files or SA1 packs), and Census 2016 for the pre-2018 elections.

**Victoria 2026, after the fact** (`scripts/flow_census_vic2026.R`).
- Setup: fitted on all 14 elections before polling day (33,483 booths). The 14 seats are the VEC's counted
  Coalition-v-One-Nation pairs, with primaries from the night booth feed. Only 8 training seat-elections had this
  pairing (437 booths: sa2026 4, fed2016, fed2019, fed2025 and qld2024 one each).
- What the model said: the flow of all non-pair votes to the Coalition is 60.2% vote-weighted (B 59.8%), against
  81.5% from the count so far (Pete: ~80%). The seat MAE is 21 points. The seat-to-seat correlation with the count is
  0.27.
- Why: the intercepts for this pairing come from 8 seat-elections, and Labor to the Coalition sits at 58.5%. The
  Census moves a seat by only a point or two.
- This model would not have helped Victoria 2026. Pete's 80% call was right and this data could not have produced it.

**Side finding (a lead, not a result).** B, the plain booth-pooled flow per pairing and class, beats T by 0.134
two-candidate points over 1,165 seats (C-T -0.139, SE 0.091, 1.5 SE). The gap sits in sa2026 (T 4.41) and the minor
pairings: ALP|ONP is 3.9 points better over 26 seats, LNP|ONP 2.2 over 8 and IND|LNP 0.8 over 70. ALP|LNP is 0.08
worse over 983 seats. Caveats: T here omits the how-to-vote flow, the federal seat-flow persistence and SA's
`AUSPOL_SA_FLOW_EST`. For SA, production has no as-at flow trees ("pooled flow table applies"), so T is the pooled
transfer table, as in production. And T sends same-class excluded votes 100% to the counted candidate of that class.
