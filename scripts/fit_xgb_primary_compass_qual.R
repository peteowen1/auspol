# Sibling time-forward as-at XGBoost primary predictions with AUSPOL_XGB_COMPASS=qual
# (compass_qual_max + compass_qual_2nd, Addendum 1 of prereg-candidate-compass-2026-12-07.md).
#
# Uses the EXACT production recipe of scripts/fit_xgb_primary_asat.R (published_flags.R:
# AUSPOL_TRAIN_DECAY_H=8, AUSPOL_TRAIN_DEMEAN=1, AUSPOL_XGB_ENSEMBLE=3, base_margin=2,
# grouped xgb.cv early stopping within strictly earlier pairs only), writing ONLY to
# sibling files so shipped output/xgb-primary-asat-predictions.csv is never touched:
#   output/xgb-primary-asat-compass-qual-predictions.csv
#   output/xgb-primary-asat-compass-qual-manifest.csv

options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
source("scripts/published_flags.R"); apply_published_flags()
suppressMessages(library(data.table))
suppressMessages(library(xgboost))

OUT <- "output"
MIN_PRIOR_PAIRS <- as.integer(Sys.getenv("AUSPOL_ASAT_MIN_PAIRS", "4"))
ff <- file.path(OUT, "xgb-primary-v6-features.csv")
if (!file.exists(ff)) stop("XCQ0! ", ff, " missing -- run scripts/fit_xgb_primary_v6.R first")
ALL <- fread(ff, showProgress = FALSE)

# Attach strictly blinded pre-election IND quality pair (NA for non-IND / absent)
cp <- compass_primary_features(ALL[, .(pair, seat, party)])
QUAL_COLS <- c("compass_qual_max", "compass_qual_2nd")
for (cc in QUAL_COLS) ALL[, (cc) := cp[[cc]]]

id_cols <- c("pair", "seat", "party", "actual_share")
feat_cols <- unique(c(setdiff(names(ALL), c(id_cols, "x_notional_adj")), QUAL_COLS))
stopifnot("base_pred" %in% feat_cols)
.base_margin_mode <- Sys.getenv("AUSPOL_XGB_BASE_MARGIN", "2")
if (identical(.base_margin_mode, "1")) feat_cols <- setdiff(feat_cols, "base_pred")

dates <- election_dates(unique(ALL$pair))
ALL[, .date := dates[pair]]
targets <- names(sort(dates))
params <- list(objective = "reg:squarederror", eta = 0.05, max_depth = 4,
               subsample = 0.8, colsample_bytree = 0.8, min_child_weight = 5,
               nthread = 8)

.decay_h   <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_TRAIN_DECAY_H", "Inf"))); if (is.na(.decay_h) || .decay_h <= 0) .decay_h <- Inf
.compl_on  <- identical(Sys.getenv("AUSPOL_TRAIN_COMPLETENESS", "0"), "1")
.demean_on <- identical(Sys.getenv("AUSPOL_TRAIN_DEMEAN", "0"), "1")
.K         <- max(1L, as.integer(Sys.getenv("AUSPOL_XGB_ENSEMBLE", "1")))
.seed0     <- as.integer(Sys.getenv("AUSPOL_XGB_SEED", "42"))
.train_skip <- trimws(strsplit(Sys.getenv("AUSPOL_TRAIN_SKIP_PAIRS", ""), ",")[[1]]); .train_skip <- .train_skip[nzchar(.train_skip)]

cat(sprintf("XCQ0 sibling as-at primary (qual_pair) | %d rows, %d pairs, %d features | decay_h=%s demean=%s K=%d\n",
            nrow(ALL), uniqueN(ALL$pair), length(feat_cols), format(.decay_h), if (.demean_on) "ON" else "off", .K))

train_w <- function(D, cutoff) {
  age <- as.numeric(as.Date(cutoff) - as.Date(D$.date)) / 365.25
  w <- if (is.finite(.decay_h)) 0.5^(age / .decay_h) else rep(1, nrow(D))
  if (.compl_on) {
    cmp <- rowMeans(!is.na(as.matrix(D[, feat_cols, with = FALSE])))
    w <- w * pmin(1, cmp / stats::quantile(cmp, 0.9))
  }
  w
}
train_label <- function(D) {
  if (!.demean_on) return(D$actual_share)
  r <- D$actual_share - D$base_pred
  D$actual_share - stats::ave(r, D$pair, D$party)
}

preds <- list(); manifest <- list()
for (tg in targets) {
  t0 <- proc.time()[["elapsed"]]
  cutoff <- dates[[tg]]
  train_pairs <- setdiff(names(dates)[dates < cutoff], .train_skip)
  if (length(train_pairs) < MIN_PRIOR_PAIRS) {
    cat(sprintf("XCQ1 %s (%s): only %d prior pair(s) (< %d) -- skipped\n", tg, cutoff, length(train_pairs), MIN_PRIOR_PAIRS))
    next
  }
  TR <- ALL[pair %in% train_pairs]
  TE <- ALL[pair == tg]
  Xtr <- as.matrix(TR[, ..feat_cols]); ytr <- train_label(TR)
  Xte <- as.matrix(TE[, ..feat_cols])
  dtr <- xgb.DMatrix(data = Xtr, label = ytr, missing = NA)
  setinfo(dtr, "base_margin", TR$base_pred)
  .wtr <- train_w(TR, cutoff)
  if (is.finite(.decay_h) || .compl_on) setinfo(dtr, "weight", .wtr)
  fold_id <- match(TR$pair, sort(unique(TR$pair)))
  set.seed(.seed0)
  cv <- xgb.cv(params = params, data = dtr, nrounds = 2000,
               folds = split(seq_len(nrow(Xtr)), fold_id),
               early_stopping_rounds = 30, verbose = 0)
  nr <- cv$early_stop$best_iteration
  dte <- xgb.DMatrix(data = Xte, missing = NA)
  setinfo(dte, "base_margin", TE$base_pred)
  .raw <- 0
  for (.k in seq_len(.K)) {
    set.seed(.seed0 + .k - 1L)
    m <- xgb.train(params = params, data = dtr, nrounds = nr, verbose = 0)
    .raw <- .raw + predict(m, dte) / .K
  }
  p <- pmax(0, .raw)
  rb <- sqrt(mean((TE$base_pred - TE$actual_share)^2))
  ra <- sqrt(mean((p - TE$actual_share)^2))
  cat(sprintf("XCQ2 %-8s (%s): %2d prior, %5d rows, %3d rounds | base %.4f -> as-at %.4f | %.1fs\n",
              tg, cutoff, length(train_pairs), nrow(TR), nr, rb, ra, proc.time()[["elapsed"]] - t0))
  preds[[tg]] <- TE[, .(pair, seat, party, base_pred, actual_share, xgb_pred = p,
                         jump, governed, permit, surge_h, is_recipient)]
  manifest[[tg]] <- data.table(target = tg, cutoff_date = cutoff, n_train_pairs = length(train_pairs),
                               n_train_rows = nrow(TR), nrounds = nr, n_features = length(feat_cols),
                               rmse_base = rb, rmse_asat = ra)
}

P <- rbindlist(preds); M <- rbindlist(manifest)
out_p <- file.path(OUT, "xgb-primary-asat-compass-qual-predictions.csv")
out_m <- file.path(OUT, "xgb-primary-asat-compass-qual-manifest.csv")
fwrite(P, out_p, na = "NA")
fwrite(M, out_m, na = "NA")

wrmse <- function(p, a) sqrt(sum(a * (p - a)^2) / sum(a))
cat(sprintf("\nXCQ3 wrote %s (%d rows, %d targets)\n", out_p, nrow(P), nrow(M)))
cat(sprintf("XCQ4 pooled actual-weighted RMSE: base %.4f -> qual_pair %.4f (unweighted %.4f -> %.4f)\n",
            wrmse(P$base_pred, P$actual_share), wrmse(P$xgb_pred, P$actual_share),
            sqrt(mean((P$base_pred - P$actual_share)^2)), sqrt(mean((P$xgb_pred - P$actual_share)^2))))

# Compare head-to-head against shipped output/xgb-primary-asat-predictions.csv
ship_f <- file.path(OUT, "xgb-primary-asat-predictions.csv")
if (file.exists(ship_f)) {
  S <- fread(ship_f, showProgress = FALSE)[, .(pair, seat, party, ship_pred = xgb_pred)]
  J <- merge(P, S, by = c("pair", "seat", "party"))
  J_min <- J[party %in% c("IND", "OTH", "OTH_RIGHT")]
  J_ind <- J[party == "IND"]
  cat(sprintf("XCQ4 vs SHIPPED (n=%d): all actual-w %.4f -> %.4f | IND/OTH/OTH_RIGHT actual-w %.4f -> %.4f | IND actual-w %.4f -> %.4f\n",
              nrow(J),
              wrmse(J$ship_pred, J$actual_share), wrmse(J$xgb_pred, J$actual_share),
              wrmse(J_min$ship_pred, J_min$actual_share), wrmse(J_min$xgb_pred, J_min$actual_share),
              wrmse(J_ind$ship_pred, J_ind$actual_share), wrmse(J_ind$xgb_pred, J_ind$actual_share)))
}
