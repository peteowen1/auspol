# Time-forward, optionally recency-weighted, flow models: the strong version of
# the AUSPOL_FLOW_RATE_HL arm (docs/reviews/lnp-onp-flows-by-election-2026-10-11.md).
#
# The shipped flow trees (fit_xgb_flows_v1.R -> fit_xgb_flows_asat.R) learn from
# a rate feature built leave-one-election-out -- every OTHER election, later ones
# included -- while prediction feeds them an earlier-only, equal-weight rate. This
# rebuilds the four rate columns (cond_rate, cond_n, pool_rate, pool_n) for every
# row of election E from elections BEFORE E only, through .flow_rates_tf() (the
# same function prediction calls under AUSPOL_FLOW_TF=1), then trains one as-at
# model per election exactly as fit_xgb_flows_asat.R does: same params, same
# nrounds (read from the shipped manifest), same minimum of earlier elections.
# Every other feature column is untouched.
#
# Writes, never overwriting a shipped file:
#   output/xgb-flows-v1-<tag>-features.csv
#   output/xgb-flows-v1-<tag>-asat-<election>.model
#   output/xgb-flows-<tag>-asat-manifest.csv
# Run: Rscript scripts/fit_xgb_flows_tf.R <tag> <half-life years, 0 = equal>
#      (no arguments: the shipped tag and half-life from published_flags.R; rebuild stage 4c)
# Read with AUSPOL_FLOW_TF=1 AUSPOL_FLOW_MODEL_TAG=<tag> AUSPOL_FLOW_RATE_HL=<same half-life>.
# Live targets (3rd argument, default vic2026,nsw2027: the two forecasts the daily job runs) get a model trained on every corpus row,
# refused if the corpus holds an election on or after them (section 3).
options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
suppressMessages(library(data.table))
suppressMessages(library(xgboost))
source("scripts/published_flags.R"); apply_published_flags()
a <- commandArgs(TRUE)
# No arguments (rebuild stage 4c): the tag and half-life the forecast ships with,
# so the rebuild cannot train one variant while published_flags.R reads another.
if (!length(a)) {
  a <- c(PUBLISHED_FLAGS[["AUSPOL_FLOW_MODEL_TAG"]], PUBLISHED_FLAGS[["AUSPOL_FLOW_RATE_HL"]])
  if (!identical(PUBLISHED_FLAGS[["AUSPOL_FLOW_TF"]], "1")) { cat("XFT0  AUSPOL_FLOW_TF is not shipped -- nothing to train\n"); quit(status = 0) }
}
if (length(a) < 2) stop("usage: Rscript scripts/fit_xgb_flows_tf.R <tag> <half-life years>")
TAG <- a[1]; HL <- as.numeric(a[2])
if (!nzchar(TAG) || !grepl("^[A-Za-z0-9]+$", TAG)) stop("tag must be alphanumeric")
if (!is.finite(HL) || HL < 0) stop("half-life must be a number >= 0")
OUT <- "output"
# WRITE folder (AUSPOL_FLOW_TREE_OUT, "" = output/): a scratch copy of the inputs for screening a retrained tag without
# touching output/ (prereg-flow-carry-2026-12-01.md amendment 6). Inputs are still read from output/.
OUT_W <- Sys.getenv("AUSPOL_FLOW_TREE_OUT", "")
if (!nzchar(OUT_W)) OUT_W <- OUT
if (!dir.exists(OUT_W)) stop("AUSPOL_FLOW_TREE_OUT folder does not exist: ", OUT_W)
# ONE NATION PAIR ROWS RECENCY-WEIGHTED (AUSPOL_FLOW_TREE_ONP_HL, years; "0" = no sample weights, the shipped trees):
# for each as-at model, a training row whose survivors include One Nation counts 0.5^(age / h), age in years from its
# election to the target's polling day; every other row counts 1 (Pete 1 Dec: "SA26 is really relevant as ON has become
# a major party in only the past year").
ONP_HL <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_FLOW_TREE_ONP_HL", "0")))
if (!is.finite(ONP_HL) || ONP_HL < 0) stop("AUSPOL_FLOW_TREE_ONP_HL must be a number >= 0")
FLOW_SIMPLEX_W <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_FLOW_SIMPLEX_W", "0")))
if (!is.finite(FLOW_SIMPLEX_W) || FLOW_SIMPLEX_W < 0 || FLOW_SIMPLEX_W > 1) stop("AUSPOL_FLOW_SIMPLEX_W must be in [0, 1]")
FLOW_SIMPLEX_PL_W <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_FLOW_SIMPLEX_PL_W", "0")))
if (!is.finite(FLOW_SIMPLEX_PL_W) || FLOW_SIMPLEX_PL_W < 0 || FLOW_SIMPLEX_PL_W > 1) stop("AUSPOL_FLOW_SIMPLEX_PL_W must be in [0, 1]")
feat_f <- file.path(OUT, "xgb-flows-v1-features.csv")
cols_f <- file.path(OUT, "xgb-flows-v1-final-cols.json")
man0_f <- file.path(OUT, "xgb-flows-asat-manifest.csv")
TX <- fread(feat_f, showProgress = FALSE)
feat_cols <- jsonlite::fromJSON(readLines(cols_f))
M0 <- fread(man0_f, showProgress = FALSE)
NROUNDS <- unique(M0$nrounds); stopifnot(length(NROUNDS) == 1L, is.finite(NROUNDS))
MIN_PAIRS <- as.integer(Sys.getenv("AUSPOL_ASAT_MIN_PAIRS", "4"))
dates <- election_dates()
unknown <- setdiff(unique(TX$election), names(dates))
if (length(unknown)) stop("election_dates() has no date for: ", paste(unknown, collapse = ", "))
el_dates <- dates[TX$election]
elections <- names(sort(dates[unique(TX$election)]))
cat(sprintf("XFT0  tag %s | half-life %s | %d rows, %d elections (%s..%s) | nrounds %d (shipped manifest) | min prior %d\n",
            TAG, if (HL > 0) sprintf("%.2f y", HL) else "none (equal weight)", nrow(TX), length(elections),
            elections[1], elections[length(elections)], NROUNDS, MIN_PAIRS))

# ---- 1. time-forward rate columns, election by election ----------------------
old <- TX[, c("cond_rate", "cond_n", "pool_rate", "pool_n")]
rows_out <- vector("list", length(elections)); names(rows_out) <- elections
for (e in elections) {
  te <- which(TX$election == e)
  prior <- which(el_dates < dates[[e]])
  R <- TX[te]
  if (length(prior)) {
    rt <- .flow_rates_tf(TX[prior], dates[[e]], HL, dates)
    R[, c("cond_rate", "cond_n", "pool_rate", "pool_n") := NULL]
    R <- merge(R, rt$cond[, c("from", "surv", "to", "cond_rate", "cond_n")], by = c("from", "surv", "to"), all.x = TRUE)
    R <- merge(R, rt$pool, by = c("from", "to"), all.x = TRUE)
  } else {
    R[, `:=`(cond_rate = NA_real_, cond_n = NA_real_, pool_rate = NA_real_, pool_n = NA_real_)]
  }
  rows_out[[e]] <- R
}
TF <- rbindlist(rows_out, use.names = TRUE)
for (cc in c("cond_rate", "cond_n", "pool_rate", "pool_n")) set(TF, which(is.na(TF[[cc]])), cc, 0)
if (nrow(TF) != nrow(TX)) stop(sprintf("row count changed: %d -> %d", nrow(TX), nrow(TF)))
if (identical(Sys.getenv("AUSPOL_FLOW_COMPASS", "0"), "1")) {
  TF <- compass_flow_features(TF)
  feat_cols <- unique(c(feat_cols, COMPASS_FLOW_COLS))
  writeLines(jsonlite::toJSON(feat_cols), file.path(OUT_W, sprintf("xgb-flows-v1-%s-cols.json", TAG)))
  cat(sprintf("XFT1b compass_dist populated on %d of %d rows (%.1f%%), compass_rel_prox on %.1f%%\n",
              sum(is.finite(TF$compass_dist)), nrow(TF),
              100 * mean(is.finite(TF$compass_dist)),
              100 * mean(is.finite(TF$compass_rel_prox))))
}
cat(sprintf("XFT1  rate columns rebuilt: cond_rate populated (>0 n) on %d of %d rows (%.1f%%); old LOO feature populated on %.1f%%\n",
            sum(TF$cond_n > 0), nrow(TF), 100 * mean(TF$cond_n > 0), 100 * mean(old$cond_n > 0)))
# ANCHOR: One Nation -> Liberal, Labor and Liberal left, the cell that started this.
.a <- TF[from == "ONP" & surv == "ALP+LNP" & to == "LNP", list(feature = round(100 * mean(cond_rate), 1),
                                                               actual = round(100 * sum(votes) / sum(event_votes), 1)), by = election]
cat("XFT2  ON -> Lib (ALP+LNP left): time-forward feature vs actual, percent\n"); print(.a[order(dates[election])])
tf_feat_f <- file.path(OUT_W, sprintf("xgb-flows-v1-%s-features.csv", TAG))
fwrite(TF, tf_feat_f)

# ---- 2. one as-at model per election ------------------------------------------
# Sample weights for the rows `keep` (NULL when AUSPOL_FLOW_TREE_ONP_HL is 0: the call is then the shipped one).
.onp_row <- grepl("(^|[+])ONP([+]|$)", TF$surv)
.onp_w <- function(keep, tday) {
  if (!(ONP_HL > 0)) return(NULL)
  age <- as.numeric(tday - tf_dates[keep]) / 365.25
  ifelse(.onp_row[keep], 0.5^(pmax(age, 0) / ONP_HL), 1)
}
cat(sprintf("XFT6  One Nation pair rows (survivors include ONP): %d of %d; sample weights %s\n", sum(.onp_row), nrow(TF),
            if (ONP_HL > 0) sprintf("0.5^(age / %.2f y) on those rows, 1 elsewhere", ONP_HL) else "none (shipped)"))
X <- as.matrix(TF[, ..feat_cols]); y <- TF$y
ev_full <- paste(TF$election, TF$seat, TF$from, TF$surv, sep = "|")
eb_full <- compute_eb_flow_prior(TF$cond_rate, TF$cond_n, TF$pool_rate, TF$pool_n, TF$n_survivors, ev_full)
pl_full <- NULL
if (FLOW_SIMPLEX_W > 0 && FLOW_SIMPLEX_PL_W > 0) {
  pl_full <- compute_pl_flow_prior(TF, eb_full, ev_full, target_election = NULL, setting = "e1")
  cat(sprintf("XFT6p Plackett-Luce e1 causal prior precomputed for Event-Simplex CE (pl_prior_w=%.2f)\n", FLOW_SIMPLEX_PL_W))
}
params <- list(objective = "reg:squarederror", eta = 0.05, max_depth = 4,
               subsample = 0.8, colsample_bytree = 0.8, min_child_weight = 5)
tf_dates <- dates[TF$election]
man <- list()
for (e in elections) {
  prior <- unique(TF$election[tf_dates < dates[[e]]])
  if (length(prior) < MIN_PAIRS) { cat(sprintf("XFT3! %-8s only %d prior election(s): no model\n", e, length(prior))); next }
  keep <- TF$election %in% prior
  set.seed(as.integer(Sys.getenv("AUSPOL_XGB_SEED", "42")))
  m <- xgb.train(params = params, data = xgb.DMatrix(X[keep, , drop = FALSE], label = y[keep], missing = NA,
                                                     weight = .onp_w(keep, dates[[e]])),
                 nrounds = NROUNDS, verbose = 0)
  f <- file.path(OUT_W, sprintf("xgb-flows-v1-%s-asat-%s.model", TAG, e))
  xgb.save(m, f)
  te <- TF$election == e
  pe <- pmax(0, predict(m, X[te, , drop = FALSE]))
  if (FLOW_SIMPLEX_W > 0) {
    ev_tr <- ev_full[keep]; eb_tr <- eb_full[keep]
    ev_te <- ev_full[te];   eb_te <- eb_full[te]
    X_sm_tr <- X[keep, , drop = FALSE]; X_sm_te <- X[te, , drop = FALSE]
    pr_tr <- eb_tr; pr_te <- eb_te
    if (!is.null(pl_full)) {
      pr_tr <- (1 - FLOW_SIMPLEX_PL_W) * eb_tr + FLOW_SIMPLEX_PL_W * pl_full[keep]
      pr_te <- (1 - FLOW_SIMPLEX_PL_W) * eb_te + FLOW_SIMPLEX_PL_W * pl_full[te]
      X_sm_tr <- cbind(X_sm_tr, pl_prior = pl_full[keep])
      X_sm_te <- cbind(X_sm_te, pl_prior = pl_full[te])
    }
    .s0 <- as.integer(Sys.getenv("AUSPOL_XGB_SEED", "42"))
    sf <- fit_flow_simplex_xgb(
      X = X_sm_tr, y = y[keep], eb_prior = pr_tr, event_id = ev_tr,
      weights = .onp_w(keep, dates[[e]]), seeds = c(.s0, .s0 + 59L, .s0 + 735L),
      pl_prior_w = if (is.null(pl_full)) 0.0 else FLOW_SIMPLEX_PL_W
    )
    save_flow_simplex_xgb(sf, file.path(OUT_W, sprintf("xgb-flows-v1-%s-simplex-asat-%s", TAG, e)))
    # Renormalise standard xgb prediction per event before blending with simplex prediction
    .gid_te <- as.integer(factor(ev_te))
    .ps_te <- rowsum(pe, .gid_te, reorder = TRUE)[, 1L]
    pe_norm <- ifelse(.ps_te[.gid_te] > 0, pe / .ps_te[.gid_te], eb_te)
    pe <- (1 - FLOW_SIMPLEX_W) * pe_norm + FLOW_SIMPLEX_W * predict_flow_simplex_xgb(sf, X_sm_te, pr_te, ev_te)
  }
  cat(sprintf("XFT3  %-8s %2d prior elections, %5d rows; RMSE on this election %.4f\n",
              e, length(prior), sum(keep), sqrt(mean((pe - y[te])^2))))
  man[[e]] <- data.table(election = e, n_prior = length(prior), n_train = sum(keep), nrounds = NROUNDS,
                         half_life = HL, rmse = sqrt(mean((pe - y[te])^2)), file = basename(f))
}
# ---- 3. live targets: elections not yet held, trained on every corpus row ------
# Every corpus election precedes them, so the all-rows model IS as-at for them.
# Named on the command line (default vic2026,nsw2027), never inferred from the date list.
LIVE <- if (length(a) >= 3) strsplit(a[3], ",")[[1]] else setdiff(c("vic2026", "nsw2027"), unique(TF$election))
for (e in LIVE) {
  if (!e %in% names(dates)) stop("live target ", e, " has no election date")
  if (!all(TF$election %in% names(dates)[dates < dates[[e]]]))
    stop("live target ", e, ": the corpus holds elections on or after it, so an all-rows model would leak")
  set.seed(as.integer(Sys.getenv("AUSPOL_XGB_SEED", "42")))
  m <- xgb.train(params = params, data = xgb.DMatrix(X, label = y, missing = NA, weight = .onp_w(rep(TRUE, nrow(TF)), dates[[e]])),
                 nrounds = NROUNDS, verbose = 0)
  f <- file.path(OUT_W, sprintf("xgb-flows-v1-%s-asat-%s.model", TAG, e))
  xgb.save(m, f)
  if (FLOW_SIMPLEX_W > 0) {
    X_sm_all <- X
    pr_all <- eb_full
    if (!is.null(pl_full)) {
      pr_all <- (1 - FLOW_SIMPLEX_PL_W) * eb_full + FLOW_SIMPLEX_PL_W * pl_full
      X_sm_all <- cbind(X_sm_all, pl_prior = pl_full)
    }
    .s0 <- as.integer(Sys.getenv("AUSPOL_XGB_SEED", "42"))
    sf <- fit_flow_simplex_xgb(
      X = X_sm_all, y = y, eb_prior = pr_all, event_id = ev_full,
      weights = .onp_w(rep(TRUE, nrow(TF)), dates[[e]]), seeds = c(.s0, .s0 + 59L, .s0 + 735L),
      pl_prior_w = if (is.null(pl_full)) 0.0 else FLOW_SIMPLEX_PL_W
    )
    save_flow_simplex_xgb(sf, file.path(OUT_W, sprintf("xgb-flows-v1-%s-simplex-asat-%s", TAG, e)))
  }
  cat(sprintf("XFT5  %-8s LIVE: all %d corpus elections, %d rows -> %s\n", e, uniqueN(TF$election), nrow(TF), basename(f)))
  man[[e]] <- data.table(election = e, n_prior = uniqueN(TF$election), n_train = nrow(TF), nrounds = NROUNDS,
                         half_life = HL, rmse = NA_real_, file = basename(f))
}
M <- rbindlist(man)
fwrite(M, file.path(OUT_W, sprintf("xgb-flows-%s-asat-manifest.csv", TAG)))
cat(sprintf("\nXFT4  wrote %d as-at flow models (tag %s) and %s\n", nrow(M), TAG, basename(tf_feat_f)))
