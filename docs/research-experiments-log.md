# Research & Modeling Experiments Log (`auspol`)

Structured scientific ledger of strictly time-forward ("as-at", zero leakage, zero market inputs) experiments across the 35-election AUSPOL corpus (`2,931` seat-elections, `19,616` seat-party cells) and 21-election preference-flow corpus (`30,212` transfer rows), following `C:/dev/MODELING-PLAYBOOK.md`.

---

## 1. Root-Cause Audit: Why Previous 120-Flag Optimization Stalled (Dec 2026)

1. **Non-Compositional Additive Primary Model (`+2.41pp` Major-to-Minor Bias & Zero Clipping):** `dev_slope()` linear point swings + independent `reg:squarederror` cells + 8 stacked post-XGB patches systematically over-predict majors (`ALP +1.06`, `GRN +0.83`, `LNP +0.52`) and under-predict minors (`OTH_RIGHT -1.25`, `IND -0.50`, `ONP -0.46`) while clipping standing candidates to `0.0%` (`18` cells in XGB, `230` in `base_pred`).
2. **Broken Tail Geometry (`SHRINK = 0.01` Final-2 Bug):** `src/seat_sim_core.cpp:505` applies `shrink = 0.01` ONLY after `while (alive.size() > 2)`, so 3rd-place emergences get **`0.00000` protection** while safe seats are artificially capped at `0.995`. Just **8 zero-floor seats (0.27%)** (Denison 2010, Indi 2013, Fairfax 2013, Barwon/Murray 2019, Mount Isa 2012, Kimberley/Pilbara 2001) generated **11.8% of ALL corpus LogLoss (`110.5 / 938.4`)**!
3. **Unconditional `SMOOTH = 0.15` + Deterministic Zero-Variance Flows (`AUSPOL_FLOW_SD = 0`):** Pulling every XGBoost/HTV/Senate preference transfer 15% toward uniform `1/na` degrades decisive Final-2 TCP flow RMSE by **`+0.70pp`** (`0.1016 -> 0.1086`), while `flow_sd = 0` (and independent per-seat draws even when `> 0`) fails to correlate multi-seat flow misses (such as Vic 2026 Coalition-vs-ONP across 20 seats).
4. **Compensating-Error Lock-In:** Testing 120+ `AUSPOL_*` flags one-at-a-time against a 75-minute MC loop dominated by 8 floor seats caused genuinely valid fixes to be refused whenever an old bias masked another defect.

---

## 2. Shipped Upgrades & Strictly Time-Forward Benchmarks (Dec 2026)

- **Code:** Exported `R/simplex_models.R` (`fit_primary_simplex_xgb()`, `predict_primary_simplex_xgb()`, `compute_eb_flow_prior()`, `fit_flow_simplex_xgb()`, `predict_flow_simplex_xgb()`, `apply_standing_tail_floor()`, `draw_correlated_flow_shocks()`) + unit tests in `tests/testthat/test-simplex-models.R`.

| # | Target Metric & Upgrade | Validation Sample (Strictly Time-Forward) | Baseline (`dev`) | New Model | Gain / Significance | Verdict |
|---|---|---|---|---:|---:|---|
| 1 | **Primary Vote RMSE:** Seat-Level Simplex-MSE XGBoost (`30%` blend with demeaned `reg:squarederror` primary XGB) | `31` elections (`n = 17,010` cells) | RMSE `4.1654`<br>wRMSE `5.7138`<br>AEF-7 `3.6263`<br>zeros `18` | **RMSE `4.1150`**<br>**wRMSE `5.6708`**<br>**AEF-7 `3.6152`**<br>**zeros `0`** | **`-0.0504` RMSE**<br>**`-0.0430` wRMSE**<br>**`-0.0111` AEF-7**<br>Zero clipped cells! | `SHIPPED` |
| 2 | **Preference-Flow RMSE:** Remove `SMOOTH = 0.15` on XGB flows + `35%` Event-Simplex CE XGBoost (`eb_prior` offset) | `21` elections (`n = 30,212` transfer rows) | MeanEl `0.1049`<br>VoteW `0.1035`<br>**Final-2 TCP `0.1086`**<br>Post-2020 `0.1011` | **MeanEl `0.1026`**<br>**VoteW `0.0985`**<br>**Final-2 TCP `0.1002`**<br>**Post-2020 `0.0985`** | **`-0.0023` MeanEl**<br>**`-0.0050` VoteW**<br>**`-0.0084` Final-2!!**<br>Wins **`18 / 21`** elections! | `SHIPPED` |
| 3 | **Seat Win-Probability LogLoss:** Replace final-2-only `SHRINK = 0.01` with `apply_standing_tail_floor(eps_stand = 0.002)` | `35` elections (`n = 2,931` seats; AEF-7 `n = 728`) | All-35 `0.3202`<br>AEF-7 `0.2501` | **All-35 `0.3042`**<br>**AEF-7 `0.2499`** (`0.2494` at `0.001`) | **`-0.0160` LL** (`t = -3.13, p = 0.0017`)<br>Wins **`29 / 35` elections**! | `SHIPPED` |
| 4 | **Correlated Election-Wide Flow Shocks:** `draw_correlated_flow_shocks(flow_sd, rho = 0.50)` | Structural Monte Carlo invariant | Independent per-seat (`rho = 0`, `flow_sd = 0`) | Shared election + seat factor (`rho = 0.50`) | Eliminates 20-seat uncorrelated ONP overconfidence | `SHIPPED` |

---

## 3. Bookmaker & Reference Model Benchmark (Federal 2025, `n = 150` Seats)

Strictly offline benchmark against `external/reference/historical-odds/afe2025/sportsbet_wide.csv` (devigged, `Centre Alliance -> IND`, ignoring `999` placeholders) and AE Forecasts (`aef_p_win`):

| Forecaster (`fed2025`, `n = 150` seats) | Seat LL (`1e-6`) | Seat LL (`1e-3`) | Accuracy | Notes |
|---|---:|---:|---:|---|
| **AUSPOL** | **`0.3298`** | **`0.3298`** | **`85.33%` (128/150)** | Beats Sportsbet by **`-0.1030` LL**; nailed Calare (`0.901` vs `0.134`), Sturt (`0.663` vs `0.290`), Wills (`0.897` vs `0.536`), Ryan (`0.668` vs `0.311`). |
| Sportsbet (devigged) | `0.4328` | `0.4328` | `84.00%` (126/150) | Beat AUSPOL on LNP-vs-IND preference contests (**Monash**, **Forrest**). |
| AE Forecasts | `1.3077` | `0.8011` | `80.00%` (120/150) | Penalised by zero-floor upsets. |

---

## 4. Tested & Rejected Hypotheses

| # | Hypothesis | Sample | Why Rejected | Verdict |
|---|---|---|---|---|
| 1 | **Stacking Standing-Tail Floor ON TOP of `SHRINK = 0.01`** | `35` elections (`2,931` seats) | Improved All-35 (`-0.0160`), but taxed AEF-7 by `+0.0052` and won only `10 / 35` elections because safe seats were double-shrunk below `0.995`. Must **replace** `SHRINK = 0.01` (`29 / 35` wins + AEF-7 win!). | `REJECTED` |
| 2 | **Undemeaned Standalone Simplex-CE Primary XGBoost (`100%` weight)** | `31` elections (`17,010` cells) | Crushed `GRN` (`-0.091`) & `ONP` (`-0.124`) RMSE and fixed bias, but overfit statewide polling errors on `LNP`/`IND` (`4.3139` vs `4.1654`). Use **30% Simplex-MSE + 70% demeaned `reg:squarederror`** (`4.1150`). | `REJECTED` |
| 3 | **Stage-Split Flow XGBoost Solo (`F3_StageSplit_SimplexCE`)** | `21` elections (`30,212` rows) | Splitting Final-2 vs `>= 3` reduced sample size per tree (`0.1054` vs `0.1026` pooled `65/35` blend). | `REJECTED` |

---

## 5. Production Cutover & Market-Gap Forensics Upgrades (17 Dec 2026)

Following the official final 88-seat Victoria 2026 benchmark (`docs/reviews/vic2026-final-benchmark-2026-12-17.md`) and seat-by-seat market-gap forensics against Sportsbet/TAB, four strictly time-forward ("as-at", zero-leakage, zero-market) upgrades were verified, fixed for train/serve parity, and shipped in `scripts/published_flags.R`:

| # | Upgrade & Flag | Strictly Time-Forward Validation Sample | Baseline (`dev`) | New Model | Gain | Verdict |
|---|---|---|---|---:|---:|---|
| 1 | **Primary Simplex-MSE Blend (`AUSPOL_PRIMARY_SIMPLEX_W = "0.25"`)** — fixed dormant signature bug in `fit_xgb_primary_asat.R`, added portable `.ubj` + `.json` save/load (`save_primary_simplex_xgb()` / `load_primary_simplex_xgb()`), wired live training & serving (`fit_xgb_primary_v6_final.R`, `xgb_primary_predict_live()`) | `31` elections on Dec-8 `AUSPOL_XGB_COMPASS=qual` corpus (`n = 17,000+` cells) | RMSE `4.1249`<br>wRMSE `5.6600`<br>AEF-7 `3.5820`<br>zeros `3,610` | **RMSE `4.0689–4.0812`**<br>**wRMSE `5.6070–5.6171`**<br>**AEF-7 `3.5694–3.5716`**<br>**zeros `0`** | **`-0.044` to `-0.056` RMSE**<br>Wins **`22–23 / 31`** elections | `SHIPPED` |
| 2 | **Event-Simplex CE Flow Blend (`AUSPOL_FLOW_SIMPLEX_W = "0.35"`)** — fixed dormant signature bug in `fit_xgb_flows_tf.R` (as-at + live targets), added `save_flow_simplex_xgb()` / `load_flow_simplex_xgb()`, wired live serving in `xgb_flow_conditional_override_for()` | `21` elections (`30,212` transfer rows) | Final-2 TCP `0.1086`<br>VoteW `0.1035` | **Final-2 TCP `0.1002`**<br>**VoteW `0.0985`** | **`-0.84pp` Final-2 TCP**<br>Wins **`18 / 21`** elections | `SHIPPED` |
| 3 | **Cross-Party Seat-Composition & Statewide-Swing Context (`AUSPOL_XGB_SEAT_CTX = "1"`)** — 7 zero-leakage features (`SEAT_CTX_COLS`: `seat_onp_base`, `seat_onp_dev`, `state_onp_surge`, `seat_grn_base`, `seat_alp_base`, `state_alp_swing`, `state_lnp_swing`) via shared `add_seat_context_features()` across `fit_xgb_primary_v6.R`, `fit_xgb_primary_asat.R`, `fit_xgb_primary_v6_final.R`, `xgb_primary_predict_live()` | `31` elections (`n = 17,000+` cells); AEF-7; 7 High-ONP elections; `sa2026` | All-31 `4.1263` (w `5.6623`)<br>AEF-7 `3.5780` (w `4.7917`)<br>High-ONP `3.8044` (w `5.2425`)<br>`sa2026` `3.8500` | **All-31 `4.1181` (w `5.6564`)**<br>**AEF-7 `3.5622` (w `4.7744`)**<br>**High-ONP `3.7785` (w `5.2044`)**<br>**`sa2026` `3.8039`** | **`-0.0082` All-31 (`19/31` wins)**<br>**`-0.0158` AEF-7**<br>**`-0.0381` High-ONP wRMSE**<br>**`-0.0461` `sa2026`** | `SHIPPED` |
| 4 | **Skipped-Major By-Election Flip Prior (`AUSPOL_BYELECTION_FILL = "flip"`)** — fills skipped-major by-elections ONLY when `classify_party(winner_party_raw) != classify_party(prev_party_raw)` in `byelection-winners.csv`, leaving all 34 safe holds untouched; caches `load_polls()` per election call in `R/byelection_prior.R` | All `39` scored skipped-major by-elections (`5` flips: `fed2010 Lyne`, `nsw2015 Charlestown`, `nsw2015 Newcastle`, `vic2018 Northcote`, `wa2013 Fremantle`; `34` holds) | 5 Flips: MAE `4.767`, RMSE `7.411`, **wRMSE `8.837`**<br>34 Holds: untouched | 5 Flips: **MAE `4.707`, RMSE `7.096`, wRMSE `7.234`**<br>Live `nsw2027 Pittwater`: `IND +6.3, LNP -3.3` | **`-1.60pp` wRMSE** on flipped seats; zero hold regressions; fixes `nsw2027 Pittwater` & `fed2028 Farrer` | `SHIPPED` |
| 5 | **Correlated Election-Wide Flow Shocks (`AUSPOL_FLOW_COR_RHO = "0"`)** — kept off in `published_flags.R` | Vic 2026 Stage 2 (`flow_sd = 0, 0.05, 0.08`) | `AUSPOL_FLOW_SD = 0` (`LL = 0.5800`) | Inert when `flow_sd = 0`; `LL = 0.5803` at `flow_sd = 0.05` | Kept `"0"` (wired & tested in C++/R ready if `flow_sd > 0` is enabled) | `DEFERRED` |
| 6 | **ONP-Only Seat Context (`seat_onp_base`, `seat_onp_dev`, `state_onp_surge` without major/Greens context)** | `31` elections | All-31 `4.1263`, AEF-7 `3.5780` | All-31 `4.1317` (`+0.0054`), AEF-7 `3.5998` (`+0.0218`) | Helped `sa2026` (`-0.0157`) but hurt overall corpus because trees lacked major-swing & Greens context; superseded by full 7-col `AUSPOL_XGB_SEAT_CTX = "1"` | `REJECTED` |

---

## 6. Second-Wave Quantitative Modeling & NSW 2027 Readiness Upgrades (17 Dec 2026)

Strictly time-forward ("as-at", zero leakage, zero market inputs) evaluation of five high-ROI modeling upgrades stacked on top of Section 5:

| # | Upgrade & Flag | Strictly Time-Forward Validation Sample | Baseline (Post-PR #319) | New Model | Gain / Significance | Verdict |
|---|---|---|---|---:|---:|---|
| 1 | **Within-Pair Z-Scored Vintage Census in Primary XGBoost (`AUSPOL_XGB_CENSUS_Z = "top3"`)** — `CENSUS_Z_TOP3_COLS` (`z_yr12`, `z_over55`, `z_born_aus`) via shared `add_census_z_features()` reading `output/census-features.csv`, z-scored strictly within each election pair (`mean=0, SD=1`) to eliminate cross-year drift while letting trees interact demographics with statewide swings/ONP surges (`59` features total across `fit_xgb_primary_v6.R`, `fit_xgb_primary_asat.R`, `fit_xgb_primary_v6_final.R`, `xgb_primary_predict_live()`) | `31` elections (`n = 17,000+` cells); AEF-7; High-ONP; `vic2026` & `nsw2027` (`88/88` & `93/93`, 0 NAs) | All-31 `4.0702` (w `5.6195`)<br>AEF-7 `3.5486`<br>High-ONP `3.7415` | **All-31 `4.0499` (w `5.5899`)**<br>**AEF-7 `3.5375`**<br>**High-ONP `3.7152`** | **`-0.0203` RMSE (`21/31` wins)**<br>**`-0.0296` wRMSE**<br>**`-0.0263` High-ONP** (beats `all7` `4.0541` on every slice) | `SHIPPED` |
| 2 | **2-Regime Campaign-Accelerating Kalman Walk (`AUSPOL_TREND_CAMP_MULT = "2.5"`, `AUSPOL_TREND_CAMP_DAYS = "30"`)** — widens `sigma_rw` by `2.5x` in `R/trend.R` (`trend_prior_system()`) ONLY when `days_to_election <= 30` using preserved `attr(polls, "election_date")` (across `cycle_polls()`, `trend_as_at()`, `fold.R`), keeping mid-term horizons byte-identical | `32` modern elections (`n = 101` party-election cells) across `h = 1, 7, 28, 90` days + `level_recent_apply(HL=10)` | `h=90d` `3.1175`<br>`h=28d` `2.8623`<br>`h=7d` `2.6154`<br>`h=1d` `2.2254` (ONP `2.4127`) | **`h=90d` `3.1175` (`0.0000` exact)**<br>**`h=28d` `2.8506`**<br>**`h=7d` `2.5071` (`21/32` wins)**<br>**`h=1d` `1.9931` (`27/32` wins; ONP `2.1272`)** | **`h=1d` `-0.2323` RMSE (`t = -3.83`)**<br>**ONP `-0.2855` RMSE**<br>`h=90d` guard passed byte-identically; also improves `HL=10` MAE (`1.4602 -> 1.4459`, `25/32` wins) | `SHIPPED` |
| 3 | **Plackett-Luce `e1` Ranking-Model Flow Blend (`AUSPOL_FLOW_PL_W = "0.10"`)** — blends `10%` of strictly time-forward 3-group Plackett-Luce mixture (`flow_ranking_for(..., setting = "e1")`, jointly fitted on all prior House exclusions + prior Senate four-order ballots including `fed2025 NSW` for `nsw2027`) directly on top of the `65/35` Event-Simplex CE flow blend in `xgb_flow_conditional_override_for()` | `12` modern elections (`2018–2026`, `n = 19,590` rows, `2,222` Final-2 rows, `2,721` NSW OPV rows, `3,863` ONP rows) | All `0.0970` (VoteW `0.1031`)<br>Final-2 `0.0876` (VoteW `0.0869`)<br>NSW OPV `0.0983`<br>ONP `0.1099`<br>`sa2026` F2 `0.1447` | **All `0.0961` (VoteW `0.1021`)**<br>**Final-2 `0.0859` (VoteW `0.0855`)**<br>**NSW OPV `0.0963`**<br>**ONP `0.1084`**<br>**`sa2026` F2 `0.1314`** | **Wins `12/12` modern elections** on All rows, **`9/12` Final-2**, **`2/2` NSW OPV**, **`9/11` ONP**, **`-1.33pp` on `sa2026`** | `SHIPPED` |
| 4 | **Blinded Pre-Election `gemini-decision-2` Scoring for NSW 2027 INDs + Local-Shock Classifier** — extended `build_candidate_dossiers.py` + `score_ind_compass.py` (`--only-election` / `--merge-election`, fixed `surname given` name-order matching for state candidacy history) to score all `28` NSW 2027 IND candidates into `output/ind-compass.csv`; built & calibrated `scripts/score_seat_shocks.py` (`4/4` blinded historical ordering checks pass) | `28` NSW 2027 IND candidates (`9` sitting MPs incl. Pittwater's Jacqui Scruby `0.907` & Sydney's Alex Greenwich `0.953`, `2` elected councillors, `15` bare INDs `0.071`); `5` blinded historical shock cases (`0.009` routine vs `0.731–0.962` disendorsement/ICAC/criminal) | `nsw2027` had `0` rows in `output/ind-compass.csv` (`compass_qual_max = NA` for all 93 NSW seats) | `28` `nsw2027` rows scored (`24` NSW seats populated live for `AUSPOL_XGB_COMPASS = "qual"`); `score_seat_shocks.py` ready for pre-election shock corpus | Closes NSW 2027 IND-quality blind spot; shock classifier audited `4/4` PASS (kept offline until historical OOS backtest) | `SHIPPED` (IND compass) / `STAGED` (shocks) |
| 5 | **Grouped-by-Election `xgb.cv` Early Stopping for Flow XGB & Event-Simplex CE** — replacing fixed `nrounds = 980 / 280` with per-target leave-one-election-out CV early stopping | `21` elections (`30,212` transfer rows) | MeanEl `0.1116`, VoteW `0.1025`, Final-2 `0.1019`, Post-2020 `0.1030` | MeanEl `0.1121`, VoteW `0.1030`, Final-2 `0.1020`, Post-2020 `0.1036` (`5/21` All wins, `8/21` F2 wins) | Cross-election variance triggered premature early stopping (`80–120` rounds for Simplex, `208–571` for std), hurting post-2019 elections; keep `980 / 280` | `REJECTED` |
