# auspol: working guide & operational reference

Detailed operational rules, harness mechanics, formulas, and dual-path traps
moved out of `CLAUDE.md` during the 2026-12-24 Christmas Clean so `CLAUDE.md`
stays concise while preserving all institutional knowledge. Historical incident
narratives and numbers also live in `docs/reference/claude-md-incident-detail.md`.

## 1. CI parity (`scripts/check_like_ci.R`)

```powershell
powershell.exe -Command 'Rscript "scripts/check_like_ci.R"'
```

CI runs tests with **no anchor data** (`external/aus-polling-analyser/` absent)
and `R CMD check --as-cran` with **warnings as errors**. Local `devtools::test()`
proves neither because developer machines carry the anchor clone.

- `R CMD check --no-tests` skips itself when every file included in the package
  build is byte-identical to `output/.check-like-ci-last-clean.txt`.
- `--force-tests` forces the full test suite even when non-doc tracked files are
  unchanged.
- `--force-check` runs `R CMD check` even on an unchanged package fingerprint.
- `--with-check-tests` also runs the test suite inside `R CMD check`, matching CI.
- `--tests-only` is for local iteration only — never use it before pushing to a
  branch with an open PR.
- Changing any exported function's signature requires `devtools::document()` in
  the same commit (a stale `.Rd` is a WARNING, which CI treats as an error).

## 2. Negative results & "ask what the system already has"

Before reporting that a model, feature, or design "doesn't work":

1. When Pete says "fit an xgboost on it", fit it (`xgb.cv`, early stopping),
   report it beside the alternative, and let measurement decide — do not argue
   from `n`.
2. State the feature count against what was available (e.g., "AUC 0.75 using 7
   of 25 features").
3. If the convenient input is a summary file, go back to the source
   (`output/xgb-primary-v6-features.csv` exists for this).
4. A refusal requires the same evidence bar as a ship.
5. Before accepting a limitation as "deliberate design", grep `R/` and
   `scripts/` for what already computes that quantity, re-read
   `ARCHITECTURE.md`, and distinguish between "Pete chose this", "coded this way",
   and "true constraint" (`AUSPOL_LEVEL_MODE`, default `"pred"`, controls
   `state_mean` in `fit_seats_full.R`).

## 3. Recurring code & data hazards

**Prove a check fails on a deliberately broken input before trusting it to
pass.** Worked examples: `ARCHITECTURE.md` ("Recurring hazards") and
`docs/reference/claude-md-incident-detail.md`.

- **`data.table` NSE**: Any argument or local sharing a column name binds to the
  column inside `dt[...]`, even when qualified with `$` on one side
  (`raw[raw$election == election]` became always-TRUE). Copy arguments to
  differently named locals and compute masks outside `[`. Avoid naming a table
  the same as a column (`party[party$seat == seat, ]`), and avoid a column named
  `key` (collides with `data.table(key=)`).
- **Absence of evidence read as certainty**: A `0%` lookup row for a destination
  that never co-occurred, renormalised over remaining parties, hands them 100%
  of transfers. Smooth sparse tables toward uniform.
- **Size floor != completeness check**: A truncated 65,536-byte download passed
  a `> 2000` guard and dropped a seat. Verify structural completeness (closing
  tags / parsed row counts), not byte length.
- **`[[` on a missing atomic-vector name THROWS**, bypassing `is.null()`. Use
  `[` and test `is.na()`.
- **`v[setdiff(names(v), x)]` drops every duplicate entry named `x`**. Validate
  unique names at boundaries.
- **Leakage**: Backtests may use only information knowable before the target
  election (flows, hyperparameters, `as_of` dates). **Leave-one-out is NOT
  time-forward** (it trains on later elections). Check what every subtracted
  reference IS (`state_poll_dev` once subtracted the actual national swing).
- **Vacuous guards**: `all()` on empty set is `TRUE`; `which()` drops `NA`;
  `NA <= 0` is `NA`; `data.table` silently drops a column assigned `NULL`; an
  `| is.na(x)` escape passes on the exact bad input it should catch.
- **Incumbency & party truth**: `load_seats(Y)$incumbent` reflects current
  holders (contaminated by by-elections) and uses anchor party labels (e.g.
  SFF as `IND` vs our `OTH_RIGHT`). Use declared results for previous winners
  and `classify_party()` over primary vote data as the single source of truth.
- **Backgrounded edits + runs**: Never chain a file edit and dependent runs in
  one backgrounded command; if the edit fails, downstream runs execute old code.
  Every diagnostic must print what it applied.
- **Check-code grep**: Don't anchor on quotes (`cat(sprintf("\nG3 ...`); the
  authoritative registry is in `ARCHITECTURE.md` and enforced by
  `tests/testthat/test-check-code-collisions.R`.
- **Subgroup-constant filler columns**: Trees split on filler constants (e.g.
  `state_elec_gap = 999` on non-federal rows moved 96% of non-federal
  predictions by up to 5.87 pts). Fit partial-corpus features separately or omit.
- **Percentiles of mostly-tied variables**: Before percentile-ranking, print
  percent exactly zero, distinct values, and largest tied block. `jump` is
  51–81% zero and is ranked among non-zero values only (`R/salience_surge.R`,
  `AUSPOL_SALIENCE_PCTILE_NZ`).

## 4. Data registry & raw preservation

`docs/DATA-REGISTRY.md` (`scripts/build_data_registry.R`) and
`docs/DATA-DICTIONARY.md` (`scripts/build_data_dictionary.R`) are generated from
disk — rerun the scripts, never hand-edit.

- Check the registry and dictionary (including "Columns we download and DROP"),
  then search the filesystem before declaring data missing.
- Never aggregate a scraped/downloaded source down to today's columns; store raw
  responses and derive statistics later.
- Candidate names live only in `output/candidacies.csv`
  (`scripts/build_candidacies.R`); per-seat results carry `seat, party, votes`.

## 5. Shrinkage over hard `min_n` cliffs

Partial-pool instead of thresholding at `min_n`:

```text
w      = tau^2 / (tau^2 + se_i^2)      # tau^2 = between-cell variance
shrunk = mu + w * (est_i - mu)
```

Example: `AUSPOL_CONSERVE_SHRINK_K` (`n/(n+3)`). Shrinkage makes weak signals
safe to include and avoids false binaries between well-measured single cases and
noisy pooled fits. **Limits:** assumes exchangeable cells and can under-separate
genuinely different groups when between-group variance is thin (few groups).
Validate suspicious shrinkage via an **outcome check** on the target cells, not
a significance test.

## 6. Six backtest harnesses, screening, deciding runs & rebuilds

The six candidate-seat harnesses (`backtest_candidate_fed.R`, `_vic.R`,
`_nsw.R`, `_sa.R`, `_wa.R`, `_qld.R`) share structure, not code:

1. Any fix/parameter added to one must be applied to all six and measured on all
   six in the same session (`docs/MODEL-REGISTRY.md`, generated by
   `scripts/build_model_registry.R`; columns run `fit_seats` first, then
   `fed | nsw | qld | sa | vic | wa`; check the rightmost `R/` column before
   treating `NO` as missing wiring).
2. Key harness properties:
   - `_fed.R` (7 pairs, 1,036 seat-elections) is largest, WA second (361).
   - `_nsw.R` runs one pair per call (`AUSPOL_NSW_PAIR=2019|2023`, default 2023);
     `_qld.R` runs one pair (`AUSPOL_QLD_PAIR=2020|2024`, default 2024). Run
     both. `_vic.R` runs all three pairs together.
   - WA 2005->2008 scores 67% of seats (redistribution renames); `wa2001` uses
     pooled flows. Always inspect printed coverage.
   - Surge training pair lists live per harness; diff against
     `scripts/fit_salience_surge_v2.R`.
   - **Log-loss clamp is `eps = 1e-6` everywhere.** Never compare numbers from
     different clamps.
   - Use `scripts/pool_backtests.R` for pooled tables (22 pairs, 2,050
     seat-elections). Run one arm per launch (`AUSPOL_FED_PAIRS` splits federal)
     so background tasks don't hit the 10-minute cap.

### Screening (`scripts/quick_arm.R`)

```powershell
Rscript scripts/quick_arm.R "AUSPOL_X=1 AUSPOL_Y=0" [--pairs=vic2022,nsw2023|all] [--sims=1000] [--base="AUSPOL_Z=1"]
```

- **Iterate on AEF-7, ship on all 22** (default `--pairs` is AEF-7; shipping
  requires `--pairs=all`). For statewide-level ideas, run
  `scripts/screen_level_share.R` (~10 s, all 22) first — it can stop an idea,
  never clear one.
- Works in `%TEMP%` without touching `output/`. Shared baseline on matched seeds
  scores untouched pairs as exactly 0.
- **Limit:** compares arm vs baseline at `N` sims with winner probability floor
  `0.5/N`, so far-tail effects (`< 1/N`) are invisible.
- **Baseline reuse after a code edit is OPT-IN (`--reuse`)**, per harness;
  `--base-only` refreshes baselines; `--no-reuse` always wins. Deciding runs
  never reuse.

### Detached deciding runs & full rebuilds

- **Deciding run (20k, all pairs, detached worktree of `HEAD`):**
  ```powershell
  powershell.exe -File scripts\deciding_run.ps1 -Arm "AUSPOL_X=1" -Label name [-At 22:30] [-Base ..] [-Sims 20000] [-Pairs ..]
  ```
  Refuses uncommitted code, never touches `output/`. Outputs land in gitignored
  `deciding-runs/<stamp>-<label>/` with markers `DONE`, `FAILED`, `PENDING`, or
  `RUNNING`. Check every folder's marker next session, not only the newest.
- **Full rebuild (quiet hours, writes real `output/`):**
  ```powershell
  powershell.exe -File scripts\scheduled_rebuild.ps1 [-At 02:00] [-MinFreeGB 8] [-Deadline 06:00] [-From 1] [-Now]
  ```
  Waits for free memory, runs `rebuild_forecasts.sh` in this checkout, refuses
  uncommitted code, never publishes (stage 9 stays explicit). Markers in
  `deciding-runs/<stamp>-rebuild/`.

## 7. Switch registry & three dual-path traps

- **`scripts/published_flags.R`** is the single source of truth for model
  switches; non-model switches belong in `scripts/non_model_switches.R`
  (enforced by `tests/testthat/test-switch-registry.R`). `.arm_fingerprint`
  hashes every set `AUSPOL_*` variable regardless of `CAL_TAG` (which is only
  human-readable filename decoration).
- **`base_pred` vs XGB primary layer**: `base_pred` (`dev_slope()`,
  `R/dev_slope.R`) dominates SHAP (+16 to +22 pts vs single digits for most XGB
  features). Test primary-vote fixes in `base_pred` AND the XGB layer, and check
  specific target seats end-to-end.
- **Two trend-model paths**: `trend_as_at()` (default volatility, equal pollster
  weights) **is what publishes**. `fit_vic.R` per-cycle volatility / per-pollster
  noise was measured and is not better (and its output is unread). State which
  path you are touching.
- **Two XGB-primary override paths** (`R/xgb_primary_override.R`):
  - `xgb_primary_override()` (`AUSPOL_XGB_PRIMARY`): backtest harnesses only;
    reads static cached `output/xgb-primary-v6-oof-predictions.csv` (downstream
    fixes to `dev_slope()`/`screened_slopes()`/`candidate_returns()` do not show
    up until regenerated).
  - `xgb_primary_predict_live()` (`AUSPOL_XGB_PRIMARY_LIVE`): published forecast
    only (`fit_seats_full.R`); computes `base_margin` from fresh shares on every
    run, so primary-vote fixes take effect immediately without retraining.
