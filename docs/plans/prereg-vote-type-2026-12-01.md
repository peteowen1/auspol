# Pre-registration: vote-type information in the pre-election forecast (lane F)

Written 1 December 2026, before any new feature was scored. Lane F of
`plans/more-flow-data-2026-12-01.md` (its four rules apply). Pete: "make the model better in general by using more
data ... all vote type info".

## This is partly a re-test, and says so

On 24 November `scripts/screen_early_vote.R` screened about 28 vote-type features x 6 party classes on 22 elections
(early and postal share now, their change since last time, "surprise" beyond last time's rate, composition terms, and
the z-scored versions), opened both holdouts (vic2022, fed2025), and found one thing: last election's early in-person
share by seat tracks Labor's miss. That shipped as `AUSPOL_DEMO_RESID_EARLY=1` (`plans/prereg-early-share-labor-2026-11-24.md`).
Everything else was parked (DECISIONS 2026-11-24). Re-running that family would add nothing. What is NEW here:

1. **Absent votes as their own type.** The 24 Nov panel lumped them into "other". Absent share (people voting outside
   their district) is a different population from early or postal voters.
2. **A party's OWN previous lean by type in the seat** (its share among early / postal / absent votes minus its share
   among ordinary votes, last election) as a direct feature. On 24 Nov it only entered multiplied by the change in mix.
3. **More elections.** qld2015 and qld2017 (postal and absent split, early in-person inside ordinary), wa2025 (postal and
   absent), fed2004 and fed2007 (postal and absent from the candidate file's vote-type columns). These give
   previous-election traits to fed2007, fed2010, qld2017, qld2020 and wa2025's successor rows that the old panel lacked.
   Still without any split: sa2018, sa2022, nsw2011 (ordinary vs "declaration" only), every NT election, and elections
   before the earliest booth file in each state.
4. **All six features at once**, shrunk, per party: the strongest version the cheap screen can build, not one column
   at a time.
5. **Q1 for the states.** The 30 Oct review (`reviews/vote-type-lean-2026-10-30.md`) measured gap stability federally only.

Target-file vintage: `output/published-predictions.csv` is from **13 November**, before the Labor early-share
correction shipped. So for Labor, last election's early share is in the BASELINE of every fit, and a Labor result is a
gain beyond the shipped correction (approximately: the baseline here is not census-partialled as the shipped one is).

## Questions and how each is answered

Script: `scripts/vote_type_screen.R` (reads only; never writes under `output/`).

**Q1. How each party's primary differs by vote type, by seat, and how stable the gap is.** Descriptive, no gate.
Gap = party share among that type's formal votes minus its share among ordinary votes, points, seat-types with at
least 300 votes. Election-wide gap per jurisdiction x party x type; then the seat-specific gap (election-wide gap
removed) correlated between consecutive elections, same seat name and party class, with n pairs. Vote-type labels are
normalised per election and the raw-to-normalised table is printed (absent wins over early for "absent early" /
"prepoll absent"; postal wins over early for "Early Votes (by Post)"). Seat names are matched across redistributions
without boundary adjustment; match counts are printed.

**Q2. Does a seat's vote-type mix, or its party's lean by type, predict the miss beyond what the model has?**

- Target: `actual - ours` per seat and party class (ALP, LNP, GRN, IND, ONP, OTH_RIGHT), centred within election.
- PRE block (knowable before polling day, 6 features): last election's early, postal and absent share of the seat; the
  party's own early, postal and absent lean in the seat last election. Each z-scored within election and party; a
  value that does not exist (type not separated, party did not stand) is 0, "no information".
- ORACLE block (NOT knowable, reported only as an upper bound): this election's counted early, postal, absent shares and
  their change since last election (6 more). If even the oracle does nothing, the question is closed cheaply. Counts of
  early votes ISSUED are public during the campaign, but the counted shares stand in for them here, so the oracle
  flatters what a real pre-poll count could do.
- Fit: OLS on elections held strictly before the one scored; every coefficient shrunk by `b^2/(b^2+se^2)`, `se`
  clustered on election with `G/(G-1)` (the shipped early-share recipe). At least 2 earlier elections and 100 rows.
- Placebo: the block's columns permuted jointly between seats within each election, 200 times.

**The gate (one joint PRE block per party; family of 6 tests; about 0.3 passes expected by chance).** All five:

1. change in squared miss below 0;
2. better than the placebo's mean per-election change by more than **1 SE** (SE across scored elections);
3. placebo p < 0.05 (share of shuffles doing at least as well);
4. better than baseline in more than half the scored elections;
5. at least 0.5% of the baseline squared miss.

**Dry run on known answers, before any new feature was scored** (Labor, `--dryrun`): last election's early share alone
PASSES (d -0.212 points^2, -1.25%, vs placebo -0.253 SE 0.178, placebo p 0.005, 13 of 19 elections); the same column
shuffled once FAILS (d +0.012, p 0.25). **Amendment made at the dry run, before scoring:** clause 2 was first written as
2 SE, and at 2 SE the one known real effect fails (-0.25 against 2 x 0.18). A gate that refuses the known effect can
only ever refuse, so it is 1 SE, the same bar the 24 Nov prereg used.

**Q3. Does early voting known BEFORE polling day predict anything?** Two sources, both thin, said up front:

- AEC daily pre-poll issued counts, fed2016-25 (`output/early-vote/fed-prepoll-daily-features.csv`): last-3-days share,
  first-half share, last-day share, issued per formal vote, change in last-3-days share. About 600 seat-elections per
  party; the smallest correlation this can see is about 2/sqrt(600) = 0.08. Time-forward, only 2022 and 2025 have two
  earlier elections, so no time-forward gate: correlations with n, reported as neither clearing nor refusing.
- Antony Green's 2022 Victorian tracking (pre-poll and postal returned as % of enrolment by district, the last
  Datawrapper version before polling day): one election, 87 districts, smallest visible correlation 0.21. Also
  reported beyond last election's early share.
- `vec-early-vote-2026/` (weekly 2026 counts) can only be an after-the-fact check on vic2026 (rule 1): not scored here.

## What happens next

- **If any PRE block passes:** build `AUSPOL_VOTE_TYPE_FEAT` (`"0"` default, `"1"`, `"shuffle"` placebo) as an extension of
  `early_share_adjust()` in `R/demographic_residual.R`, for the passing party(ies) and features only, so every harness
  and `fit_seats_full.R` reach it through the call they already make. Register `"0"` in `scripts/published_flags.R`.
  Screen with `scripts/quick_arm.R` (1,000 sims, every election with the feature): identity on elections without it;
  primary = that party's squared error, real arm against placebo arm, better by more than 1 SE and in more than half
  the elections; guard = pooled seat log loss not worse than baseline beyond 1 SE.
- **If none passes:** no switch is built. The result is reported with the feature count (6 pre-election features of 6
  built, 12 with the oracle), and the xgb-feature variant is named as not built: the 24 Nov xgb version of the one
  real feature tied its placebo, and retraining trees writes under `output/`, which this lane may not do.
- Before building, check where the demographic-residual correction acts relative to `base_pred` and the trees in each
  harness and in `fit_seats_full.R` (CLAUDE.md "test base_pred AND the xgb layer"), and say which layer a pass reaches.

## RESULT, 1 December 2026: REFUSED. 0 of 6 pre-election blocks pass; the oracle fails too. No switch built.

`Rscript scripts/vote_type_screen.R --perm=200` (prereg and script committed in 3a7aa206 before this run; about
10 minutes). Feature count: **6 of 6 pre-election features built and used together per party** (12 with the oracle).
Not built: an xgb-tree version (retraining writes under `output/`; the 24 Nov tree version of the one real feature
tied its placebo).

### Q1. Party gap by vote type, and its stability

Election-wide gap: a party's share among that vote type MINUS its share among ordinary votes, points; mean over the
elections with that type separated [lowest, highest], n = elections. Positive = the party does better in that type.

| party | type | fed | nsw | qld | vic | wa |
|---|---|---|---|---|---|---|
| ALP | early | -2.2 [-3.4,-0.1] n6 | +0.2 [-0.7,+1.3] n3 | -1.2 [-2.7,+0.2] n2 | -2.1 [-4.5,+1.2] n5 | +0.1 [-4.1,+6.0] n5 |
| ALP | postal | -3.4 [-5.8,-0.5] n8 | -3.4 [-4.9,-2.2] n3 | -2.8 [-4.0,0.0] n4 | -2.9 [-5.9,+0.9] n5 | 0.0 [-4.3,+4.6] n6 |
| ALP | absent | -3.1 [-4.3,-2.1] n8 | -1.0 [-1.7,-0.3] n3 | -2.1 [-2.8,-1.5] n4 | -2.7 [-3.6,-1.4] n5 | -2.1 [-4.5,-0.3] n6 |
| LNP | early | +3.8 [+3.0,+5.6] n6 | +2.1 [+1.4,+3.3] n3 | +5.9 [+4.2,+7.7] n2 | +3.0 [+2.2,+4.2] n5 | +2.1 [-1.1,+6.3] n5 |
| LNP | postal | +6.8 [+5.8,+7.8] n8 | +7.6 [+6.4,+8.8] n3 | +8.5 [+7.5,+11.4] n4 | +7.3 [+5.4,+8.5] n5 | +2.7 [-0.5,+6.4] n6 |
| LNP | absent | -4.4 [-6.7,-2.0] n8 | -3.9 [-4.8,-2.8] n3 | -0.7 [-4.0,+3.1] n4 | -5.0 [-7.2,-3.1] n5 | -2.6 [-5.0,+0.2] n6 |
| GRN | early | -1.4 [-3.2,+0.3] n6 | -2.7 [-2.9,-2.6] n3 | -3.2 [-3.2,-3.1] n2 | -1.0 [-2.3,-0.3] n5 | -1.5 [-2.6,-0.4] n5 |
| GRN | postal | -2.4 [-4.4,-1.3] n8 | -3.1 [-3.4,-2.8] n3 | -2.5 [-3.7,-1.7] n4 | -2.5 [-3.2,-1.3] n5 | -2.0 [-3.1,-0.5] n6 |
| GRN | absent | +5.3 [+3.8,+6.6] n8 | +3.8 [+3.5,+4.2] n3 | +2.6 [-0.1,+6.0] n4 | +6.5 [+5.8,+8.2] n5 | +3.9 [+2.4,+4.7] n6 |
| ONP | absent | +1.2 [+0.5,+2.2] n8 | +0.4 [-0.7,+1.5] n2 | +0.7 [-0.5,+1.7] n4 | +1.3 n1 | +1.1 [+0.7,+1.6] n4 |
| IND | postal | -1.2 [-3.2,-0.2] n8 | -1.1 [-1.6,-0.9] n3 | -0.8 [-1.3,-0.3] n4 | -1.8 [-2.1,-1.4] n5 | -0.7 [-1.4,+0.4] n6 |
| IND | absent | -1.3 [-4.0,+0.1] n8 | -2.3 [-3.1,-1.5] n3 | -0.6 [-1.0,-0.2] n4 | -1.9 [-3.6,-0.6] n5 | -1.8 [-3.7,-0.6] n6 |

SA has one election with a split (sa2026). The Coalition leads postal votes everywhere (+7 points federally, every
election); the Greens lead absent votes (+4 to +6.5) and trail early and postal; Labor trails every declaration type.

Stability: correlation of the SEAT-SPECIFIC gap (election-wide gap removed) between consecutive elections, same seat
name and party class, pooled over jurisdictions. 1 = the same lean every time, 0 = no carry-over; n = seat pairs.

| party | early | postal | absent |
|---|---|---|---|
| ALP | 0.57 (n 1,528) | 0.63 (2,046) | 0.73 (2,049) |
| LNP | 0.60 (1,527) | 0.63 (2,046) | 0.71 (2,049) |
| GRN | 0.63 (1,529) | 0.76 (2,047) | 0.58 (2,050) |
| ONP | 0.50 (345) | 0.51 (486) | 0.24 (486) |
| IND | 0.35 (446) | 0.27 (582) | 0.55 (582) |
| OTH_RIGHT | 0.34 (1,121) | 0.27 (1,440) | 0.31 (1,443) |

The majors' and Greens' seat leans carry over (0.57 to 0.76), federal highest (0.67 to 0.80), WA lowest (0.29 to 0.66);
minors and independents much less. This is what the night model's vote-type offsets can use (the 30 Oct review's plan);
it is a property of the COUNT, not of the result, which is why it does not predict the miss below. Seat names matched
to the previous election: 2,059 of 2,161 seat-elections (wa2008 38 of 59, qld2017 77 of 93, vic2014 72 of 87 are the
redistribution years).

### Q2. Does vote-type information predict the model's miss? No, beyond the shipped Labor correction.

Change in squared miss (points^2, NEGATIVE IS BETTER) from the block, fitted on earlier elections only; pct = as a share
of the baseline squared miss; vs placebo = against the block shuffled within election, SE across elections; 19 scored
elections (15 for One Nation), 1,875 seat-elections (1,573).

| party | block | d_mse | pct | vs placebo (SE) | placebo p | better elections | pass |
|---|---|---|---|---|---|---|---|
| ALP | pre, 5 (+ baseline) | +0.335 | +2.0% | +0.244 (0.191) | 1.00 | 6 of 19 | no |
| LNP | pre, 6 | +0.219 | +1.1% | +0.071 (0.173) | 0.83 | 8 of 19 | no |
| GRN | pre, 6 | -0.005 | -0.1% | -0.081 (0.133) | 0.005 | 9 of 19 | no |
| IND | pre, 6 | +0.379 | +2.5% | +0.163 (0.353) | 0.87 | 9 of 19 | no |
| ONP | pre, 6 | +0.033 | +0.6% | +0.020 (0.014) | 0.98 | 4 of 15 | no |
| OTH_RIGHT | pre, 6 | +0.062 | +0.8% | +0.021 (0.103) | 0.84 | 9 of 19 | no |
| (oracle) | pre + this election's counted mix, 12 | +0.04 to +1.26 | -- | -- | 0.01 to 0.98 | 3 to 6 | no, every party |

Family: 6 tests, about 0.3 passes expected by chance, 0 observed. Even the oracle (this election's counted early,
postal, absent shares and their change, not knowable before polling day) makes every party WORSE, so a perfect
pre-poll count would not have helped either.

**Diagnostic, outside the gate** (each feature alone, 35 tests at 50 shuffles, about 1.75 chance passes expected): three
clear the five conditions, all small and all non-major: independents on last election's postal share (-0.87% of squared
miss, vs placebo -0.145 SE 0.077, 13 of 19) and absent share (-0.67%, 12 of 19), and OTH_RIGHT on absent share (-0.53%,
13 of 19). The 24 Nov screen saw the same independent/postal sign (`z_prev_postal` IND -0.74%). The joint block is
worse than these singles because six correlated columns overfit even after shrinkage (vic2010 independents +9.2 by
itself). This is a lead for a separate prereg, not a result.

### Q3. Early voting known before polling day: nothing usable, and too thin to refuse

AEC daily pre-poll issued counts, fed2016-25 (602 seat-elections per party; 442 for the change; the smallest
correlation visible at 2 SE is 0.08, and 0.095 for the change; seats are not independent, so these SEs are optimistic).
Within-election correlation with the miss:

| feature | ALP | LNP | GRN | IND | ONP | OTH_RIGHT |
|---|---|---|---|---|---|---|
| issued per formal vote | -0.155 (4 of 4 negative) | +0.009 | -0.064 | -0.003 | +0.108 | +0.172 (3 of 4 positive) |
| change in last-3-days share | +0.148 (3 of 3 positive) | -0.143 (3 of 3 negative) | +0.045 | +0.008 | -0.094 | +0.012 |
| last-3-days share | +0.021 | -0.078 | +0.005 | +0.093 | -0.048 | +0.002 |

Labor's `issued per formal vote` is very likely the shipped correction's own signal (a high-early-voting seat), not
partialled out here. The change in last-days share (Labor up, Coalition down where the late pre-poll grew) is the one
pattern consistent across all three elections that have it, but three elections cannot fit a slope time-forward.
Antony Green's vic2022 tracking (the last version before polling day, 88 districts, smallest visible correlation 0.21):
pre-poll % of enrolment -0.22 Labor, -0.25 Greens, +0.21 OTH_RIGHT; beyond last election's early share all under 0.21.
One election, 18 correlations: about one would clear 0.21 by chance. `vec-early-vote-2026/` stays an after-the-fact
check on vic2026 only.

### Recommendation

Do not add vote-type features to the pre-election model now: the strongest cheap version (all six pre-election
features, shrunk, per party) and even the oracle with this election's counted mix lose to a shuffle for every party.
Vote-type data's value is on the NIGHT side, where the seat leans above (0.57 to 0.76 carry-over for the majors and the
Greens) predict how the declaration votes still to be counted will split. Two leads, each needing its own prereg before
any build: (1) independents and OTH_RIGHT on last election's postal and absent share (a single-feature extension of
`early_share_adjust()`, harness-screened with a shuffle arm); (2) the change in late pre-poll share as a two-party
signal, once a fourth election with daily counts exists (vic2026's weekly counts, after the count is final).

## ADDENDUM, 1 December 2026, after the result (diagnostics only; the original text above is unedited)

A review of the result pointed out that the joint block penalised a shuffled block (+0.08 to +0.22 points^2 for the
pre blocks, more for the oracle) by more than the size of the one known real effect (-0.21), and that the dry run had
tested the gate at one column, not six. Checks, `Rscript scripts/vote_type_screen.R --checks --perm=200`:

1. **The joint six-column fit cannot hear the known effect.** Labor, no baseline, all six pre features INCLUDING last
   election's early share: change +0.123 points^2, vs placebo -0.013 (SE 0.304), placebo p 0.50. Alone, the same
   column passes (-0.212). So the joint verdict in RESULT is **"the instrument cannot hear at six columns"**, not
   "refused on the merits". The words "the strongest cheap version" in RESULT's recommendation are withdrawn.
2. **Why:** the shrink factor's clustered SE is unreliable with 2 to 4 training elections. For independents the first
   scored elections keep 85 to 100% of the previous-early and early-lean coefficients (fed2010: 2 training elections;
   vic2010: 3), and the vic2010 fit alone costs +9.2 points^2.
3. **The oracle claim is withdrawn.** The oracle block fails jointly for the same reason, but each oracle column alone
   (100 shuffles) gives: independents on this election's postal share -1.37% of squared miss (vs placebo -0.221,
   SE 0.114, 11 of 19, PASSES the five conditions) and absent share -0.60% (PASSES); OTH_RIGHT early and postal share
   -0.86% and -0.78% (fail clause 2 only). Every other oracle column is within noise. So this election's counted mix
   carries the same small signal as last election's, no more.
4. **The three single-feature leads hold at 200 shuffles** (placebo p 0.005 each): independents on last election's
   postal share -0.87% (vs placebo -0.142, SE 0.075, 13 of 19), absent share -0.67% (-0.114, SE 0.061, 12 of 19);
   OTH_RIGHT on absent share -0.53% (-0.045, SE 0.043, 13 of 19).

**Verdict unchanged under this prereg:** 0 of 6 joint blocks pass, so no switch is built here. **What the data says:**
a seat's postal and absent share (last election's, or this one's) carries a small, consistent signal about the miss for
independents (and weaker for OTH_RIGHT): where postal voting is high, independents do worse than we predict. Sized at
under 1.4% of their squared miss (about 0.13 points^2 on a 3.9-point RMSE). That is a follow-up prereg (single
features, no joint fit), not a pass here.

**Available and NOT used in this screen** (so "6 of 6 built" is the screen's own design, not all vote-type data):
provisional and other declaration types; NSW iVote as its own type; federal declaration pre-poll as its own type (in
"other"); two-candidate counts by vote type; candidate-keyed leans (the 30 Oct review found person-keyed leans slightly
more stable for independents); the booth `early_gap` feature (`AUSPOL_XGB_BOOTH`, refused 2 Oct). Scored: 19 of the 35
backtest elections (the rest have no previous election with a split: all NT and SA before 2026, nsw2011/15, qld2012/15,
wa2001/05). The xgb primary model's 52 columns include no vote-type column.

**Correction:** commit 4a0a4d97's message says it fixes a data.table warning in the placebo shuffle; that fix was
already in 3a7aa206, before scoring.

Tables: `docs/reviews/vote-type-2026-12-01/*.csv` (Q1 by jurisdiction, Q2 joint and single, Q3).
