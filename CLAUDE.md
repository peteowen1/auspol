# auspol — working notes

Australian election forecasting in R. Live target: **NSW, 13 March 2027** (Vic 2026 complete; final benchmark: `docs/reviews/vic2026-final-benchmark-2026-12-17.md`).

- **Docs map:** `ARCHITECTURE.md` · `docs/THREAT-MODEL.md` · `docs/NEXT-STEPS.md` · `docs/DECISIONS.md` · `docs/CONSTANTS.md` · `docs/CI-PIPELINE.md` · `docs/PETE-ASKED-FOR.md` · `docs/reference/working-guide.md` · `docs/reference/claude-md-incident-detail.md` · `docs/archive/README.md`.
- **Verification skill:** `.claude/skills/verify/SKILL.md` — run `Rscript "scripts/verify_model.R"` per commit and `Rscript "scripts/check_like_ci.R"` before every PR to `main`.

## Branch, CI & release discipline

- **Branch `dev`; `main` via PR only.** Data and trained models stay out of git (published via `shipped-models` / `forecast-latest` GitHub Releases).
- **Before every push to a branch with an open PR (and before opening one):**
  ```powershell
  powershell.exe -Command 'Rscript "scripts/check_like_ci.R"'
  ```
  CI runs with **no anchor clone** and `R CMD check --as-cran` (**warnings as errors**). Never use `--tests-only` before a PR push; pass `--force-tests`, `--force-check`, or `--with-check-tests` as needed. Run `devtools::document()` in the same commit when changing exported signatures.

## Pete's requests & evidence bar

- **Read `docs/PETE-ASKED-FOR.md` at session start.** Every request from Pete lands there and leaves only when **SHIPPED** or explicitly declined in a message ("in a plan" or "built, off" is not shipped).
- **Negative results require the strongest version you can build.** State feature counts against what exists, fit XGB (`xgb.cv`) when asked, check source tables over summaries, and grep `R/` + `scripts/` for what the system already computes before calling a limitation "design".

## Model, switch & experiment guardrails

- **One seat model:** `fit_seats_full.R` / `simulate_seat_contests()`. The two-party path (`fit_seats.R` / `simulate_seats()`) is **retired** — never improve, tune, or reason from it.
- **Switch & constant registries:** `scripts/published_flags.R` is the single source of truth for model `AUSPOL_*` flags (non-model switches go in `scripts/non_model_switches.R`; CI enforces both). Inventory every constant in `docs/CONSTANTS.md`.
- **Shrinkage, never hard `min_n` cliffs:** Partial-pool (`w = tau^2 / (tau^2 + se_i^2)`) and verify suspicious shrinkage via target-cell outcomes, not significance tests.
- **Pre-register before running (`docs/PRE-REGISTRATION-RULES.md`):** Commit grid, criterion, and refusal guards first. Seat probability metric order: **log loss (`eps = 1e-6`)**, Brier, reliability by band (never calibration slope alone). Scope metrics to targets; aggregate is the do-no-harm guard.
- **Six harnesses in lockstep:** Apply and measure any change across all six `backtest_candidate_*.R` harnesses (`docs/MODEL-REGISTRY.md`, `scripts/pool_backtests.R`). Screen on AEF-7 with `scripts/quick_arm.R` first (`scripts/screen_level_share.R` for levels; `--reuse` is opt-in); run 20k all-22 deciding jobs via `scripts/deciding_run.ps1` and full rebuilds via `scripts/scheduled_rebuild.ps1` (stage 9 publish stays explicit).

## Recurring hazards (full details: `docs/reference/working-guide.md`)

- **Prove every check fails on a deliberately broken input.** Watch for `data.table` NSE column shadowing, sparse-zero certainty (smooth toward uniform), size-floor vs tag-completeness checks, `[[` throwing on missing atomic names, `setdiff` dropping duplicates, time-forward leakage (LOO != time-forward), vacuous `all()`/`which()`/`NA` guards, subgroup-constant filler columns in trees, and percentiles of mostly-tied variables.
- **Check `docs/DATA-REGISTRY.md` and `docs/DATA-DICTIONARY.md` (generated — never hand-edit) before calling data missing.** Never aggregate raw scraped sources; candidate names live only in `output/candidacies.csv`; use declared results + `classify_party()`, never `load_seats(Y)$incumbent`.
- **Three dual-path traps:** (1) test primary-vote fixes in `base_pred` (`R/dev_slope.R`) **and** the XGB layer; (2) `trend_as_at()` publishes, `fit_vic.R` per-cycle/pollster noise is unused; (3) `xgb_primary_override()` reads static cached OOF in backtests, while `xgb_primary_predict_live()` uses fresh shares in `fit_seats_full.R`.
