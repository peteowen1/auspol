# auspol Model Threat Model

Status as at 2026-12-24: live.

Concise leakage, parity, and integrity boundaries for every forecast, backtest, and release in `auspol`. Any violation blocks promotion regardless of headline log-loss.

## 1. Decision-Time Boundary (`T`) & Frozen Holdout
- **Prediction decision time `T`:** Strictly pre-election (`as_at < election_date` for polls, by-elections, candidate nominations, redistribution notionals, and prior-election calibration tables).
- **Frozen confirmation holdout:** **NSW State Election (13 March 2027)** — never tune thresholds, weights, decay half-lives, or noise curves on 2027 NSW outcomes; freeze pre-close predictions before polls close.
- **Strictly time-forward, never leave-one-out (LOO):** Every fitted parameter (`level-sd-tf.csv`, `error-distribution.csv`, `seat-party-cor`, `party-sd-cal`, `flow-ranking`, `poll-method-precision`, `xgb-primary`, `xgb-flows`) must train ONLY on elections with `date < target_date`. LOO leaks future party alignments (e.g. `sa2026` ONP-LNP correlation leaking into `nsw2019`).

## 2. Market-Free Boundary
- **Zero market inputs (`market_free: true`):** Sportsbet, TAB, Betfair, and external aggregators (Poliwave, AE Forecasts, BludgerTrack) are **offline diagnostic benchmarks only** — never model inputs, priors, or overrides.

## 3. Forbidden Columns, Joins & Sources
- **No post-election or target-derived fields:** Never use `actual_share`, `actual_swing`, target-election preference counts, or post-election `load_seats(Y)$incumbent` (use declared prior results + `classify_party()`).
- **No target-election candidate counts before nomination close** unless explicitly flagged as announced pre-nominations in `output/candidacies.csv`.
- **No `fit_seats.R` / `simulate_seats()`:** Two-party seat path is retired — all forecasts and backtests run through `fit_seats_full.R` / `simulate_seat_contests()`.

## 4. Train / Serve Parity Invariants
- **Zero flag drift:** Every inline `Sys.getenv("AUSPOL_*", default)` in `R/*.R`, `scripts/fit_*.R`, and `scripts/build_*.R` MUST match `scripts/published_flags.R` (enforced by `check_like_ci.R` Half 1.5 and `scripts/verify_model.R`).
- **Dual-path parity:** Any primary-vote change must be checked in both `base_pred` (`R/dev_slope.R`) and the XGBoost layer (`xgb_primary_override()` in backtests vs `xgb_primary_predict_live()` live).
- **Level-pred parity:** `AUSPOL_LEVEL_PRED_RECENT="1"` and `AUSPOL_LIVE_LEVEL_PRED_TREND="0"` must stay paired so training and live trees consume the same recent-poll-blended statewide level.

## 5. Verification & Release Integrity
- **Every check must fail on a deliberately broken input** (guard against vacuous `all()`/`which()`/`NA` checks and `data.table` NSE column shadowing).
- **Primary promotion order:** Log-loss (`eps = 1e-6`), Brier, reliability by band, joint seat-total CRPS — never calibration slope alone, and never ship a gain dominated by one election.
- **Before opening any PR to `main`:** Run `.claude/skills/verify` (`scripts/verify_model.R` + `scripts/check_like_ci.R`) with zero warnings and zero drift.
