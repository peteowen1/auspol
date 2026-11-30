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

## RESULT

(filled in after the run)
