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

## RESULT

(written after the measurement)
