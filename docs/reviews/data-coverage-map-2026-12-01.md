# Data coverage map: every source we hold against the pre-election and night models (1 Dec 2026)

Written for Pete's goal (more-flow-data plan, 1 Dec): "an improved pre election model AND an improved live model by using
all the data we have". Scope: every entry of `docs/DATA-REGISTRY.md` (generated 2026-11-27) and the field lists of
`docs/DATA-DICTIONARY.md` (2026-11-24). Read-only audit by grep; **no R was run**, so "USED" means a reader exists in
code that the published path reaches, not that a run was observed.

**How to read the cells.** USED = a reader is reached by the published forecast (`scripts/fit_seats_full.R`) or the night
loop with the shipped flags. PARTLY = some fields, or the switch is OFF in `scripts/published_flags.R` (the reader exists,
the published number does not move). NOT = no reader found. "unconfirmed" = I could not confirm; where I looked is stated.
Switch values are from `scripts/published_flags.R` (read 1 Dec).

**Two facts that shape every row.**
1. The night model is not a separate model of the world: `fit_seats_full.R` saves a night state (`output/night-state-*.rds`,
   `fit_seats_full.R:2074`) and `R/night_runner.R` starts from it (`cfg$state`, `night_runner.R:1068`). So everything the
   pre-election model uses reaches the night INHERITED (flows, how-to-vote tables, level, trees). The night column below
   says whether the night code reads the source ITSELF, in addition to inheriting.
2. The night code's own inputs are only: the live VEC feed or web snapshots, the previous election's booth table
   (`--ref`, `output/booths-vic2022.csv`), previous-election upper-house district stats (`--turnout`, enrolment and
   turnout), the previous upper-house voting-centre table (`--council-lean`), 2026 enrolment and voting places, and the
   live two-candidate / three-candidate / distribution files (`NIGHT_TCP_SEAT_TOTALS`, `tcp-3cp.json`, `NIGHT_DOP_FILE`).
   (`night_runner.R:1068-1204`, `scripts/night_loop.R:19-26`.)

## The table

Gain column: H/M/L = my rough guess of the gain to seat probabilities, with the reason in one line. "Lane" refers to
`docs/plans/more-flow-data-2026-12-01.md` (0 carry-over, 1 full distributions, 2 how-to-vote cards, 3 booth 2CP x Census,
4 three-candidate booth counts, 5 poll preference questions, 6 upper-house ballots by booth) or "new".

### A. Results: first preferences, two-candidate, transfers, distributions

| # | Source | Path | Elections | Pre-election | Night | Evidence (reader) | What it could add | Gain | Lane |
|---|---|---|---|---|---|---|---|---|---|
| A1 | Seat first preferences, all jurisdictions (AEC, ECQ, ECSA, NSWEC, NTEC, VEC, WAEC; `*-firstprefs*.csv`, `*-2001-*`, `wikipedia-2018-sa-*`) | `external/elections/` | fed 2001-25, NSW 2007-23, QLD 2001-24, SA 2002-26, VIC 2006-22, WA 1996-2025, NT 2012-24 | USED (all fields in file: seat, party, votes) | USED via state (prior); live results replace it | `R/paths.R` election_data_path(); loaders feed `fit_seats_full.R` (`load_preference_flows`, line 391) and `build_candidacies.R` | nothing further in file | - | - |
| A2 | Seat two-candidate counts (`*-tcp*.csv`, `ecsa-*-tcp-detail`, `vec-2006-vic-tcp-basis`, `ecsa-2010/2014-firstprefs-tcp`, `ecq-2001-qld-tcp-winner`) | `external/elections/` | as above where published | USED as scoring truth and seat TCP training; `tcp-basis` only checked in `build_candidacies.R:1096` | PARTLY: night reads LIVE two-candidate counts (`night_three_cp.R`, `night_runner.R:888-930`), not the history | `scripts/build_candidacies.R:1096` | - | - | - |
| A3 | Preference transfers per exclusion (`*-transfers.csv`, `*-transfers-detail.csv`, `fed-*-transfers`) | `external/elections/` | fed 2001-25, NSW 2011-23, QLD, SA 2026 (+2010/14 estimated), VIC 2006-22, WA, NT | USED: flow tables and per-seat flow trees (`AUSPOL_XGB_FLOWS=1`, `QLD_FLOWS=1`, `FLOW_TF=1`, `FLOW_ASAT=1`). `WA_FLOWS=0`, `SA_FLOWS=0` (other-state pooling OFF) | USED via state (`fm$conditional`, `fm$superset`, `htv_ov`) | `scripts/fit_seats_full.R:391,2032`; `R/flow_matrix.R`, `R/xgb_flow_override.R` | NSW/QLD/WA/SA pooled into other states' flows is OFF; pair-shift carry OFF | M: flows are the largest lever on two-party figures (flow_model.R header) | 0 (carry), new for WA/SA pooling (prior refusals recorded in flags file) |
| A4 | Full distributions of preferences, raw (`aec/fedYYYY-dop.csv`: CountNumber, CalculationType, CalculationValue, Elected, BallotPosition) | `external/reference/aec/` | fed 2004-2025 | PARTLY: collapsed into `aec-fed-transfers.csv`; stage-level three- and four-candidate counts only implicit | NOT yet: `R/night_dop.R` built (lane D1), `NIGHT_DOP=0` default (`night_runner.R:740`) | `R/night_dop.R`, `night_runner.R:736-748` | exact per-seat flows as published on the night | H for the night: the 28 Nov flow miss was exactly this | 1 (agent D, in progress) |
| A5 | State distributions of preferences, raw HTML/PDF/XLS (`nswec/`, `ecq/`, `ecsa/`, `waec/`, `ntec/`, `vec/`, `act/`, `elections-act/`, `tas/`) | `external/reference/<state>/` | various | USED only as far as parsed into A3 (`fetch_state_distributions.R`, `fetch_state_commissions.py`). Stage-level counts of three/four candidates: PARTLY | NOT (history) | `scripts/fetch_state_distributions.R` (builder only; reader is A3) | re-parse for the stage where 3 and 4 candidates remain, by seat, as flow-by-stage evidence | M | 1 / 4 |
| A6 | Candidate corpus `output/candidacies.csv` (name, party, votes, pcv, elected, historic_elected, breakout, swing, ballot_position, ordinary/absent/provisional/prepoll/postal, ballot_order) | `output/` | 44 elections | PARTLY: names, incumbency, ballot_position (`ballot_pos_min` feature, `xgb_primary_override.R:255`), historic_elected. `swing` column and the vote-type columns: only via the early-share panel (A9). `ballot_order`, `party_alt`: no reader found (unconfirmed, grep `R/` and `scripts/fit_*`) | USED via state; live candidate list from VEC | `R/candidate_returns.R`, `R/party_surge.R`, `R/salience_*.R` read it | ballot-draw effects for minors/independents; AEC `Swing` as a swing predictor is documented as never tested (dictionary "dropped columns") | L-M | new |

### B. Booth-level and vote-type data

| # | Source | Path | Elections | Pre-election | Night | Evidence | What it could add | Gain | Lane |
|---|---|---|---|---|---|---|---|---|---|
| B1 | State booth first preferences + vote type (fp) | `output/booths/*-booth-fp.csv` | NSW 2011-23, QLD 2015-24, SA 2018-26, VIC 2006-22, WA 2005-25 | NOT. The only pre-election reader is `booth_features()` behind `AUSPOL_XGB_BOOTH=0` (TESTING, off); in the vic harness the booth tables are read only for night REPLAY (`backtest_candidate_vic.R:1108`) | PARTLY: the night reads only ONE previous election's table (`--ref output/booths-vic2022.csv`, built by `build_night_booths_*.R`) for booth projection, class split, vote-type offsets, early fraction | `scripts/fit_seats_full.R:623-626` (booth flag, `fit_xgb_primary_v6.R:626`); `R/night_update.R`, `R/night_class_split.R`, `R/night_early_frac.R` | night projection error fitted over MORE past elections' booth-by-vote-type shares (not just 2022); pre-election booth spread/geography features | H for night: the projection error table is fitted from few replays (`fit_night_projection_sd.R`, `fit_night_type_sd.R`) | new (extends 3) |
| B2 | State booth two-candidate counts | `output/booths/*-booth-tcp.csv` | QLD 2020/24, SA 2018-26, VIC 2006-22 (fed 2022/25 as `fed*-booth-tcp`) | NOT | PARTLY: replay only (`AUSPOL_NIGHT_TCP`, `backtest_candidate_vic.R:1129`); live night reads the live TCP counts, then `night_tcp_obs` | same | booth-level pair counts to calibrate how a partial two-candidate sample extrapolates; booth x Census seat-specific flows | H for flows | 3 (agent B) |
| B3 | Booth three-candidate counts (VEC from 30 Nov) | live `tcp-3cp.json` | vic2026 | NOT pre; | USED: `R/night_three_cp.R` (`NIGHT_TCP_3CP`) pulls cells to the count, kappa-shrunk | `night_three_cp.R:1-62` | reweight a partial sample by booth mix | M | 4 (agent D) |
| B4 | Federal booth results (`aec/booths/fed*-STATE.csv`) and booth-to-district map (`fed-booth-map.csv`, `federal-transposed-to-state.csv`, `fed-swing-transposed*.csv`) | `external/reference/aec/booths`, `external/elections/` | fed 2013-25 | PARTLY: `seat_swing_port` (`AUSPOL_SEAT_SWING_PORT=2`, `_3C=2`, `_WA=2`) via `seat_swing_port_3c.R:109`, `seat_predictions.R:112`; `departed_fed` is `AUSPOL_DEPARTED_FED=0` (refused 30 Sep) | NOT directly | `R/seat_swing_port_3c.R:109`, `R/departed_fed.R:21` | federal-to-state transposition for jurisdictions whose boundaries moved | L (already shipped) | - |
| B5 | Vote-type shares by seat: ordinary / absent / provisional / prepoll / postal (AEC columns kept in candidacies; ECQ/VEC early-postal panels `output/early-vote/panel-*.csv`; `fed-prepoll-daily-features.csv`; `vec-early-vote-2026/` weekly early/postal stats; `antonygreen-vic2022-early/`) | `output/early-vote/`, `external/reference/` | fed 2010-25, VIC 2022, 2026 live | PARTLY: only the Labor early-share shift (`AUSPOL_DEMO_RESID_EARLY=1`, `demographic_residual.R:315,365`; `output/prev-early-share.csv` from `build_prev_early_share.R`). Other parties and postal share: NOT. `vec-early-vote-2026/` and `antonygreen-vic2022-early/`: no reader found (grep of `R/`, `scripts/*.R,*.py` by directory name: none; unconfirmed) | PARTLY: night models vote-type offsets from the live count (`night_update.R` `.night_type_offsets`, `night_early_frac.R`), not from the pre-poll weekly stats | `R/demographic_residual.R:354-403` | early-vote share by party and postal share as pre-election features; weekly early counts as night prior for the early unit | M | new |
| B6 | Booth geography (`lat`, `lon`, 1,729 places for vic2022; `geocode_vec_places_2026.py`) | `output/booths/`, `external/reference/vec/2026/` | VIC 2022, QLD 2015-24 | NOT | PARTLY: `places-2026.csv` for unreported-booth list (`night_runner.R:1089`); `booth_knn` uses booth similarity, not coordinates (unconfirmed: `night_update.R` booth_knn) | `night_runner.R:1089` | neighbour-booth projection by distance | L-M | 3 |
| B7 | Hare-Clark booths / flows (ACT, TAS) | `output/hare-clark-*.csv`, `external/reference/act`, `elections-act`, `tas` | ACT, TAS | USED in the Hare-Clark harness (`backtest_hare_clark.R`, `R/hare_clark.R`) only; not part of Victoria/state lower-house forecast | NOT | `R/hare_clark.R:440` | n/a for Victoria | - | - |

### C. Demographics, boundaries

| # | Source | Path | Elections | Pre-election | Night | Evidence | What it could add | Gain | Lane |
|---|---|---|---|---|---|---|---|---|---|
| C1 | Census by seat (2016, 2021; CED and SED; reaggregated to 2021/22/24/25), `census-features.csv`, `-vintage.csv` | `external/reference/census/`, `output/` | 2016/2021 vintages | PARTLY: demographic correction `AUSPOL_DEMO_RESID=2` (Labor + Greens, `demographic_residual.R`, called `fit_seats_full.R:1665`, and in all seven harnesses), ONP model `yr12_pct` (`onp_newseat.R:420`), seat cluster factor (`seat_cluster.R`). `AUSPOL_EDU_RESID=0` (off). Which of the Census columns reach each model: only the columns in `census-features.csv` (unconfirmed which of the raw tables' ~hundreds are dropped; see `build_census_features_vintage.R`) | NOT (no census reference in `R/night_*.R`, `vec_web.R`) | `R/demographic_residual.R:8-60,207` | full Census profile as trees' inputs; as the night's booth/seat prior for the projection | M | 3 (booth x Census; flows) and new for the primary trees |
| C2 | Census at SA1 level | `external/reference/census/sa1-2021/` | 2021 | NOT (no reader found: grep `sa1` in `R/`, `scripts/`: unconfirmed) | NOT | - | booth-catchment demographics: the join for lane 3 | H for lane 3 | 3 |
| C3 | Correspondences (CED/SED 2016-2025) | `external/reference/correspondences/` | | USED (notional baselines, `seat_swing_port_3c.R:141`, `seat_predictions.R:114`) | via state | same | - | - | - |
| C4 | Boundaries (AEC 2025 shapefiles etc.) | `external/reference/boundaries/` | | PARTLY: `AUSPOL_NOTIONAL=2`, `STATE_NOTIONAL=1` use notional baselines built from correspondences/booths (`build_notional_baselines.R`); shapefile reader for geometry: none found (unconfirmed: grep `boundaries` hits only `prev_seat_swing.R` etc. as a word) | NOT | `R/seats.R`, `R/prev_seat_swing.R` | adjacency for spatial correlation between seats (now: region / type clusters only, `seat_cluster.R`) | M: neighbouring-seat correlation | new |
| C5 | ABS raw tables | `external/reference/abs/` | 2006-2021 | builder only (`build_census_features*.R`) | NOT | `scripts/build_census_features_vintage.R` | see C1 | - | - |

### D. Polls and markets

| # | Source | Path | Elections | Pre-election | Night | Evidence | What it could add | Gain | Lane |
|---|---|---|---|---|---|---|---|---|---|
| D1 | Statewide polls (anchor, archive, Poll Bludger, Wikipedia tables, LLM-extracted PB posts, BludgerTrack) | `external/reference/polls/`, `external/aus-polling-analyser` | all | USED (`AUSPOL_POLL_SOURCE=layered`, `POLL_PB=1`, `POLL_BT=1`, `POLL_ARCHIVE=1`; `R/poll_source.R`, `load_polls.R`) | via state / `--base-json` | `R/poll_source.R` | - | - | - |
| D2 | Seat polls (`seat-polls/`, MRP, hand-keyed, corrections, methods) | `external/reference/polls/seat-polls/` | many | USED (`AUSPOL_SEAT_POLL_BLEND=1` and ~30 sub-switches, `R/seat_poll_blend.R`) | via state | `seat_poll_blend.R` | - | - | - |
| D3 | Pollsters' crosstabs: state-by-party and preference questions (`demosau/crosstabs.csv`, `newspoll-quarterly/breakdowns.csv`, `state-federal-polls`, `state-regional-splits`) | `external/reference/polls/` | fed/vic | PARTLY: federal-state breakdowns feed the level (`level_recent.R:107,143`); `AUSPOL_STATE_POLL_EXTRA=0` (off); preference-question rows unread | NOT | `R/level_recent.R` | respondent-allocated preferences as starting flows | M-H for flows | 5 (agent C) |
| D4 | `demosau/mrp-seats.csv` (seat MRP fp and tcp) | `external/reference/polls/demosau/` | fed | PARTLY via seat-poll MRP sources (`seat-polls/mrp_*`); direct reader of this file: unconfirmed | NOT | - | - | L | - |
| D5 | Betting odds (`historical-odds/`, `benchmarks/` Sportsbet/Betfair/TAB captures, AEF outputs `aef/`, `output/aef*`) | `external/reference/`, `output/` | fed2022/25, SA, QLD, vic2026 | NOT as an input (by design: only scripts `benchmark_books.R`, `score_backtest_vs_market.R`, `value_odds_vic2026.R`; no `R/` reader) | NOT (benchmark only) | grep `R/` for odds: none | market prices as a prior or a check; they are held for 4 elections only, so cannot be time-forward trained for most | L: AEF is the rival; only 4-6 elections | - (decision for Pete) |
| D6 | Google Trends (`trends/` 6,270 files, `salience-v6.csv`, `emergence-trends.csv`) | `external/reference/trends/`, `output/` | 63 federal candidates cached only; state candidacies never queried | PARTLY: salience feeds the xgb permit/governed features (`fit_xgb_primary_v6.R:166,534`), but `AUSPOL_SALIENCE_SURGE_V2=0` (off 31 Oct), `SALIENCE_LIVE_VIC=0`, `SURGE_H=0` | NOT | `R/salience_screen.R`, `R/breakout_mix.R:224` (breakout OFF) | candidate prominence | M, but Pete turned it off | - |

### E. Preferences machinery: how-to-vote, flow carry, senate/upper house

| # | Source | Path | Elections | Pre-election | Night | Evidence | What it could add | Gain | Lane |
|---|---|---|---|---|---|---|---|---|---|
| E1 | How-to-vote cards (`htv/coalition-card-order-researched.csv`, `liberal-alp-grn-order.csv`, `htv/raw/`) | `external/reference/htv/` | fed 2007+, state | PARTLY: the Liberal/Labor/Greens order cell (`AUSPOL_HTV_FLOW=1`, `HTV_TABLE=researched`, `HTV_CARD_P=vic=0.67` live only, `HTV_FINAL3=1`); cards for every candidate: NOT | USED via state (`st$htv_card`, `htv_ov`; `night_runner.R:645-654`) | `R/htv_flow.R` | cards for every candidate and minor party | M | 2 (agent A) |
| E2 | Carry-over flows (pair shift history and recent) | derived (`flow_shift_history.R`) | 31 past elections | NOT in published (`AUSPOL_FLOW_CARRY=0`, built `R/flow_carry.R`, uncommitted) | PARTLY: `AUSPOL_FLOW_SHIFT=0`, `NIGHT_FLOW_SHIFT` live shift and `night_flow_pulls2.R` exist but default off | `scripts/fit_seats_full.R:2052`, `R/night_flow_shift.R` | pair shift as starting values | H | 0 (agent, in progress) |
| E3 | Senate by division / class (`senate-onp-by-district.csv`, `senate-by-division-class.csv`) | `output/` | fed 2013-25 | PARTLY: One Nation allocation only (`onp_senate.R:19,59`, `onp_newseat.R:127`, `AUSPOL_ONP_ORDER=senate_rank`). `AUSPOL_XGB_SENATE=0` (REFUSED 1 Oct: each variant cost Victorian Labor). Senate booth-level and below-the-line: NOT | NOT | `R/senate_features.R:36` (off) | Senate share as a feature for all classes | L (refused) | - |
| E4 | Upper-house (Legislative Council) results: `council-fp-*`, `council-fp-cand-*`, `council-dist-*`, `council-district-stats-*` (VEC 2018, 2022; 2010 raw only) | `output/`, `external/reference/vec/<year>/council/` | VIC 2018, 2022 | NOT as lower-house input (readers: `build_upper_house_forecast.R`, `build_upper_house_ratio_inputs.R`, the upper-house forecast products; `backtest_upper_house_vote.R`). `council-district-stats` and `council-fp` used by night only | PARTLY: `night_council_lean` (booth-unit lean from the previous voting-centre fp, `--council-lean`) and enrolment/turnout `--turnout`; `night_early_frac` uses the upper-house count; region as pooling group (`NIGHT_FLOW_GROUP_FILE`, tested best 30 Nov). `council-dist-*` (preference distribution by group) NOT; `council-fp-cand-*` below-the-line NOT; 2010 NOT | `R/night_council_lean.R:25`, `night_runner.R:1131-1139,1204,1237` | upper-house voting-centre first prefs by party predict the lower-house booth pattern as a pre-election prior and the preference flows between parties (ballot-level BTL ranking is the strongest preference signal we hold); region-level party shares as a pre-election feature | H for flows and for new-booth projection | 6 (agent C) |
| E5 | Other upper-house raw results (NSW 2019/2023 LC, SA 2022/2026, WA 2021/2025) | `external/reference/upper-house/` | NSW, SA, WA | builder/forecast only (`upper_parse.py`, build log 26 Nov); not a lower-house input | NOT | `scripts/night_side/upper_parse.py` | same as E4 for other states' flows (state-pooled, time-forward) | M | 6 |
| E6 | Local-government (council) elections: results by state (`council-results-nsw/qld/sa/vic/wa.csv`; raw `ecq/council`, `nsw/council`, `nswec`, VEC) | `output/`, `external/reference/{ecq,nsw,nswec}` | 2008-2024 by state | USED as history only: `council-history.csv` (built `build_council_history.py`) -> `council_features.R` (mayor / councillor / stood-and-lost / council share) -> xgb trees `AUSPOL_XGB_COUNCIL=1` (`fit_xgb_primary_v6.R:606`, `xgb_primary_override.R:618`), and the new-independent signal (`new_ind_lift.R:176`, `new_ind_shrink.R:387`). Local-government vote totals and preference flows per ward: NOT | NOT (night reads no local-government data) | `R/council_features.R:33-48` | council candidate vote share as a personal-vote prior for independents and Greens in the district; LGA-level party-flavour as a seat prior | M for independents/minors | new |
| E7 | `council/mayors.csv`, `council/nsw-self-run.csv` | `external/reference/council/` | NSW | PARTLY: feeds the history builder only under `AUSPOL_COUNCIL_EXTRA=0` (TESTING, off): `build_council_history.py:131` | NOT | same | NSW mayors chosen by councillors | L | - |
| E8 | By-election results (`byelection-results.csv`, winners, names; NSW `byelections/`, AEC, ECSA, VEC pages) | `external/reference/byelections/` | fed, all states | USED: `AUSPOL_BYELECTION_PRIOR=blend`, `_PERSON=1`, `_DESWING=1`, `_MP=1`, `BYELEC_LEVEL=1`, `BYELEC_DEPARTED=1`, `CROSS_SEAT_VOTE=1`; `_FILL=0` refused. In all six harnesses (`byelection_prior` counted in each). By-election booth-level and by-election preference flows: NOT | via state | `R/byelection_prior.R`, `fit_seats_full.R:353,1138` | by-election as evidence about flows and vote-type mix | L | new |

### F. People, rules, context

| # | Source | Path | Pre-election | Night | Evidence | Gain / lane |
|---|---|---|---|---|---|---|
| F1 | Leaders (`leaders/`) | `external/reference/leaders` | USED (`AUSPOL_LEADER_SEAT=1`; `_FORMER=0` ARM) | via state | `R/leader_seat.R:13` | L |
| F2 | Retirements and members (`retirements/`) | `external/reference/retirements` | PARTLY: `departed_fed` (`AUSPOL_DEPARTED_FED=0`); retiring-MP tenure feature off (`AUSPOL_XGB_RETIRING_MP=0`). Departed members otherwise from candidacies `historic_elected` | via state | `R/departed_fed.R:44` | L |
| F3 | Successors / defectors (`successors/`, `defectors/`) | `external/reference/` | USED via fitted rates (`departed_successor.R`, `AUSPOL_DEPARTED_SUCCESSOR=1`); `defector-exit-reasons.csv` used only by `diag_defector_reason.R` (diagnostic) | via state | `R/departed_successor.R` | L |
| F4 | Climate 200 / Voices endorsements | `external/reference/climate200` | USED (`AUSPOL_XGB_ENDORSE=1`, `endorsement_features.R`) | via state | - | - |
| F5 | Enrolment (VEC 2026 enrolment, `build_vec_enrolment_2026.R`; previous enrolment in `council-district-stats`) | `external/reference/vec/2026/enrolment` | NOT (turnout/enrolment not a model input pre) | USED: expected vote and counted share (`night_runner.R:518,531`) | - | L-M (turnout composition) |
| F6 | Candidate lists and sources (`abc/` 820 files, `abc-vic2026/`, `wikipedia/`, VEC 2026 candidates) | `external/reference/` | USED through `build_candidacies.R`; ABC page scrapes also used as comparison truth (`build_aef7_truth_tables.R`); live nomination zeroing (`AUSPOL_NOM_ZERO=2`, `NOM_LIVE=vic2026`) | USED (candidate list, `vec_web.R:250`) | - | - |
| F7 | Anchor corrections / supplement, election dates | `external/reference/anchor-*` | USED (`R/load_polls.R`) | via state | - | - |
| F8 | Redistribution / notional (derived) | correspondences + booth maps | USED (`AUSPOL_NOTIONAL=2`, `STATE_NOTIONAL=1`) | via state | - | - |
| F9 | `ecsa/` raw (492 files, one zero-byte `ha-2018-03-17.json`), `ecq/`, `nswec/`, `ntec/`, `waec/`, `vec/` raw commission pages | various | builders only; their parsed forms are A1-A3, B1-B2, E4 | NOT | `fetch_*` / `parse_*` scripts | zero-byte file is a known gap in the registry; `polls/crosstabs-ambiguous.txt` also zero-byte |

## What the table says, in plain words

1. **Where most unused data sits: booth-level and upper-house ballots.** We hold booth-level first preferences and
   two-candidate counts for about 30 state elections (B1, B2), upper-house results by voting centre for two (E4), and
   below-the-line ballots; the pre-election model reads none of these, and the night model reads the previous election's
   booth table only (one election) plus one upper-house lean file.
2. **Flows are the best-covered source by volume but the least by structure**: transfers (A3) are in, how-to-vote is in for
   one cell (E1), carry-over is built but OFF (E2), full distributions are built but OFF on the night (A4), and poll
   preference questions (D3) and upper-house preferences (E4) are not read.
3. **Demographics reach the model only as a post-xgb correction and a cluster factor (C1), and never the night.** SA1-level
   Census (C2) is not read anywhere I could find.
4. **"Council"**: local-government history is in as xgb features (E6); upper-house results are not a lower-house input
   (E4); the night uses only a lean and turnout from the upper house.
5. **By-elections are well covered pre-election (E8); not at all as a flows or vote-type input.**
6. **Markets (D5) and Google Trends (D6) are deliberately held out** (benchmark; switched off 31 Oct).

## Ranked list of NOT / PARTLY items by likely gain, each with its past-election test

All tests follow plan rule 1: time-forward (fit on earlier elections, score on the later), pooled seat log loss then Brier
then reliability (`docs/PRE-REGISTRATION-RULES.md`), screen on AEF-7 first via `scripts/quick_arm.R`, ship on all 22 pairs;
a prereg committed before the first run; vic2026 only an after-the-fact check. Counts below are what each test can rest on.

1. **Booth-level history for the night projection (B1/B2): H.** Build `output/booths-*.csv` (the `--ref` shape) for every
   election we hold booths for (about 28 elections, B1); fit the projection error and vote-type offsets
   (`fit_night_projection_sd.R`, `fit_night_type_sd.R`) leave-one-election-out, and replay each election with
   `night_replay.R` at counted fractions 0.2/0.4/0.6/0.8. Metric: seat-winner log loss and share RMSE at each fraction,
   against today's single-ref table. Needs one new heavy job at a time; replays exist for vic2022 only so this extends them.
2. **Upper-house ballots into starting flows and booth prior (E4/E5, lane 6): H.** Fit, for each past election with an
   upper-house result at voting-centre level (VIC 2018/2022; NSW 2019/23, SA 2022/26, WA 2021/25 are raw only, so that is
   only 2 elections with parsed data until the other states are parsed), the party-to-party association (BTL) and test it
   as a feature of the flow trees for the NEXT lower-house election in that state. With two parsed elections the test can
   only decide vic2022 from vic2018 (n = 1 held-out election): say so, parse the other states first, then it rests on 6.
3. **Full distributions on the night (A4, lane 1, built): H for the night.** Replay: feed `NIGHT_DOP=1` the vic2022
   distribution at the point each seat is called and score the remaining seats' probabilities; also the vic2018 and
   NSW 2023 sheets once a parser exists. Scored on actual-transfer log loss (the metric the flow prereg used).
4. **Booth two-candidate x Census flows (B2 x C1/C2, lane 3): H.** Seat-level residual of the flow model vs booth-level
   two-candidate counts, predicted from Census by seat (and from SA1 for booth catchments); time-forward over the 6 state
   booth sets we have; compare actual-transfer log loss to the current trees.
5. **Carry-over pair shift (E2, lane 0, built, OFF): H.** `AUSPOL_FLOW_CARRY=1` against baseline on all 35 elections
   (log loss on seat winner, transfer log loss); decision per the flow-carry prereg.
6. **How-to-vote cards for every candidate (E1, lane 2): M.** Extend `htv_flow.R` beyond the Liberal/Labor/Greens cell;
   test on the elections whose cards are parsed (htv/raw: federal 2007+, Victorian), leaving one election out.
7. **Poll preference questions (D3, lane 5): M-H for flows.** Match pollsters' respondent-allocated two-party figures to
   the final pair split at the election they preceded; test as a starting-flow shift. Sample is the number of elections
   with such polls in `demosau/crosstabs.csv` (991 rows, mostly federal): count it first; likely under about ten.
8. **Vote-type shares for all parties and postal (B5): M.** Extend the Labor-early feature to every class using
   `output/early-vote/panel-party.csv`; placebo arm with within-election shuffle (memory: placebo-arm-for-xgb-features),
   scored on the 22 pairs where early data exist (fed, vic2022).
9. **Three-candidate counts by booth (B3, lane 4): M for the night.** Replay with the 30 Nov Ivanhoe/Williamstown cases and
   the vic2022 booth three-candidate counts (not held for most elections; unconfirmed whether VEC booth 3CP exist for 2018).
10. **Seat adjacency (C4): M.** Replace region/type clusters in `seat_cluster.R` with neighbour correlation from boundary
    shapefiles; test on the 22 pairs by pooled log loss.
11. **Census as full feature set for the xgb primary (C1): M.** Add the Census columns to `fit_xgb_primary_v6.R` features
    with a within-election shuffle control; already refused in part (`AUSPOL_EDU_RESID`, `DEMO_RESID_FULL=0` ARM).
12. **Local-government vote shares (E6): M-L.** Council history is in; add party-flavour shares at LGA overlap
    (`lga-district-overlap.csv`) and test on elections with council results (2008-2024 across five states).
13. **Ballot position, AEC `Swing`, absentee/provisional columns in candidacies (A6): L-M.** Cheap: columns exist; test as
    xgb features with the shuffle control.
14. **By-election booth results and flows (E8): L.** Only if the above lanes show booth-level lift.
15. **Betting odds and Google Trends (D5, D6): L / decided.** Left out on purpose (market is the benchmark; Pete turned
    salience off 31 Oct and 19 Nov); not recommended without a decision from Pete.

## What I could not confirm (and where I looked)

- Whether `vec-early-vote-2026/`, `antonygreen-vic2022-early/`, `abs/` raw tables, `census/sa1-2021/`, `boundaries/` shapefiles
  and `demosau/mrp-seats.csv` have any reader: searched `R/*.R`, `scripts/*.R`, `scripts/*.py` by directory name and path
  fragment; paths built with `file.path()` pieces can evade this. Cells say "unconfirmed" where applicable.
- Which individual Census columns reach `census-features.csv` (builders `build_census_features*.R` not read in full).
- `candidacies.csv` columns `ballot_order`, `party_alt`, `swing`: no reader found in `R/` or `fit_*`, unconfirmed.
- The `MODEL-REGISTRY.md` table was not read in full; switch wiring per harness was checked only for the demographic,
  by-election, HTV and council columns (demographic and by-election in all seven harnesses; none reads council directly).
- Nothing was run; all USED claims are reader-exists, not observed in a run. Not read: `ARCHITECTURE.md`.
