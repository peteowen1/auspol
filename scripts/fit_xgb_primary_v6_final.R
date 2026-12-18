# Train the FINAL v6 XGBoost primary-share model on ALL 22 historical pairs
# (no held-out fold -- vic2026 is not in this corpus, so using every pair is
# not leakage the way it would be for scoring a historical backtest). Saves
# the model + the exact feature column order fit_seats_full.R must reproduce.
#
# Mirrors fit_xgb_primary_v5_final.R's pattern but for v6's feature set: v5's
# fields PLUS the salience/emergence features from v4 (jump, governed,
# permit, surge_h, is_recipient). Built because v5's live smoke test found a
# severe side effect -- Victoria's statewide IND/OTH_RIGHT predicted share
# collapsed ~10x/~180x across 87 seats, 55 of 87 predicting both classes
# exactly zero -- and v6 was built to test whether giving the model a
# genuine "this specific candidate/class is showing signs of a real
# emergence" signal fixes it. Measured (leave-one-pair-out, real seat log
# loss via the harnesses, all 22 pairs): pooled 0.3403 -> 0.3071, the best of
# v1-v6, AND the vic2022 backtest proxy for the degeneracy issue looks
# substantially fixed (IND/OTH_RIGHT statewide sums INCREASE slightly vs
# shipped rather than collapsing; 13 of 78 seats predict IND exactly zero,
# not 55 of 87 as v5 did). SA2026 One Nation remains a known, unfixed
# regression (log loss 0.4536, essentially unchanged from v5's 0.4537),
# per Pete's explicit instruction 2026-09-10: ship the best pooled result and
# iterate on named regressions afterward.
options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
# The published configuration for every switch the caller left unset: this
# script reads switches only from the environment, so without this a plain run
# used its own inline defaults, not what ships (v57's x_notional_adj, 2026-10-02).
source("scripts/published_flags.R"); apply_published_flags()
suppressMessages(library(data.table))
suppressMessages(library(xgboost))

OUT <- "output"
ALL <- fread(file.path(OUT, "xgb-primary-features-v6.csv"), showProgress = FALSE)
ALL <- ALL[is.finite(level_prev) & is.finite(level_pred)]
# AUSPOL_TRAIN_SKIP_PAIRS (2026-10-13, Pete): pairs scored in the backtests but never used as training rows (same list
# as fit_xgb_primary_asat.R), until the decay + completeness weights exist.
.train_skip <- trimws(strsplit(Sys.getenv("AUSPOL_TRAIN_SKIP_PAIRS", ""), ",")[[1]]); .train_skip <- .train_skip[nzchar(.train_skip)]
if (length(.train_skip)) {
  cat(sprintf("XF0t AUSPOL_TRAIN_SKIP_PAIRS: dropping %d training row(s) of %s\n", sum(ALL$pair %in% .train_skip), paste(.train_skip, collapse = ", ")))
  ALL <- ALL[!pair %in% .train_skip]
}

ALL[, same_i := as.integer(same)]
ALL[, same_mp_i := as.integer(same_mp)]
ALL[, is_major_i := as.integer(is_major)]
ALL[, retirement_i := as.integer(retirement)]
ALL[, soph_cand_i := as.integer(soph_cand)]
ALL[, soph_party_i := as.integer(soph_party)]
ALL[, is_incumbent_party_i := as.integer(is_incumbent_party)]
ALL[, historic_elected_i := as.integer(historic_elected_any)]
add_departed_side(ALL, c("pair", "seat"))   # AUSPOL_XGB_DEPARTED_SIDE

# FIXED, ALPHABETICAL (within each dummy block), WRITTEN TO DISK -- the live
# path must build its feature row with these exact columns in this exact
# order, or the matrix columns silently misalign with what the model was
# trained on. Same fixed party/region levels as v1/v5's final scripts.
party_levels <- c("ALP","GRN","IND","LNP","NAT","ONP","OTH","OTH_RIGHT")
region_levels <- c("fed","nsw","nt","qld","sa","vic","wa")   # nt added 2026-10-13 (NT pairs scored); must match the as-at list fit_xgb_primary_v6.R derives from the data
stopifnot(all(sort(unique(ALL$party)) %in% party_levels))
stopifnot(all(sort(unique(ALL$region)) %in% region_levels))
for (p in party_levels) ALL[[paste0("party_", p)]] <- as.integer(ALL$party == p)
for (r in region_levels) ALL[[paste0("region_", r)]] <- as.integer(ALL$region == r)

# MUST MATCH scripts/fit_xgb_primary_v6.R's list exactly. This script trains the
# model the LIVE forecast loads; that one trains the model the backtests score.
# Two feature lists maintained separately drift, and a model served features in
# a different order or set than it was trained on fails silently rather than
# loudly. `level_from_polls` was added to both on 2026-09-11, and
# xgb_primary_predict_live() sets it to 1L.
#
# ONE DELIBERATE DIVERGENCE, recorded 2026-09-14 after the review gate flagged
# the gap: v6 carries `x_notional_adj` by default (AUSPOL_XGB_NOTIONAL=1) and
# this list does NOT. That is intentional, not drift. The column is a signed
# redistribution adjustment computed from the federal AEC booth respread, so it
# is a constant 0 for every non-federal row -- and the live forecast is
# Victoria, where it would be 0 for all 88 seats. Training the SERVED model on
# a column that is uniformly 0 at serving time is precisely the
# constant-within-a-subgroup-becomes-a-label hazard that made the same feature
# wreck sa2026 in v7 (log loss 0.4344 -> 0.5061, fixed in 75462ea by excluding
# it there too). Measured in v6 on 2026-09-14: no comparable damage in the
# BACKTEST (non-federal pairs split 8 better / 8 worse, mean RMSE delta
# -0.0101, i.e. noise), but the backtest scores federal pairs where the column
# has real values -- the live Victorian case has none, so the hazard there is
# unmitigated by that result. Leave it out until Victorian notional data
# exists; if it is ever added here, xgb_primary_predict_live() must build the
# column too, or the stop() guard in R/xgb_primary_override.R will fire.
# THE SAME FEATURE LIST AS THE AS-AT BACKTEST MODELS: stage 4 writes the exact
# list it trained on (output/xgb-primary-asat/feat_cols.txt) and this production
# model uses it verbatim. This used to be a hand-maintained list here, and it
# drifted: v58's council features reached the backtests but never this model
# (found 2026-10-02 walking the live Victoria forecast), so the published
# forecast lacked what the backtests scored.
.asat_cols_f <- file.path(OUT, "xgb-primary-asat", "feat_cols.txt")
if (!file.exists(.asat_cols_f)) stop("F0! ", .asat_cols_f, " missing -- run stage 4 (fit_xgb_primary_asat.R) first")
# Stale-list guard (review): a list older than the features this script reads
# would silently drop a column stage 3 added since, recreating the drift.
if (file.mtime(.asat_cols_f) < file.mtime(file.path(OUT, "xgb-primary-features-v6.csv")))
  stop("F0! ", .asat_cols_f, " is older than xgb-primary-features-v6.csv -- rerun stage 4 before stage 5")
feat_cols <- readLines(.asat_cols_f)
if (!"base_pred" %in% feat_cols) stop("F0! the as-at list has no base_pred (AUSPOL_XGB_BASE_MARGIN=1?) -- production ships mode 2")
for (.p in party_levels) if (!paste0("party_", .p) %in% names(ALL)) ALL[[paste0("party_", .p)]] <- as.integer(ALL$party == .p)
for (.r in region_levels) if (!paste0("region_", .r) %in% names(ALL)) ALL[[paste0("region_", .r)]] <- as.integer(ALL$region == .r)
if (any(SEAT_CTX_COLS %in% feat_cols) && !all(SEAT_CTX_COLS %in% names(ALL))) {
  ALL <- add_seat_context_features(ALL, group_col = "pair")
}
if (any(CENSUS_Z_ALL_COLS %in% feat_cols)) {
  .cz_mode <- if (any(setdiff(CENSUS_Z_ALL_COLS, CENSUS_Z_TOP3_COLS) %in% feat_cols)) "all" else "top3"
  .cz_cols <- if (identical(.cz_mode, "all")) CENSUS_Z_ALL_COLS else CENSUS_Z_TOP3_COLS
  if (!all(.cz_cols %in% names(ALL))) ALL <- add_census_z_features(ALL, group_col = "pair", mode = .cz_mode)
}
.miss <- setdiff(feat_cols, names(ALL))
if (length(.miss)) stop("F0! the as-at feature list has columns this script does not build: ", paste(.miss, collapse = ", "))
cat(sprintf("FXP1  production features = the as-at list: %d columns
", length(feat_cols)))
X <- as.matrix(ALL[, ..feat_cols])
y <- ALL$actual_share
# Same training-row weights and labels as fit_xgb_primary_asat.R (plans/prereg-training-weights-2026-10-13.md), with
# the cutoff at today: the production model serves the live elections.
.decay_h <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_TRAIN_DECAY_H", "Inf"))); if (is.na(.decay_h) || .decay_h <= 0) .decay_h <- Inf
.compl_on <- identical(Sys.getenv("AUSPOL_TRAIN_COMPLETENESS", "0"), "1")
.demean_on <- identical(Sys.getenv("AUSPOL_TRAIN_DEMEAN", "0"), "1")
if (.demean_on) y <- y - stats::ave(ALL$actual_share - ALL$base_pred, ALL$pair, ALL$party)
.wfin <- rep(1, nrow(ALL))
if (is.finite(.decay_h)) {
  .age <- as.numeric(Sys.Date() - as.Date(election_dates(unique(ALL$pair))[ALL$pair])) / 365.25
  .wfin <- .wfin * 0.5^(.age / .decay_h)
}
if (.compl_on) { .cmp <- rowMeans(!is.na(X)); .wfin <- .wfin * pmin(1, .cmp / stats::quantile(.cmp, 0.9)) }
cat(sprintf("FXPw training weights: decay half-life %s years, completeness %s, demean %s | weight range %.2f-%.2f\n",
            format(.decay_h), if (.compl_on) "ON" else "off", if (.demean_on) "ON" else "off", min(.wfin), max(.wfin)))

params <- list(objective = "reg:squarederror", eta = 0.05, max_depth = 4,
                subsample = 0.8, colsample_bytree = 0.8, min_child_weight = 5)

# nrounds: re-derive by CV (grouped by election pair) rather than guess --
# same reasoning as v1/v5's final scripts: a CV run with real held-out folds
# is what sets nrounds; the final fit then uses all 22 pairs at that fixed
# nrounds (already computed once above at 289; rerun here for a
# self-contained, reproducible script rather than hardcoding it).
pairs <- sort(unique(ALL$pair))
fold_id <- match(ALL$pair, pairs)
dtrain <- xgb.DMatrix(data = X, label = y, missing = NA)
if (is.finite(.decay_h) || .compl_on) xgboost::setinfo(dtrain, "weight", .wfin)
# MUST MATCH fit_xgb_primary_v6.R's AUSPOL_XGB_BASE_MARGIN (shipped 2026-09-17
# at "2" -- base_margin set AND base_pred kept as a feature, both already true
# of feat_cols above). Training this FINAL model without base_margin while the
# OOF/backtest model has it would silently serve predictions on the wrong
# scale entirely: predict() with no base_margin falls back to the model's own
# base_score (near-zero, since training labels are effectively
# actual_share - base_pred), so the live forecast would return something like
# "the residual" instead of "the residual plus base_pred" -- not a subtle
# miscalibration, a catastrophically wrong number for every seat.
# xgb_primary_predict_live() (R/xgb_primary_override.R) must supply the same
# base_margin at PREDICT time for this to be correct -- checked and fixed the
# same day this comment was written.
.base_margin_mode <- Sys.getenv("AUSPOL_XGB_BASE_MARGIN", "2")
if (.base_margin_mode %in% c("1", "2")) {
  xgboost::setinfo(dtrain, "base_margin", ALL$base_pred)
  cat(sprintf("training FINAL model with base_margin=base_pred (AUSPOL_XGB_BASE_MARGIN=%s)\n",
              .base_margin_mode))
}

cat("running xgb.cv (grouped folds by election pair) to fix nrounds...\n")
set.seed(as.integer(Sys.getenv("AUSPOL_XGB_SEED", "42")))
cv <- xgb.cv(params = params, data = dtrain, nrounds = 2000,
             folds = split(seq_len(nrow(X)), fold_id),
             early_stopping_rounds = 30, prediction = TRUE, verbose = 0)
NROUNDS <- cv$early_stop$best_iteration
cat(sprintf("CV best nrounds: %d\n", NROUNDS))

set.seed(as.integer(Sys.getenv("AUSPOL_XGB_SEED", "42")))
final <- xgb.train(params = params, data = dtrain, nrounds = NROUNDS, verbose = 0)

model_file <- file.path(OUT, "xgb-primary-v6-final.model")
xgb.save(final, model_file)
# SEED ENSEMBLE (AUSPOL_XGB_ENSEMBLE = K): members 2..K beside the main model,
# same rounds, seeds base+1..; listed in xgb-primary-v6-final-ensemble.json,
# which the live forecast and the daily run read. K = 1 lists the main model
# only, so a missing or 1-member manifest behaves exactly as before.
.K <- max(1L, as.integer(Sys.getenv("AUSPOL_XGB_ENSEMBLE", "1")))
.members <- basename(model_file)
for (.k in seq_len(.K)[-1]) {
  set.seed(as.integer(Sys.getenv("AUSPOL_XGB_SEED", "42")) + .k - 1L)
  .mk <- xgb.train(params = params, data = dtrain, nrounds = NROUNDS, verbose = 0)
  .fk <- file.path(OUT, sprintf("xgb-primary-v6-final-m%d.model", .k))
  xgb.save(.mk, .fk); .members <- c(.members, basename(.fk))
}
writeLines(jsonlite::toJSON(.members), file.path(OUT, "xgb-primary-v6-final-ensemble.json"))
cat(sprintf("ensemble: %d member(s): %s\n", length(.members), paste(.members, collapse = ", ")))
.simplex_w <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_PRIMARY_SIMPLEX_W", "0")))
if (is.finite(.simplex_w) && .simplex_w > 0) {
  .seed0 <- as.integer(Sys.getenv("AUSPOL_XGB_SEED", "42"))
  sm_final <- fit_primary_simplex_xgb(
    X = X, y = ALL$actual_share, base_pred = ALL$base_pred,
    seat_key = paste(ALL$pair, ALL$seat, sep = "|"),
    weights = if (is.finite(.decay_h) || .compl_on) .wfin else NULL,
    loss = "simplex_mse",
    seeds = .seed0 + seq_len(max(3L, .K)) - 1L
  )
  .sm_pref <- file.path(OUT, "xgb-primary-v6-final-simplex")
  save_primary_simplex_xgb(sm_final, .sm_pref)
  cat(sprintf("simplex final model (w=%.2f, %d member(s)) -> %s.json\n", .simplex_w, length(sm_final$models), .sm_pref))
}
.lnp_ridge_w <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_PRIMARY_LNP_RIDGE_W", "0")))
if (is.finite(.lnp_ridge_w) && .lnp_ridge_w > 0) {
  lr_final <- fit_primary_lnp_ridge(
    X = X, y = y, base_pred = ALL$base_pred, party = ALL$party,
    weights = if (is.finite(.decay_h) || .compl_on) .wfin else NULL,
    lambda = 250.0
  )
  .lr_path <- file.path(OUT, "xgb-primary-v6-final-lnp-ridge.json")
  save_primary_lnp_ridge(lr_final, .lr_path)
  cat(sprintf("lnp-ridge final model (w=%.2f, n_lnp=%d, lam=%.0f) -> %s\n",
              .lnp_ridge_w, lr_final$n_train, lr_final$lambda, .lr_path))
}
cols_file <- file.path(OUT, "xgb-primary-v6-final-cols.json")
writeLines(jsonlite::toJSON(feat_cols), cols_file)

cat(sprintf("trained on %d rows, %d rounds, %d features\n", nrow(X), NROUNDS, length(feat_cols)))
cat(sprintf("wrote %s\n", model_file))
cat(sprintf("wrote %s\n", cols_file))

# in-sample sanity check only (NOT a validation metric -- the real validation
# is v6's leave-one-pair-out result, 0.3403 -> ~0.3071 pooled seat log loss).
pred <- predict(final, dtrain)
cat(sprintf("in-sample RMSE (sanity check only, not a validation metric): %.4f\n",
            sqrt(mean((pred - y)^2))))
