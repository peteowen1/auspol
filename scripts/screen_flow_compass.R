# Read-only time-forward screen for AUSPOL_FLOW_COMPASS (Phase 1: party_raw compass).
# NEVER writes to output/. Evaluates baseline vs compass + within-election placebo
# (both test-time --perm=200 and full re-train --retrain-perm=10) strictly time-forward
# using the exact .flow_rates_tf() and xgb.train() recipe of scripts/fit_xgb_flows_tf.R.
#
# Usage:
#   Rscript scripts/screen_flow_compass.R [--perm=200] [--retrain-perm=10] [--hl=2]

options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
suppressMessages(library(data.table))
suppressMessages(library(xgboost))

args <- commandArgs(TRUE)
get_arg <- function(prefix, default) {
  hit <- args[startsWith(args, prefix)]
  if (length(hit)) substring(hit[1], nchar(prefix) + 1L) else default
}
N_PERM    <- as.integer(get_arg("--perm=", "200"))
N_RETRAIN <- as.integer(get_arg("--retrain-perm=", "10"))
HL        <- as.numeric(get_arg("--hl=", "2"))
SEED      <- as.integer(Sys.getenv("AUSPOL_XGB_SEED", "42"))
MIN_PAIRS <- as.integer(Sys.getenv("AUSPOL_ASAT_MIN_PAIRS", "4"))

OUT <- "output"
TX <- fread(file.path(OUT, "xgb-flows-v1-features.csv"), showProgress = FALSE)
base_cols <- jsonlite::fromJSON(readLines(file.path(OUT, "xgb-flows-v1-final-cols.json")))
M0 <- fread(file.path(OUT, "xgb-flows-asat-manifest.csv"), showProgress = FALSE)
NROUNDS <- unique(M0$nrounds); stopifnot(length(NROUNDS) == 1L, is.finite(NROUNDS))
tab_real <- fread(file.path(OUT, "party-compass.csv"), showProgress = FALSE)
cand_dt  <- fread(file.path(OUT, "candidacies.csv"), select = c("election", "seat", "party", "party_raw"), showProgress = FALSE)

dates <- election_dates()
el_dates <- dates[TX$election]
elections <- names(sort(dates[unique(TX$election)]))

cat(sprintf("SC0  screen_flow_compass (READ-ONLY) | %d rows, %d elections (%s..%s) | HL=%.1f | nrounds=%d | perm=%d | retrain_perm=%d\n",
            nrow(TX), length(elections), elections[1], elections[length(elections)], HL, NROUNDS, N_PERM, N_RETRAIN))

# ---- 1. Rebuild time-forward rate columns (identical to fit_xgb_flows_tf.R) ----
rows_out <- vector("list", length(elections)); names(rows_out) <- elections
for (e in elections) {
  te <- which(TX$election == e)
  prior <- which(el_dates < dates[[e]])
  R <- copy(TX[te])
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
stopifnot(nrow(TF) == nrow(TX))

# ---- 2. Attach real compass features and print coverage ----
TF_cmp <- compass_flow_features(TF, tab = tab_real, cand_dt = cand_dt)
cov_by_from <- TF_cmp[, list(
  rows = .N,
  from_ok = round(100 * mean(is.finite(from_econ)), 1),
  dist_ok = round(100 * mean(is.finite(compass_dist)), 1),
  prox_ok = round(100 * mean(is.finite(compass_rel_prox)), 1)
), by = from][order(-rows)]
cat("\nSC1  Compass coverage by `from` class (%):\n")
print(cov_by_from)

# Helper: renormalise raw non-negative predictions within each event_id (always double)
renorm_pred <- function(dt, raw_p) {
  p <- pmax(0, as.numeric(raw_p))
  tmp <- data.table(ev = dt$event_id, p = p)
  tmp[, `:=`(s = sum(p), n = .N), by = ev]
  fifelse(is.na(tmp$s), NA_real_, fifelse(tmp$s > 0, tmp$p / tmp$s, 1 / tmp$n))
}

params <- list(objective = "reg:squarederror", eta = 0.05, max_depth = 4,
               subsample = 0.8, colsample_bytree = 0.8, min_child_weight = 5,
               nthread = 8)

tf_dates <- dates[TF$election]
scored_els <- character(0)
for (e in elections) {
  prior <- unique(TF$election[tf_dates < dates[[e]]])
  if (length(prior) >= MIN_PAIRS) scored_els <- c(scored_els, e)
}
cat(sprintf("\nSC2  Scoring %d time-forward elections: %s\n", length(scored_els), paste(scored_els, collapse = ", ")))

# Fit all as-at models for a given feature table + feature column vector
run_asat <- function(DT, fcols, return_models = FALSE) {
  X <- as.matrix(DT[, ..fcols])
  y <- DT$y
  pred_all <- rep(NA_real_, nrow(DT))
  mods <- if (return_models) list() else NULL
  for (e in scored_els) {
    prior <- unique(DT$election[tf_dates < dates[[e]]])
    keep <- DT$election %in% prior
    te <- DT$election == e
    set.seed(SEED)
    m <- xgb.train(params = params,
                   data = xgb.DMatrix(X[keep, , drop = FALSE], label = y[keep], missing = NA),
                   nrounds = NROUNDS, verbose = 0)
    pred_all[te] <- predict(m, X[te, , drop = FALSE])
    if (return_models) mods[[e]] <- m
  }
  list(pred = renorm_pred(DT, pred_all), models = mods)
}

cmp_cols <- unique(c(base_cols, COMPASS_FLOW_COLS))

t0 <- proc.time()[["elapsed"]]
res_base <- run_asat(TF, base_cols, return_models = FALSE)
t1 <- proc.time()[["elapsed"]]
res_cmp  <- run_asat(TF_cmp, cmp_cols, return_models = TRUE)
t2 <- proc.time()[["elapsed"]]
cat(sprintf("SC3  Trained %d as-at models: baseline %.1fs | compass %.1fs\n",
            length(scored_els), t1 - t0, t2 - t1))

# ---- 3. Evaluation slices + election-clustered SE, LOEO, drop-2-seats ----
EV <- copy(TF_cmp[, list(election, seat, round, from, to, surv, event_id, n_survivors, votes, event_votes, y,
                         from_econ, from_soc, compass_dist, compass_rel_prox)])
EV[, `:=`(p_base = res_base$pred, p_cmp = res_cmp$pred)]
EV_sc <- EV[election %in% scored_els]

summarise_slice <- function(sub, label) {
  r_base <- sqrt(mean((sub$p_base - sub$y)^2))
  r_cmp  <- sqrt(mean((sub$p_cmp  - sub$y)^2))
  # Per-election RMSE paired diff (clustered by election)
  by_e <- sub[, list(
    n = .N,
    rb = sqrt(mean((p_base - y)^2)),
    rc = sqrt(mean((p_cmp  - y)^2)),
    mb = mean((p_base - y)^2),
    mc = mean((p_cmp  - y)^2)
  ), by = election]
  by_e[, `:=`(d_rmse = rc - rb, d_mse = mc - mb)]
  E <- nrow(by_e)
  m_d <- mean(by_e$d_rmse)
  se_d <- stats::sd(by_e$d_rmse) / sqrt(E)
  t_d <- if (se_d > 0) m_d / se_d else NA_real_
  wins <- sum(by_e$d_rmse < 0)

  # LOEO worst-case t (drop each election)
  loeo_t <- vapply(seq_len(E), function(i) {
    v <- by_e$d_rmse[-i]
    s <- stats::sd(v) / sqrt(length(v))
    if (is.finite(s) && s > 0) mean(v) / s else NA_real_
  }, numeric(1))
  if (all(is.na(loeo_t))) {
    worst_loeo_t <- NA_real_
    worst_el <- "none"
  } else {
    wi <- which.max(loeo_t)
    worst_loeo_t <- loeo_t[wi]
    worst_el <- by_e$election[wi]
  }

  # Drop 2 largest-gain seats (Clause 6)
  by_s <- sub[, list(gain = sum((p_base - y)^2) - sum((p_cmp - y)^2)), by = list(election, seat)]
  top2 <- by_s[order(-gain)][seq_len(min(2L, nrow(by_s)))]
  sub_no2 <- sub[!paste(election, seat) %in% paste(top2$election, top2$seat)]
  d_no2 <- sqrt(mean((sub_no2$p_cmp - sub_no2$y)^2)) - sqrt(mean((sub_no2$p_base - sub_no2$y)^2))

  cat(sprintf("  %-34s | n=%5d | base=%.4f | cmp=%.4f | diff=%+.4f (%.2f%%) | mean_el=%+.4f SE=%.4f t=%+.2f | wins=%d/%d | LOEO_worst_t=%+.2f (%s) | drop2_diff=%+.4f\n",
              label, nrow(sub), r_base, r_cmp, r_cmp - r_base, 100 * (r_cmp - r_base) / r_base,
              m_d, se_d, t_d, wins, E, worst_loeo_t, worst_el, d_no2))
  invisible(list(r_base = r_base, r_cmp = r_cmp, diff = r_cmp - r_base, by_e = by_e, t_d = t_d))
}

cat("\nSC4  Time-forward RMSE (0-1 share scale; negative diff = compass better):\n")
s_all    <- summarise_slice(EV_sc, "All scored rows")
s_f2     <- summarise_slice(EV_sc[n_survivors == 2L], "All Decisive Final-2 (n_surv=2)")
s_oth    <- summarise_slice(EV_sc[from %in% c("OTH", "OTH_RIGHT") | to %in% c("OTH", "OTH_RIGHT")], "Targeted OTH/OTH_RIGHT (all)")
s_oth_f2 <- summarise_slice(EV_sc[n_survivors == 2L & (from %in% c("OTH", "OTH_RIGHT") | to %in% c("OTH", "OTH_RIGHT"))], "Targeted OTH/OTH_RIGHT Final-2")
s_min    <- summarise_slice(EV_sc[from %in% c("IND", "OTH", "OTH_RIGHT") | to %in% c("IND", "OTH", "OTH_RIGHT")], "Targeted IND/OTH/OTH_RIGHT (all)")
s_min_f2 <- summarise_slice(EV_sc[n_survivors == 2L & (from %in% c("IND", "OTH", "OTH_RIGHT") | to %in% c("IND", "OTH", "OTH_RIGHT"))], "Targeted IND/OTH/OTH_RIGHT Final-2")
s_maj    <- summarise_slice(EV_sc[from %in% c("ALP", "LNP", "GRN", "ONP")], "Guard: Non-target Majors (from)")

# ---- 4. Within-class party_raw permutation helper ----
shuffle_compass_within_party <- function(tab, seed) {
  set.seed(seed)
  out <- copy(tab)
  for (cl in unique(out$party)) {
    idx <- which(out$party == cl & is.finite(out$econ_lr) & is.finite(out$soc_pc) & out$identifiable_p >= 0.25)
    if (length(idx) > 1L) {
      perm <- sample(idx)
      out[idx, `:=`(econ_lr = out$econ_lr[perm], soc_pc = out$soc_pc[perm])]
    }
  }
  out
}

# ---- 5. Test-time within-election placebo (--perm=200) ----
cat(sprintf("\nSC5  Test-time within-election placebo (%d permutations of party_raw within each party class)...\n", N_PERM))
idx_oth    <- which(EV_sc$from %in% c("OTH", "OTH_RIGHT") | EV_sc$to %in% c("OTH", "OTH_RIGHT"))
idx_oth_f2 <- which(EV_sc$n_survivors == 2L & (EV_sc$from %in% c("OTH", "OTH_RIGHT") | EV_sc$to %in% c("OTH", "OTH_RIGHT")))
TF_sc_base <- TF[election %in% scored_els]

# Pre-compute per-election row indices in TF_sc_base
el_idx_map <- lapply(scored_els, function(e) which(TF_sc_base$election == e))
names(el_idx_map) <- scored_els

perm_rmse_oth    <- numeric(N_PERM)
perm_rmse_oth_f2 <- numeric(N_PERM)
t_p0 <- proc.time()[["elapsed"]]
for (b in seq_len(N_PERM)) {
  tab_p <- shuffle_compass_within_party(tab_real, SEED + 1000L + b)
  DT_p <- compass_flow_features(TF_sc_base, tab = tab_p, cand_dt = cand_dt)
  X_p <- as.matrix(DT_p[, ..cmp_cols])
  raw_p <- rep(NA_real_, nrow(DT_p))
  for (e in scored_els) {
    ii <- el_idx_map[[e]]
    raw_p[ii] <- predict(res_cmp$models[[e]], X_p[ii, , drop = FALSE])
  }
  pn <- renorm_pred(DT_p, raw_p)
  perm_rmse_oth[b]    <- sqrt(mean((pn[idx_oth]    - DT_p$y[idx_oth])^2))
  perm_rmse_oth_f2[b] <- sqrt(mean((pn[idx_oth_f2] - DT_p$y[idx_oth_f2])^2))
}
t_p1 <- proc.time()[["elapsed"]]
cat(sprintf("  Completed %d test-time permutations in %.1fs\n", N_PERM, t_p1 - t_p0))
cat(sprintf("  Targeted OTH/OTH_RIGHT (all):    real=%.4f | placebo_mean=%.4f (sd=%.4f) | gap=%+.4f | p=%.4f\n",
            s_oth$r_cmp, mean(perm_rmse_oth), stats::sd(perm_rmse_oth),
            s_oth$r_cmp - mean(perm_rmse_oth), mean(perm_rmse_oth <= s_oth$r_cmp)))
cat(sprintf("  Targeted OTH/OTH_RIGHT Final-2:  real=%.4f | placebo_mean=%.4f (sd=%.4f) | gap=%+.4f | p=%.4f\n",
            s_oth_f2$r_cmp, mean(perm_rmse_oth_f2), stats::sd(perm_rmse_oth_f2),
            s_oth_f2$r_cmp - mean(perm_rmse_oth_f2), mean(perm_rmse_oth_f2 <= s_oth_f2$r_cmp)))

# ---- 6. Full time-forward re-train placebo (--retrain-perm) ----
if (N_RETRAIN > 0L) {
  cat(sprintf("\nSC6  Full time-forward re-train placebo (%d full 21-election re-trains on within-class shuffled compass)...\n", N_RETRAIN))
  rt_oth <- numeric(N_RETRAIN)
  rt_oth_f2 <- numeric(N_RETRAIN)
  t_r0 <- proc.time()[["elapsed"]]
  for (r in seq_len(N_RETRAIN)) {
    tab_p <- shuffle_compass_within_party(tab_real, SEED + 5000L + r)
    TF_p <- compass_flow_features(TF, tab = tab_p, cand_dt = cand_dt)
    res_p <- run_asat(TF_p, cmp_cols, return_models = FALSE)
    p_sc <- res_p$pred[TF$election %in% scored_els]
    rt_oth[r]    <- sqrt(mean((p_sc[idx_oth]    - EV_sc$y[idx_oth])^2))
    rt_oth_f2[r] <- sqrt(mean((p_sc[idx_oth_f2] - EV_sc$y[idx_oth_f2])^2))
  }
  t_r1 <- proc.time()[["elapsed"]]
  cat(sprintf("  Completed %d full re-trains in %.1fs\n", N_RETRAIN, t_r1 - t_r0))
  cat(sprintf("  Retrain-placebo OTH/OTH_RIGHT (all):   real=%.4f | retrain_placebo=%.4f (sd=%.4f) | gap=%+.4f | real beats %d/%d\n",
              s_oth$r_cmp, mean(rt_oth), stats::sd(rt_oth), s_oth$r_cmp - mean(rt_oth), sum(s_oth$r_cmp < rt_oth), N_RETRAIN))
  cat(sprintf("  Retrain-placebo OTH/OTH_RIGHT Final-2: real=%.4f | retrain_placebo=%.4f (sd=%.4f) | gap=%+.4f | real beats %d/%d\n",
              s_oth_f2$r_cmp, mean(rt_oth_f2), stats::sd(rt_oth_f2), s_oth_f2$r_cmp - mean(rt_oth_f2), sum(s_oth_f2$r_cmp < rt_oth_f2), N_RETRAIN))
}

# ---- 7. Feature importance & concrete party_raw case studies ----
last_el <- scored_els[length(scored_els)]
imp <- xgb.importance(feature_names = cmp_cols, model = res_cmp$models[[last_el]])
cat(sprintf("\nSC7  Top 15 features by gain (as-at %s):\n", last_el))
print(head(imp, 15))

# Case study: Final-2 ALP+LNP exclusions by named minor party_raw
f2_alp <- EV_sc[n_survivors == 2L & surv == "ALP+LNP" & to == "ALP" & from %in% c("OTH", "OTH_RIGHT")]
cand_u <- cand_dt[, list(party_raw = paste(unique(party_raw), collapse = " / ")),
                  by = list(election, k = normalise_seat(seat), party)]
f2_alp[, k := normalise_seat(seat)]
f2_alp <- merge(f2_alp, cand_u, by.x = c("election", "k", "from"), by.y = c("election", "k", "party"), all.x = TRUE)
cases <- f2_alp[!is.na(party_raw), list(
  n = .N,
  actual_to_ALP = round(100 * mean(y), 1),
  base_to_ALP   = round(100 * mean(p_base), 1),
  cmp_to_ALP    = round(100 * mean(p_cmp), 1),
  rmse_base     = round(100 * sqrt(mean((p_base - y)^2)), 2),
  rmse_cmp      = round(100 * sqrt(mean((p_cmp  - y)^2)), 2)
), by = list(from, party_raw)][n >= 15][order(actual_to_ALP)]
cat("\nSC8  Case study -- OTH / OTH_RIGHT -> ALP when ALP+LNP survive (n >= 15, % scale):\n")
print(cases)
