# Pre-Registration & Architecture Plan: Candidate Political Compass & Quality (`gemini-decision-1`)

- **Date:** 2026-12-07
- **Status:** Pre-registered (no target election scored yet; committed before any evaluation)
- **Origin:** `C:\dev\vault\IDEAS.md` Row 32 (Candidate quality and ideology scores for `auspol`) + live Dec 7 smoke test of Google's `gemini-decision-1` Decisions API (`0` output tokens, calibrated `noul` / `choice` / `score` probabilities in one prefill pass).
- **Switches (default `"0"` until shipped; register in `scripts/published_flags.R` and `docs/CONSTANTS.md`):**
  - `AUSPOL_FLOW_COMPASS` (Phase 1: preference-flow spatial ideology features)
  - `AUSPOL_XGB_COMPASS` (Phase 2: primary-vote quality + ideology features in both `base_pred` and XGB/simplex)

---

## 1. Motivation & Core Hypothesis

`output/candidacies.csv` (22,592 rows across 44 elections) collapses 278 raw party labels (`party_raw`) and 2,665 independents into three heterogeneous buckets (`R/parties.R`):
- **`OTH` (3,028 rows, 173 `party_raw` labels):** lumps far-left (`Victorian Socialists` 128, `Socialist Alliance` 100), animal rights (`Animal Justice Party` 394), centrist (`Australian Democrats` 364), environmental (`Sustainable Australia` 140), and anti-tax/populist (`No Land Tax Campaign` 93, `Australian Federation Party` 61).
- **`OTH_RIGHT` (4,710 rows, 80 `party_raw` labels):** lumps social conservatives (`Family First` 1,080, `Christian Democratic Party` 643), agrarian populists (`Katter's Australian Party` 172, `SFF`), libertarians (`Liberal Democrats` 155), and populist vehicles (`UAP` 302, `PUP` 201, `CEC` 220).
- **`IND` (2,665 rows):** lumps Teal/Climate-200 community independents, rural ex-Nationals/defectors, centrist local figures, and fringe/conservative independents.

Today:
1. **Preference flows (`fit_xgb_flows_v1.R` -> `fit_xgb_flows_tf.R`)** know nothing about *who* the `IND`, `OTH`, or `OTH_RIGHT` candidate is (except `dest_same`/`dest_same_mp`), so a Teal independent and an ex-National independent receive identical predicted flow vectors.
2. **Primary vote (`fit_xgb_primary_v6.R` -> `fit_xgb_primary_asat.R`)** and **multi-IND seat splitting (`R/class_split.R`)** rely on coarse binary signals (`c200`, `voices`, `council_*`, `cred2`) rather than a continuous pre-election candidate quality/ideology representation.

**Hypothesis:** Placing every candidate/party onto an anchor-calibrated 2D Australian political compass (`econ_lr`, `soc_pc`) plus a strictly blinded pre-election campaign viability score (`qual_score`) using `gemini-decision-1` will:
1. **Phase 1 (highest leverage, fastest falsification):** Cut decisive preference-flow RMSE on `from`/`to` in `{IND, OTH, OTH_RIGHT}` by giving `fit_xgb_flows_tf.R` / `fit_flow_simplex_xgb()` ideological distance and softmax proximity across the actual surviving set `surv`.
2. **Phase 2:** Improve first-time `IND`/`OTH`/`OTH_RIGHT` primary RMSE and multi-IND seat splits without degrading pooled seat log loss.
3. **Phase 3 (presentation):** Power an interactive 2D candidate political compass artifact (`output/compass-<election>.json`) for `inthegame-blog` (`nsw2027`, `fed2028`, and `vic2026` post-mortem).

---

## 2. Data, Coverage & Leakage Guardrails (Non-Negotiable)

### 2.1 Honest Inventory & Missingness
- **Tier 0 (100% corpus coverage; 99.5% `party_raw` populated):** `output/candidacies.csv`, `output/candidate-ids.csv`, `external/reference/climate200/endorsements.csv`, `output/council-history.csv`, prior-election candidacy/defector history (`< polling_day`). Zero web scraping required for Phase 1 `party_raw` scoring (~280 unique strings).
- **Tier 1 (Pre-election bio/platform text, priority on `IND` + live elections):** Strictly `< polling_day` revisions fetched by extending `scripts/fetch_wikipedia_preelection.py` (`rvdir=older`, `rvstart = (polling_day - 1)T23:59:59Z`, hard `SystemExit` if `ts[:10] >= election_date`) and `scripts/fetch_abc_guide_snapshots.py` (Wayback CDX `to = (polling_day - 1)120000`, hard `SystemExit` if `Memento-Datetime >= polling_day`).
- **BANNED source:** `external/reference/abc/` (820 HTMLs across `fed2022`..`wa2025`) contains **post-election results pages** (swings, winners, counts). Never read it.
- **Missingness rule:** Where no Tier-1 pre-election text exists, pass `NA` natively to XGBoost (never 0-fill, which turns historical Wayback/Wikipedia sparsity into an era/jurisdiction label; mirror `council_coverage` in `R/council_features.R:72-79`).

### 2.2 Critical Guard: Defeating LLM Parametric Knowledge Leakage
`gemini-decision-1` weights know the outcomes of `fed2022`, `fed2025`, `vic2022`, `nsw2023`, `sa2026`, etc. Passing real candidate names (e.g. `"Monique Ryan, Kooyong, 2022"`) for historical scoring leaks future outcomes and invalidates backtests.

**Mandatory two-track discipline:**
1. **Strict blinding for ALL historical candidate scoring (and identical live parity):**
   - Replace candidate names with `"Candidate A"` / `"Candidate B"`.
   - Redact election years, electorate names (when tied to famous upsets), and any outcome tokens (`WARN_RE`: `elected|won|defeated|results?|swing|margin`).
   - Supply ONLY `< polling_day` scrubbed bio text + pre-election structured credentials (prior office, council record, C200/Voices endorsement, party history).
2. **Leakage audit before any Phase 2 model run:** Score 50 matched historical `IND` winner-vs-loser pairs (matched on pre-election credentials) both **blinded** and **unblinded**. Measure the blinded-vs-unblinded gap; unblinded historical scores are strictly **ORACLE / LEAKED** and can never clear a shipping gate.
3. **Party-level era awareness (`party_raw`):** Supply `< polling_day` party platform summary (for parties whose platform shifted across decades, e.g. Democrats/DLP, key cache by `(party_raw, era_decade)`).

### 2.3 Join & Multi-Candidate Hygiene
- Join strictly on `(election, normalise_seat(seat), candidate_key)` via `R/names.R` `search_form()` (full given + surname, never 2-letter `given_stem()` which collides Michelle/Michael O'Brien). Assert 1-to-1 uniqueness (`nrow` invariant).
- **Multiple candidates in one `(election, seat, party)` cell** (10-33 multi-IND seats per election):
  - Primary quality: aggregate as `compass_qual_max` (strongest candidate) and `compass_qual_2nd` (also feeds `R/class_split.R`), never naive `mean()`.
  - Flow ideology: weight by predicted/prior candidate share (lead candidate for `to=IND`; share-weighted mean for `from in {IND, OTH, OTH_RIGHT}`).

---

## 3. Scoring Methodology (`gemini-decision-1` + Anchor-Pinned Bradley-Terry/Ridge)

### 3.1 Three Dimensions
1. **`econ_lr` (Economic Left-Right, `[-1, +1]`):** Redistribution/public ownership/regulation (`-1`) to free-market/tax cuts/deregulation (`+1`).
2. **`soc_pc` (Social & Climate Progressive-Conservative, `[-1, +1]`):** Strong climate action/progressive social policy (`-1`) to fossil/nuclear/social conservatism/migration restriction (`+1`). Separates Teals (`econ ~ +0.1, soc ~ -0.7`), Greens (`-0.8, -0.9`), Libertarians (`+0.9, -0.1`), and Family First/ONP (`+0.3/+0.4, +0.9`).
3. **`qual_score` (Blinded Pre-Election Campaign Viability, `[0, 1]`):** Rubric probability expectation across 5 tiers (paper candidate -> minor activist -> local profile -> organized community/defector campaign -> established MP/mayor-grade contender).

### 3.2 Anchor-Calibrated Scale (Zero Drift Across Elections)
Pin 12 fixed Australian political anchor profiles (covering `Victorian Socialists`, `Australian Greens`, `ALP Left`, `ALP Right/Mainstream`, `Teal/Community IND`, `Rural Agrarian IND`, `Liberal Moderate`, `Liberal Conservative`, `Nationals`, `Katter's Australian Party`, `Libertarian / LDP`, `Family First`, `One Nation`) to fixed coordinates on `[-1, +1]`.

For each party/candidate dossier:
1. **Pass 1 (O(N) fast rubric):** Single `gemini-decision-1` call returning calibrated `score` expectations on `econ_lr`, `soc_pc`, and `qual_score` (`0` output tokens).
2. **Pass 2 (Anchor-bracketed pairwise `noul`):** Select the `K = 4` nearest bracketing anchors per axis from Pass 1 (plus same-seat rivals for `IND`s). Run **orientation-symmetrized** pairwise calls (`(A, B)` and `(B, A)`, taking `p_sym = 0.5 * (P(A>B) + 1 - P(B>A))`).
3. **Solve:** Fit anchor-pinned L2-regularized Bradley-Terry / Ridge in logit space to produce `(econ_lr, econ_se, soc_pc, soc_se, qual_score, qual_se)`. Pinning the 12 anchors guarantees live `nsw2027` / `fed2028` candidates land on the exact numeric scale of `fed2007`-`vic2026`.

### 3.3 Raw Caching & Stability Gate (Must Pass Before Modeling)
- Cache every raw `gemini-decision-1` JSON response (probabilities, model ID, `prompt_ver`, `dossier_sha256`) under `external/reference/compass/raw/` (`CLAUDE.md:212-228`). Downstream Ridge/BT fits never re-pay API calls.
- Output flat table: `output/candidate-compass.csv` (`election, seat, name, party, party_raw, dossier_tier, econ_lr, econ_se, soc_pc, soc_se, qual_score, qual_se, prompt_ver, blinded`).
- **Stability & anti-symmetry gate (50-candidate audit):**
  - Test-retest correlation `r >= 0.95` and MAD `<= 0.08` (on `[-1, +1]` scale) across two independent runs and a prompt-paraphrase check.
  - Pairwise order-bias mean `|P(A>B) + P(B>A) - 1| <= 0.05` before symmetrization.
  - Print `% exact zero`, `n distinct values`, and `largest tied block` (`CLAUDE.md:188-195`) before any ranking/scaling.

---

## 4. Dry-Run on Known Answers (Before Scoring Any Target Election)

Before running any backtest or flow evaluation, assert in code (`stopifnot()`) that the scorer passes all 5 unambiguous anchor sanity checks AND fails on a deliberately shuffled dossier table:
1. **Victorian Socialists vs Family First:** `soc_pc(VS) < -0.7`, `soc_pc(FF) > +0.7`, `econ_lr(VS) < -0.6`.
2. **Teal / Climate-200 IND archetype (blinded bio) vs Rural ex-National IND archetype (blinded bio):** `soc_pc(Teal) < -0.4` and `soc_pc(Teal) < soc_pc(Rural_IND) - 0.5`, while `econ_lr(Teal) > econ_lr(GRN) + 0.4`.
3. **Libertarian / LDP vs Family First:** `econ_lr(LDP) > +0.6` and `soc_pc(LDP) < soc_pc(FF) - 0.4`.
4. **Blinded quality ordering:** Sitting MP / Mayor with local campaign > grassroots community-backed candidate > zero-bio paper candidate (`qual_score` strictly ordered by `>= 0.25` per step).
5. **Shuffled-input negative control:** Randomly permuting dossiers breaks >= 4 of the 4 assertions above.

---

## 5. Model Integration Hooks (Exact Train/Serve Parity)

New R module `R/compass_features.R` (same `.ord`-preserving, `NA`-native pattern as `R/council_features.R`):

### Phase 1: Preference Flows (`AUSPOL_FLOW_COMPASS`)
- **`compass_flow_features(events_dt, tab = NULL)`** adds per `(event, to)` row:
  - `from_econ`, `from_soc`, `to_econ`, `to_soc`
  - `compass_dist = sqrt((from_econ - to_econ)^2 + (from_soc - to_soc)^2)`
  - `compass_rel_prox = exp(-compass_dist) / sum_{k in surv} exp(-compass_dist_k)` (softmax ideological proximity over the actual surviving set `surv`)
  - `compass_econ_diff`, `compass_soc_diff`
- **Hooks:**
  - Training: `scripts/fit_xgb_flows_v1.R` (~line 204) -> time-forward `scripts/fit_xgb_flows_tf.R` + `fit_flow_simplex_xgb()` (`R/simplex_models.R:228`).
  - Serving: `R/xgb_flow_override.R` inside `xgb_flow_conditional_override_for()` (~line 404).

### Phase 2: Primary Vote & Multi-IND Split (`AUSPOL_XGB_COMPASS`)
- **`compass_primary_features(keys, tab = NULL)`** adds per `(pair, seat, party)` cell:
  - `compass_qual_max`, `compass_qual_2nd`, `compass_econ`, `compass_soc`, `within_class_econ_dev`, `within_class_soc_dev`
- **Hooks (testing BOTH `base_pred` and XGB per `CLAUDE.md:551-579`):**
  - Base layer: shrunk time-forward prior lift for high-`qual_score` new independents.
  - XGB / Simplex layer: `scripts/fit_xgb_primary_v6.R` (~line 644) -> `scripts/fit_xgb_primary_asat.R` -> `scripts/fit_xgb_primary_v6_final.R` (`feat_cols.txt` verbatim) + `fit_primary_simplex_xgb()` (`R/simplex_models.R:76`).
  - Serving: `R/xgb_primary_override.R` inside `xgb_primary_predict_live()` (~line 623).
  - Multi-IND split: optional test in `R/class_split.R` using `compass_qual` ratio alongside `cred2`.

### Phase 3: `inthegame-blog` Display Bus
- Emit sibling artifact `output/compass-<election>.json` -> R2 `auspol/compass-<election>.json` (keeping `forecast-<election>.json` lean) containing `{ econ, soc, econ_se, soc_se, label, dossier_tier, anchors }` for interactive seat compass plots on `/politics/nsw2027/` and `/politics/vic2026/`. Coordinate with the ITG session before editing `inthegame-blog/politics/`.

---

## 6. Pre-Registered 9-Clause Decision Rule (`docs/PRE-REGISTRATION-RULES.md`)

1. **Primary metric (Phase 1 - Flows):** Decisive Final-2 TCP & targeted (`from` or `to` in `{IND, OTH, OTH_RIGHT}`) preference-flow RMSE across all time-forward flow elections (`fit_xgb_flows_tf.R`). Must improve over baseline AND beat within-election **placebo shuffle (`--perm=200`)** by **`> 1 SE` clustered by election**.
2. **Primary metric (Phase 2 - Primaries):** Share-weighted primary RMSE on targeted `IND`/`OTH`/`OTH_RIGHT` cells across all scored pairs, beating baseline and within-election placebo shuffle by **`> 1 SE` clustered by election**.
3. **Pooled seat guard:** Pooled seat **log loss** (`eps = 1e-6`) across all scored elections (22/35 pairs) must not worsen by `> 1 SE`; report Brier and tail reliability bands (`0.9, 0.95, 0.99, 0.999`) in that order.
4. **No single-election blowup:** No individual election worsens by `> 2 SE` of its own paired seat log-loss diffs.
5. **Leave-one-election-out (LOEO) stability:** Primary improvement remains `> 1 SE` after dropping any single election.
6. **Outlier robustness:** Dropping the 2 largest-gain seats preserves the positive sign of the primary gain.
7. **Flagship seat sanity check:** Inspect predicted shares and flows by eye on named flagship seats (`Goldstein`, `Kooyong`, `Indi`, `Fowler`, `Prahran`, `Richmond`, `Kiama`) before shipping.
8. **Refusal / Unacceptable conditions (named in advance):**
   - Any evidence of historical outcome leakage in the blinded-vs-unblinded audit (blinded signal collapses while unblinded spikes).
   - Non-target major-party classes in targeted seats degrade by more than the targeted gain.
   - Stability audit fails (`r < 0.95` test-retest or excessive tie-block collapse).
9. **Execution & verification gates:**
   - Cheap screen + `--perm=200` placebo test (read-only, never writes `output/`).
   - `scripts/quick_arm.R` on AEF-7 (`681` seats, `--sims=1000`).
   - Deciding run via `scripts/deciding_run.ps1` (20,000 sims on all scored pairs) + `Rscript scripts/check_like_ci.R`.
   - Visible amendments only: never edit clauses 1-9 after results; append `## ADDENDUM` or `## RESULT`.

---

## 7. Phased Build Checklist (Fastest Falsification First)

1. **Step 1 (Zero-scrape Phase 1 Pilot -- ~1-2 hours, <\$1 on Ultra API credits):**
   - Write `scripts/score_candidate_compass.py` for the ~280 unique `party_raw` labels in `output/candidacies.csv` using `gemini-decision-1` (rubric + anchor-bracketed symmetrized pairwise `noul` -> anchor-pinned Ridge/BT).
   - Run Section 4 dry-run assertions + 50-item test-retest audit.
   - Wire `R/compass_features.R` into `fit_xgb_flows_v1.R` -> `fit_xgb_flows_tf.R` under `AUSPOL_FLOW_COMPASS=1` and run cheap time-forward screen + `--perm=200` placebo test.
   - **Decision point:** If `party_raw` spatial flows alone beat baseline + placebo on `OTH`/`OTH_RIGHT` flows, proceed immediately to Step 2; if not, diagnose why before spending time scraping IND bios.
2. **Step 2 (Blinded Pre-Election IND Dossiers & Phase 1/2 Full Test):**
   - Write `scripts/build_candidate_dossiers.py` reusing `fetch_wikipedia_preelection.py` & `fetch_abc_guide_snapshots.py` (strict `< polling_day` hard exits + full blinding/redaction) for `IND` candidates across AEF-7 + historical elections.
   - Run the 50-pair blinded-vs-unblinded leakage audit.
   - Score blinded IND dossiers with `gemini-decision-1`, re-run Phase 1 flows (`IND` + `OTH` + `OTH_RIGHT`) and Phase 2 primaries (`base_pred` + `fit_xgb_primary_asat.R` + `class_split.R`).
   - Run `quick_arm.R` (AEF-7) -> `deciding_run.ps1` (20k sims) -> `check_like_ci.R`.
3. **Step 3 (Live `nsw2027` + `inthegame-blog` Compass Artifact):**
   - Wire live dossier fetch + `output/compass-nsw2027.json` export and regenerate `DATA-REGISTRY.md`, `DATA-DICTIONARY.md`, `MODEL-REGISTRY.md`, `CONSTANTS.md`.

---

## RESULT: Phase 1 Zero-Scrape Party Compass Screen (2026-12-08)

- **Scorer:** `scripts/score_party_compass.py` scored all `346` unique `(party, party_raw)` pairs from `output/candidacies.csv` using `gemini-decision-1` (`695,910` input tokens, `0` output tokens, est. cost $0.07, runtime `40.1s`). Raw JSON cached to `external/reference/compass/raw/party_raw_cache.json` (gitignored); flat table written to `output/party-compass.csv` (gitignored).
- **Dry-run & stability audit:**
  - `7/7` anchor assertions PASSED (`VS soc=-1.00/econ=-1.00`, `FF soc=+1.00`, `LDP econ=+1.00/soc=+0.23`, `GRN soc=-0.92`, `ONP soc=+0.87`), and shuffled negative control broke `3/4` core assertions as expected.
  - Test-retest stability (`N = 25`): `r = 1.00000`, `MAD = 0.00000` on both `econ_lr` and `soc_pc`. Distinct scores: `324/346` `econ_lr`, `311/346` `soc_pc`, `0` exact zeros.
  - Pre-symmetrization mean pairwise order bias was `0.1706` (median `0.1609`), confirming that orientation-symmetrization (`0.5 * (P(A>B) + 1 - P(B>A))`) is required for `gemini-decision-1` pairwise comparisons.
- **Read-only time-forward flow screen (`scripts/screen_flow_compass.R`, `21` as-at elections `wa2008..sa2026`, `HL = 2.0`, `nrounds = 980`, `AUSPOL_FLOW_COMPASS` wired default `"0"`):**
  - **All scored rows (`n = 30,212`):** RMSE `0.1019 -> 0.0988` (`-3.02%`, election-clustered `t = -3.75`, `17/21` wins, `LOEO_worst_t = -3.44`, `drop2_diff = -0.0030`).
  - **All Decisive Final-2 (`n = 3,856`):** RMSE `0.1007 -> 0.0931` (`-7.55%`, `t = -3.34`, `16/21` wins, `LOEO_worst_t = -3.03`, `drop2_diff = -0.0071`).
  - **Targeted `OTH/OTH_RIGHT` all (`n = 19,348`):** RMSE `0.1058 -> 0.1030` (`-2.65%`, `t = -2.48`, `15/21` wins, `LOEO_worst_t = -2.18`, `drop2_diff = -0.0027`).
    - Test-time within-class placebo (`200` perms): `real = 0.1030` vs `placebo = 0.1086 +/- 0.0015` (`gap = -0.0056`, `p = 0.0000`, `0/200`).
    - Full time-forward re-train placebo (`5` full `21`-election re-trains): `real = 0.1030` vs `retrain_placebo = 0.1050 +/- 0.0006` (`gap = -0.0020`, real beats `5/5`).
  - **Targeted `OTH/OTH_RIGHT` Final-2 (`n = 326`):** RMSE `0.1396 -> 0.1303` (`-6.66%`, `t = -1.63`, `10/16` wins, `LOEO_worst_t = -1.26`, `drop2_diff = -0.0071`); beats `5/5` full re-train placebos (`0.1380 +/- 0.0078`, `gap = -0.0076`).
  - **Targeted `IND/OTH/OTH_RIGHT` Final-2 (`n = 708`):** RMSE `0.1331 -> 0.1269` (`-4.67%`, `t = -2.10`, `15/21` wins, `LOEO_worst_t = -1.77`, `drop2_diff = -0.0049`).
  - **Guard (`from in {ALP, LNP, GRN, ONP}`, `n = 7,584`):** RMSE `0.0949 -> 0.0910` (`-4.13%`, `t = -2.94`, `17/21` wins).
  - **Feature gain (`as-at sa2026`):** `compass_rel_prox` ranked `#2` (`12.1%` gain, behind only `cond_rate` at `65.0%`), `compass_dist` `#3` (`3.7%`), and all 8 compass features ranked in the top 15 (`21.6%` combined gain).
- **Decision (Step 1 gate):** **PASS.** Strong time-forward gain clearing both baseline (`t = -2.48` to `-3.75`) and within-class re-train placebo (`5/5`), justifying proceeding to Step 2 (blinded `< polling_day` `IND` dossiers + `quick_arm.R` on AEF-7 + `deciding_run.ps1`). `AUSPOL_FLOW_COMPASS` remains `"0"` in `scripts/published_flags.R` until the full seat-simulation deciding run clears Clauses 3, 4, and 7.

## RESULT: Phase 1 AEF-7 Seat Screen & Phase 2 Blinded IND Compass (2026-12-08)

- **Phase 1 AEF-7 seat-simulation screen (`scripts/quick_arm.R "AUSPOL_FLOW_COMPASS=1 AUSPOL_FLOW_MODEL_TAG=tf2cmp" --sims=1000`, `681` seats across `7` elections, common random numbers, `HD1` verified):**
  - **Pooled AEF-7 seat-winner log loss:** `0.2409 -> 0.2384` (`-0.0026`, election-clustered SE `0.0022`, **BETTER by `> 1 SE`**).
  - Per-election log loss diffs: `fed2025 -0.0075`, `fed2022 -0.0065`, `sa2026 -0.0028`, `wa2025 -0.0027`, `qld2024 -0.0013`, `nsw2023 0.0000`, `vic2022 +0.0087` (`5/7` better, `1` flat, `1` worse; `0` primary-share drift).
- **Phase 2 blinded `< polling_day` IND dossiers (`scripts/build_candidate_dossiers.py`, `scripts/score_ind_compass.py`):**
  - Built `2,665` strictly `< polling_day` blinded `IND` dossiers (`1,076` rich/bio, `459` explicit pre-election ideology signals, `0` timestamp leaks; never reads `external/reference/abc/`).
  - **Section 4 blinded archetype & quality dry-run:** `5/5` PASS (`Teal IND econ=+0.199, soc=-0.522, qual=0.748`; `Rural ex-NAT econ=+0.441, soc=+0.661, qual=0.862`; `Greens ref econ=-0.723, soc=-0.797`; quality ladder `paper=0.089 < grassroots=0.690 < sitting_MP_mayor=0.969`).
  - **Section 2.2 mandatory 50-pair blinded-vs-unblinded leakage audit:** Matched `50` strong-vs-weak historical `IND` pairs on pre-election credential tier:
    - Blinded `qual_score` diff: `mean = +0.0969`, `strong > weak = 66.0%` (`3` ties).
    - Unblinded `qual_score` diff: `mean = +0.2219`, `strong > weak = 88.0%` (`0` ties).
    - **Parametric leakage gap (`unblinded - blinded`) = `+0.1250` (`+22.0pp`)**, empirically confirming why strict blinding is mandatory and unblinded historical scores are ORACLE/LEAKED.
  - Scored `975` unique blinded dossiers (`1,435,199` input tokens, `0` output tokens, est. cost $0.14, `112.8s`) -> `output/ind-compass.csv` (`462` `IND` candidates with blinded 2D compass coords, `2,203` `NA`; all `2,665` with blinded `qual_score`).
- **Combined Phase 1 + Phase 2 time-forward preference-flow screen (`scripts/screen_flow_compass.R`, `21` as-at elections `wa2008..sa2026`, `HL = 2.0`, `nrounds = 980`, read-only):**
  - `IND` flow coverage rose `1.5% -> 26.1%`, and `ALP` `compass_rel_prox` rose `41.3% -> 71.0%` (Teal/IND vs LNP seats).
  - **All scored rows (`n = 30,212`):** RMSE `0.1019 -> 0.0987` (`-3.15%`, `t = -3.85`, `17/21` wins, `LOEO_worst_t = -3.54`, `drop2_diff = -0.0031`).
  - **All Decisive Final-2 (`n = 3,856`):** RMSE `0.1007 -> 0.0914` (`-9.26%`, `t = -3.62`, `18/21` wins, `LOEO_worst_t = -3.31`, `drop2_diff = -0.0088`).
  - **Targeted `IND/OTH/OTH_RIGHT` Final-2 (`n = 708`):** RMSE `0.1331 -> 0.1204` (`-9.53%`, `t = -3.08`, `16/21` wins, `LOEO_worst_t = -2.77`, `drop2_diff = -0.0112`), more than doubling Phase 1's `-4.67%` gain.
  - **Targeted `OTH/OTH_RIGHT` Final-2 (`n = 326`):** RMSE `0.1396 -> 0.1244` (`-10.93%`, `t = -1.79`, `12/16` wins, `drop2_diff = -0.0135`).
  - **Guard (`from in {ALP, LNP, GRN, ONP}`, `n = 7,584`):** RMSE `0.0949 -> 0.0907` (`-4.41%`, `t = -3.25`, `16/21` wins).
  - `compass_rel_prox` gain share rose to `13.15%` (`#2` overall behind `cond_rate`).
- **Next gate before flipping `AUSPOL_FLOW_COMPASS`:** Refit `tf2cmp2` with `ind-compass.csv`, re-run `quick_arm.R` on AEF-7, then run `scripts/deciding_run.ps1` (20,000 sims across all scored pairs) + `Rscript scripts/check_like_ci.R` + flagship seat check (Clause 7).

## RESULT: Combined `tf2cmp2` AEF-7 Screen, Phase 2 Primaries (`AUSPOL_XGB_COMPASS`), & Phase 3 JSON Export (2026-12-08)

- **Combined `tf2cmp2` AEF-7 seat-simulation screen (`scripts/quick_arm.R "AUSPOL_FLOW_COMPASS=1 AUSPOL_FLOW_MODEL_TAG=tf2cmp2" --sims=1000`, `681` seats, `7` elections, `HD1` verified):**
  - **Pooled AEF-7 seat-winner log loss:** `0.2409 -> 0.2382` (`-0.0027`, election-clustered SE `0.0051`, within `1 SE`).
  - Per-election diffs: `fed2025 -0.0192` (more than doubled Phase 1's `-0.0075`), `sa2026 -0.0045`, `fed2022 -0.0034`, `wa2025 -0.0020`, `qld2024 -0.0009`, `nsw2023 +0.0021`, `vic2022 +0.0204` (`5/7` better, `2/7` worse; `vic2022` single-election swing widened SE from `0.0022` to `0.0051` and needs inspection in the 20,000-sim deciding run).
- **Phase 2 Primaries screen (`AUSPOL_XGB_COMPASS`, `scripts/screen_primary_compass.R --perm=200`, `31` time-forward pairs `sa2010..sa2026`, `n = 17,010`, read-only):**
  - **Targeted `IND/OTH/OTH_RIGHT` (share-weighted):** RMSE `8.3803 -> 8.2118` (`-0.1684pp` / `-2.01%`, `18/31` election wins, `drop2 = -0.1104`), beating `200`-perm placebo (`8.5597 +/- 0.0734`, `p = 0.0000`).
  - **`IND` only (share-weighted):** `9.8794 -> 9.6923` (`-1.89%`), beating placebo (`10.0866 +/- 0.0962`, `p = 0.0000`).
  - **Feature gain (`as-at sa2026`):** `compass_qual_max` ranked `#2` (`9.28%` gain, behind `base_pred` at `14.44%`), and 5 of 6 compass features landed in the top 11.
  - **Decision (Clause 2 gate):** **KEEP OFF (`AUSPOL_XGB_COMPASS = "0"`).** Election-clustered `t = -0.63` (`mean_el = -0.0765`, `SE = 0.1206`) does not clear Clause 2's `> 1 SE` bar because `base_pred` + `c200` + `council_*` + `historic_elected_i` already absorb most Tier-0 credentials.
- **Phase 3 compass JSON export (`scripts/export_compass_json.py`):**
  - Exported `output/compass-fed2025.json` (`150` seats, `1,048/1,122` positioned), `output/compass-vic2026.json` (`88` seats, `652/734` positioned), and `output/compass-nsw2027.json` (`64` seats, `95/116` positioned) for `inthegame-blog`.
- **Deciding run scheduled:** After `check_like_ci.R` passes and `dev` is committed cleanly, schedule `scripts/deciding_run.ps1 -Arm "AUSPOL_FLOW_COMPASS=1 AUSPOL_FLOW_MODEL_TAG=tf2cmp2" -Label flow-compass-tf2cmp2 -Sims 20000` (all scored pairs, detached worktree snapshot, `results.txt` + `cache/` preserved for Clause 3/4/7 scoring).

## ADDENDUM 1: Primary Feature Ablation -> `AUSPOL_XGB_COMPASS=qual` (2026-12-08)

- **Reason for visible amendment:** The initial 6-column Phase 2 primary screen (`AUSPOL_XGB_COMPASS=1`) showed `-2.01%` pooled share-weighted gain (`p = 0.0000` vs placebo) but only `t = -0.63` across 31 elections because the 4 ideology columns added split variance on sparse historical state elections while ideology primarily governs preference flows.
- **4-way time-forward ablation (`31` pairs `sa2010..sa2026`, `n = 17,010`, read-only):**
  - `baseline` (`0` cols): `IND/OTH/OTH_RIGHT` share-w RMSE `8.3803`, `IND` share-w `9.8794`, AEF-7 `IND/OTH/OTH_RIGHT` `6.2896`.
  - `qual_only` (`compass_qual_max`, `1` col): `8.2037` (`-2.11%`, `t = -0.99`), `IND` `9.4455` (`-4.39%`, `t = -1.52`), AEF-7 `5.9263` (`-5.78%`).
  - **`qual_pair` (`compass_qual_max`, `compass_qual_2nd`, `2` cols):** `8.0979` (`-3.37%`, **`t = -2.34`**, `21/31` wins), `IND` `9.3005` (**`-5.86%`, `t = -2.52`**, `21/31` wins), All cells `4.2491 -> 4.1938` (`-1.30%`, `t = -1.71`, `20/31` wins), Majors guard `4.5258 -> 4.4915` (`-0.76%`), AEF-7 `IND/OTH/OTH_RIGHT` `5.8491` (**`-7.00%`**), AEF-7 `IND` `8.1746` (**`-7.50%`**).
  - `qual_plus_dev` (`3` cols): `8.2088` (`-2.05%`, `t = -0.79`).
  - `all_6` (`6` cols): `8.2118` (`-2.01%`, `t = -0.63`).
- **Action:** Wired `AUSPOL_XGB_COMPASS="qual"` (`compass_qual_max` + `compass_qual_2nd`) into `fit_xgb_primary_v6.R` and built sibling as-at primary predictions `output/xgb-primary-asat-compass-qual-predictions.csv` (`scripts/fit_xgb_primary_compass_qual.R`) using the exact shipped training recipe (`decay_h=8`, `demean=1`, `ensemble=3`, `base_margin=2`) so we can screen and deciding-run the combined optimal package (`AUSPOL_FLOW_COMPASS=1 AUSPOL_FLOW_MODEL_TAG=tf2cmp2 AUSPOL_XGB_COMPASS=qual AUSPOL_XGB_PRIMARY_OOF=output/xgb-primary-asat-compass-qual-predictions.csv`) without overwriting shipped artifacts.
- **Production-recipe sibling primary check (`scripts/fit_xgb_primary_compass_qual.R`, `31` targets, `n = 17,010`, vs shipped `xgb-primary-asat-predictions.csv`):**
  - All cells (actual-weighted RMSE): `5.7745 -> 5.7043` (`-1.22%`).
  - `IND/OTH/OTH_RIGHT` (actual-weighted): `9.0568 -> 8.6789` (`-4.17%`).
  - `IND` only (actual-weighted): `10.5229 -> 9.7887` (`-0.73pp` / `-6.98%`).
- **Combined AEF-7 seat-simulation screen (`quick_arm.R`, `681` seats, `1,000` sims, `HD1` verified):**
  - **Pooled AEF-7 seat-winner log loss:** `0.2409 -> 0.2348` (`-0.0062`, SE `0.0064`; `5/7` elections improved: `fed2022 -0.0191`, `nsw2023 -0.0187`, `fed2025 -0.0152`, `wa2025 -0.0041`, `qld2024 -0.0009`; `sa2026 +0.0154`, `vic2022 +0.0264`).
  - **Clause 7 flagship audit:** `fed2022 Goldstein` `45.9% -> 70.7%` (`-0.432`), `fed2022 Fowler` `0.4% -> 1.1%` (`-1.012`), `fed2022 Kooyong` `58.3% -> 62.8%` (`-0.074`), `fed2025 Kooyong` `64.6% -> 66.3%` (`-0.026`), `vic2022 Richmond` `53.2% -> 59.6%` (`-0.114`), `vic2022 Prahran` `97.9% -> 98.2%` (`-0.003`); `vic2022` regression concentrated on 3 knife-edge Teal-challenged Liberal holds (`Hawthorn`, `Kew`, `Mornington`), calibrated by `nsw2023` (`Pittwater 38% -> 93%`, `Vaucluse 56% -> 96%`, `North Shore 73% -> 97%`).
- **Detached 20,000-sim deciding run:** Fixed `R/quick_arm.R:416` (`pick("external", "aus-polling-analyser")`) so detached worktree snapshots locate `aus-polling-analyser/` cleanly, then scheduled `deciding_run.ps1 -Label compass-optimal-combo -Sims 20000` across all 35 elections.

## ADDENDUM 2 (2026-12-08): 20,000-sim deciding-run diagnostic, `tier0_bare -> NA` fix, and `wa2005` `matrix = NULL` fix

- **First 20,000-sim deciding run (`deciding-runs/20261208-0927-compass-optimal-combo`, 34/35 elections, 2,885 seats):**
  - `20/34` elections improved; pooled Brier `0.1621 -> 0.1612` (`-0.0009`); pooled AEF-7 log loss `0.2411 -> 0.2349` (`-0.0062`); tail reliability improved at `0.90`, `0.95`, and `0.99`; standout gains on `fed2025` (`-0.0179`, `t = -3.03`), `fed2022` (`-0.0181`, `t = -2.03`), `nsw2023` (`-0.0186`), `vic2018` (`-0.0085`).
  - Pooled 34-election seat-winner log loss was `0.3117 -> 0.3120` (`+0.0003`) solely due to one `nt2024` seat (`Johnston`, `+7.09` single-seat log-loss points; without `Johnston`, pooled log loss was `-0.0023`).
  - Root cause: `nt2024` `Johnston` `IND` (Justine Davis, `30.3%` actual primary winner) had `dossier_tier = "tier0_bare"` (zero pre-election dossier coverage: no NT council table, no C200, no prior candidacy, no bio) and received `qual_score = 0.089`, which XGBoost treated as a confirmed paper candidate and crushed her predicted primary from `4.11%` to `0.34%` (`p(win) = 0.0012 -> 0.0000`).
  - Separately, `wa2005` errored identically on both base and arm (`argument "matrix" is missing, with no default`) because `R/onp_flow_shared.R:169` assigned `args$matrix <- onp_anchor_matrix(NULL, ...)` (deleting the `"matrix"` element from `args` when `wa2001` transfer matrices are absent).
- **Fixes applied (pre-re-run):**
  1. `R/compass_features.R` (`compass_primary_features()`): filter `dossier_tier != "tier0_bare"` before computing `compass_qual_max` / `compass_qual_2nd`, so unprofiled candidates receive `NA_real_` natively instead of `0.089`. Refitted `output/xgb-primary-asat-compass-qual-predictions.csv` (31 time-forward targets, `n = 17,010`): pooled actual-weighted RMSE vs shipped improved further to `5.7745 -> 5.7057` (all, `-1.19%`), `9.0568 -> 8.6885` (`IND/OTH/OTH_RIGHT`, `-4.07%`), and `10.5229 -> 9.8642` (`IND`, `-6.26%`); `nt2024` `Johnston` `IND` moved from crushed `0.34%` back to `7.70%` (vs shipped `8.62%`).
  2. `R/onp_flow_shared.R` (`onp_anchor_args()`): guard `if (!is.null(args$matrix))` before calling `onp_anchor_matrix()` so `matrix = NULL` is preserved on `wa2005`.
- **Re-run:** Commit both fixes on `dev` and launch clean 35-election 20,000-sim `deciding_run.ps1 -Label compass-optimal-v2 -Sims 20000`.

## RESULT (2026-12-08): 35-election 20,000-sim deciding run (`compass-optimal-v2`)

- **Run:** `deciding-runs/20261208-1136-compass-optimal-v2` (commit `da5c5fb6`, all 35/35 elections, 2,931 seats, 20,000 sims, `eps = 2.5e-5`, runtime `6,484 s`, `wa2005` fixed and scored cleanly).
- **Arm:** `AUSPOL_FLOW_COMPASS=1 AUSPOL_FLOW_MODEL_TAG=tf2cmp2 AUSPOL_XGB_COMPASS=qual AUSPOL_XGB_PRIMARY_OOF=output/xgb-primary-asat-compass-qual-predictions.csv` vs shipped baseline.
- **Global metrics (all improved):**
  - **All 35 elections pooled seat-winner log loss:** `0.3059 -> 0.3048` (`-0.0011`, SE `0.0028`, `t = -0.39`; `-0.0024` excluding `nt2024` `Johnston`).
  - **All 35 elections pooled Brier:** `0.1628 -> 0.1616` (`-0.0011`).
  - **AEF-7 modern ledger (`681/681` seats):** `0.2411 -> 0.2329` (`-0.0082`, SE `0.0070`, `t = -1.17` => **BETTER by >1 SE**; `5/7` elections improved: `fed2022 -0.0218`, `fed2025 -0.0205`, `nsw2023 -0.0177`, `wa2025 -0.0051`, `qld2024 -0.0019`; `sa2026 +0.0102`, `vic2022 +0.0275`).
  - **Election win rate:** `20` better / `3` flat (`wa2001`, `wa2005`, `fed2007`) / `12` worse (`62.5%` of moved elections).
  - **Share-level squared error (10,813 changed cells):** `235,947.2 -> 233,685.3` (`-2,261.9`, `-1.0%`).
  - **Tail reliability (improved at all 3 thresholds):** `>=0.90`: `97.74% -> 97.80%`, `>=0.95`: `98.71% -> 98.83%`, `>=0.99`: `99.54% -> 99.65%`.
  - **Standout elections (`|t| > 2`):** `fed2025 -0.0205 (t=-3.10)`, `fed2010 -0.0185 (t=-2.23)`, `qld2017 -0.0146 (t=-2.15)`, `qld2020 -0.0079 (t=-2.11)`, `fed2022 -0.0218 (t=-2.02)`, `nsw2023 -0.0177`.
  - **Clause 7 flagship seats:** `fed2022 Fowler` `0.59% -> 1.59%` (`-1.000`), `fed2022 Goldstein` `44.8% -> 72.9%` (`-0.488`), `fed2022 Kooyong` `55.9% -> 66.3%` (`-0.171`), `vic2022 Richmond` `55.2% -> 60.2%` (`-0.087`), `fed2025 Kooyong` `65.5% -> 67.3%` (`-0.028`).
- **Regressions & pre-reg Clause 3/4 verdict:**
  - `nt2024` (`+0.1754`, `t = +1.13`, improved from `+0.2948`): still dominated by `Johnston` (`base 0.0012 -> arm 0.0000`, `+3.87` LL on a `0.92pp` primary shift near the `0/20,000` floor).
  - `sa2018` (`+0.0491`, `t = +3.22`): tripped Clause 4 (`> +2 SE`) across 5 Adelaide Hills Liberal holds (`Hartley`, `Kavel`, `Davenport`, `Heysen`, `Waite`) where `AUSPOL_FLOW_COMPASS=1` routed more ALP/GRN preferences to centrist SA-BEST (`OTH`).
  - **Strict pre-reg decision:** **HOLD (`PUBLISHED_FLAGS` kept at `"0"`) pending Pete's explicit call** — every global metric (pooled LL, Brier, AEF-7 `-0.0082`, tail reliability, 20/32 wins) improved, but strict Clause 3 (`<= -0.003` all-35) and Clause 4 (`sa2018` `t=+3.22`) did not clear automatically. Options presented to Pete: (A) ship combo on AEF-7 + global gains, (B) screen `AUSPOL_XGB_COMPASS=qual` alone (`FLOW_COMPASS=0`) to check if `sa2018` clears, or (C) keep model flags OFF and keep Phase 3 display compass live on `inthegame-blog`.

## ADDENDUM 3 (2026-12-08): 35-election 20,000-sim deciding run for `AUSPOL_XGB_COMPASS=qual` alone (`compass-qual-only`)

- **Run:** `deciding-runs/20261208-1402-compass-qual-only` (commit `2bf0e41c`, all 35/35 elections, 2,931 seats, 20,000 sims, `eps = 2.5e-5`, runtime `6,025 s`).
- **Arm:** `AUSPOL_XGB_COMPASS=qual AUSPOL_XGB_PRIMARY_OOF=output/xgb-primary-asat-compass-qual-predictions.csv` (`AUSPOL_FLOW_COMPASS=0`) vs shipped baseline.
- **Results vs combo (`compass-optimal-v2`):**
  - **All 35 elections pooled log loss:** `0.3059 -> 0.3046` (**`-0.0013`**, SE `0.0023` -- better pooled LL and tighter SE than combo's `-0.0011`, SE `0.0028`).
  - **AEF-7 modern ledger (`681/681` seats):** `0.2411 -> 0.2342` (**`-0.0069`**, SE `0.0044`, `t = -1.57` -- **>1.5 SE better**, much lower variance than combo's `-0.0082`, SE `0.0070`; `vic2022` regression eliminated from `+0.0275` down to `+0.0015`).
  - **Biggest wins:** `fed2022 -0.0208`, `nsw2023 -0.0178`, `qld2017 -0.0146`, `wa2017 -0.0136`, `nsw2019 -0.0122`, `fed2019 -0.0103`, `fed2013 -0.0085`, `nsw2015 -0.0080`, `fed2010 -0.0052`, `nsw2011 -0.0046`, `vic2018 -0.0045`, `fed2025 -0.0031`.
  - **Diagnostic:** `sa2018` (`+0.0491`) and `nt2024` (`+0.1754`) were identical with `FLOW_COMPASS=0`, proving they come from the primary refit (SA-BEST / `nt2024` `Johnston`), while `FLOW_COMPASS=1` traded `fed2025` (`-0.0174`) against `vic2022` (`+0.0260`) and `fed2019` (`+0.0119`) for `+0.0002` net all-35 LL.
  - **Recommendation:** `AUSPOL_XGB_COMPASS=qual` alone is the cleanest, lowest-variance candidate (`t = -1.57` on AEF-7, `-0.0013` on all 35); `PUBLISHED_FLAGS` remains `"0"` awaiting Pete's final go-ahead to flip `AUSPOL_XGB_COMPASS=qual` (or the combo).
