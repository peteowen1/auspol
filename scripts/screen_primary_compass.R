# Read-only time-forward screen for AUSPOL_XGB_COMPASS (Phase 2: primary vote).
# NEVER writes to output/. Mirrors scripts/fit_xgb_primary_asat.R's exact base_margin=2,
# params, and time-forward cutoff, comparing baseline feat_cols vs + COMPASS_PRIMARY_COLS
# across all eligible pairs + within-election test-time placebo (--perm=200).
#
# Usage:
#   Rscript scripts/screen_primary_compass.R [--perm=200]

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
SEED      <- as.integer(Sys.getenv("AUSPOL_XGB_SEED", "42"))
MIN_PAIRS <- as.integer(Sys.getenv("AUSPOL_ASAT_MIN_PAIRS", "4"))

OUT <- "output"
ALL <- fread(file.path(OUT, "xgb-primary-v6-features.csv"), showProgress = FALSE)
id_cols <- c("pair", "seat", "party", "actual_share")
base_cols <- setdiff(names(ALL), c(id_cols, "x_notional_adj"))
stopifnot("base_pred" %in% base_cols)

tab_real <- fread(file.path(OUT, "party-compass.csv"), showProgress = FALSE)
ind_real <- fread(file.path(OUT, "ind-compass.csv"), showProgress = FALSE)
cand_dt  <- fread(file.path(OUT, "candidacies.csv"), select = c("election", "seat", "party", "party_raw"), showProgress = FALSE)

dates <- election_dates(unique(ALL$pair))
ALL[, .date := dates[pair]]
targets <- names(sort(dates))

# Attach compass primary features
ALL_cmp <- compass_primary_features(ALL, tab = tab_real, ind_tab = ind_real, cand_dt = cand_dt)
cmp_cols <- unique(c(base_cols, COMPASS_PRIMARY_COLS))

cat(sprintf("SCP0 screen_primary_compass (READ-ONLY) | %d rows, %d pairs | base=%d cols, cmp=%d cols | perm=%d\n",
            nrow(ALL), uniqueN(ALL$pair), length(base_cols), length(cmp_cols), N_PERM))
cat("\nSCP1 Compass primary coverage by party (%):\n")
print(ALL_cmp[, list(
  rows = .N,
  econ_ok = round(100 * mean(is.finite(compass_econ)), 1),
  qual_ok = round(100 * mean(is.finite(compass_qual_max)), 1),
  q2_ok   = round(100 * mean(is.finite(compass_qual_2nd)), 1)
), by = party][order(-rows)])

params <- list(objective = "reg:squarederror", eta = 0.05, max_depth = 4,
               subsample = 0.8, colsample_bytree = 0.8, min_child_weight = 5,
               nthread = 8)

scored_pairs <- character(0)
for (tg in targets) {
  if (sum(dates < dates[[tg]]) >= MIN_PAIRS) scored_pairs <- c(scored_pairs, tg)
}
cat(sprintf("\nSCP2 Scoring %d time-forward pairs (%s..%s)\n",
            length(scored_pairs), scored_pairs[1], scored_pairs[length(scored_pairs)]))

# Read shipped as-at manifest nrounds per target if available (exact parity + fast),
# else fall back to 150 rounds.
man_f <- file.path(OUT, "xgb-primary-asat-manifest.csv")
nrounds_map <- if (file.exists(man_f)) {
  m0 <- fread(man_f, showProgress = FALSE)
  setNames(as.integer(m0$nrounds), m0$target)
} else integer(0)

run_primary_asat <- function(DT, fcols, return_models = FALSE) {
  X <- as.matrix(DT[, ..fcols])
  y <- DT$actual_share
  bm <- DT$base_pred
  pred <- rep(NA_real_, nrow(DT))
  mods <- if (return_models) list() else NULL
  for (tg in scored_pairs) {
    tp <- names(dates)[dates < dates[[tg]]]
    tr <- DT$pair %in% tp
    te <- DT$pair == tg
    nr <- if (tg %in% names(nrounds_map) && is.finite(nrounds_map[[tg]]) && nrounds_map[[tg]] >= 20L) nrounds_map[[tg]] else 150L
    dtr <- xgb.DMatrix(X[tr, , drop = FALSE], label = y[tr], base_margin = bm[tr], missing = NA)
    dte <- xgb.DMatrix(X[te, , drop = FALSE], base_margin = bm[te], missing = NA)
    set.seed(SEED)
    m <- xgb.train(params = params, data = dtr, nrounds = nr, verbose = 0)
    pred[te] <- pmax(0, predict(m, dte))
    if (return_models) mods[[tg]] <- m
  }
  list(pred = pred, models = mods)
}

t0 <- proc.time()[["elapsed"]]
r_base <- run_primary_asat(ALL, base_cols, return_models = FALSE)
t1 <- proc.time()[["elapsed"]]
r_cmp  <- run_primary_asat(ALL_cmp, cmp_cols, return_models = TRUE)
t2 <- proc.time()[["elapsed"]]
cat(sprintf("SCP3 Trained %d as-at primary models: baseline %.1fs | compass %.1fs\n",
            length(scored_pairs), t1 - t0, t2 - t1))

EV <- copy(ALL_cmp[, list(pair, seat, party, actual_share, base_pred, compass_qual_max, compass_econ, compass_soc)])
EV[, `:=`(p_base = r_base$pred, p_cmp = r_cmp$pred)]
EV_sc <- EV[pair %in% scored_pairs]

summarise_p <- function(sub, label, weighted = FALSE) {
  w <- if (weighted) pmax(1, sub$actual_share) else rep(1, nrow(sub))
  rb <- sqrt(stats::weighted.mean((sub$p_base - sub$actual_share)^2, w = w))
  rc <- sqrt(stats::weighted.mean((sub$p_cmp  - sub$actual_share)^2, w = w))
  by_e <- sub[, {
    ww <- if (weighted) pmax(1, actual_share) else rep(1, .N)
    list(rb = sqrt(stats::weighted.mean((p_base - actual_share)^2, w = ww)),
         rc = sqrt(stats::weighted.mean((p_cmp  - actual_share)^2, w = ww)))
  }, by = pair]
  by_e[, d := rc - rb]
  E <- nrow(by_e)
  md <- mean(by_e$d); se <- stats::sd(by_e$d) / sqrt(E); td <- if (se > 0) md / se else NA_real_
  loeo_t <- vapply(seq_len(E), function(i) {
    v <- by_e$d[-i]; s <- stats::sd(v) / sqrt(length(v)); if (is.finite(s) && s > 0) mean(v) / s else NA_real_
  }, numeric(1))
  wi <- which.max(loeo_t)
  by_s <- sub[, list(gain = sum((p_base - actual_share)^2) - sum((p_cmp - actual_share)^2)), by = list(pair, seat)]
  top2 <- by_s[order(-gain)][seq_len(min(2L, nrow(by_s)))]
  sub2 <- sub[!paste(pair, seat) %in% paste(top2$pair, top2$seat)]
  w2 <- if (weighted) pmax(1, sub2$actual_share) else rep(1, nrow(sub2))
  d2 <- sqrt(stats::weighted.mean((sub2$p_cmp - sub2$actual_share)^2, w = w2)) -
        sqrt(stats::weighted.mean((sub2$p_base - sub2$actual_share)^2, w = w2))
  cat(sprintf("  %-36s | n=%5d | base=%.4f | cmp=%.4f | diff=%+.4f (%+.2f%%) | mean_el=%+.4f SE=%.4f t=%+.2f | wins=%d/%d | LOEO_worst_t=%+.2f (%s) | drop2=%+.4f\n",
              label, nrow(sub), rb, rc, rc - rb, 100 * (rc - rb) / rb, md, se, td,
              sum(by_e$d < 0), E, loeo_t[wi], by_e$pair[wi], d2))
  invisible(list(rb = rb, rc = rc, td = td))
}

cat("\nSCP4 Time-forward primary RMSE (percentage points; negative = compass better):\n")
s_all   <- summarise_p(EV_sc, "All cells (unweighted)", FALSE)
s_min_u <- summarise_p(EV_sc[party %in% c("IND", "OTH", "OTH_RIGHT")], "Targeted IND/OTH/OTH_RIGHT (unwtd)", FALSE)
s_min_w <- summarise_p(EV_sc[party %in% c("IND", "OTH", "OTH_RIGHT")], "Targeted IND/OTH/OTH_RIGHT (share-w)", TRUE)
s_ind_u <- summarise_p(EV_sc[party == "IND"], "IND only (unweighted)", FALSE)
s_ind_w <- summarise_p(EV_sc[party == "IND"], "IND only (share-weighted)", TRUE)
s_oth_u <- summarise_p(EV_sc[party %in% c("OTH", "OTH_RIGHT")], "OTH/OTH_RIGHT only (unweighted)", FALSE)
s_maj   <- summarise_p(EV_sc[party %in% c("ALP", "LNP", "GRN", "ONP")], "Guard: Majors (ALP/LNP/GRN/ONP)", FALSE)

# ---- Test-time within-election placebo (--perm=200) ----
cat(sprintf("\nSCP5 Test-time within-election placebo (%d permutations of IND qual/coords + party_raw within class)...\n", N_PERM))
ALL_sc <- ALL[pair %in% scored_pairs]
pair_idx <- lapply(scored_pairs, function(tg) which(ALL_sc$pair == tg))
names(pair_idx) <- scored_pairs
idx_min <- which(ALL_sc$party %in% c("IND", "OTH", "OTH_RIGHT"))
idx_ind <- which(ALL_sc$party == "IND")
w_min <- pmax(1, ALL_sc$actual_share[idx_min])
w_ind <- pmax(1, ALL_sc$actual_share[idx_ind])

perm_min_w <- numeric(N_PERM)
perm_ind_w <- numeric(N_PERM)
t_p0 <- proc.time()[["elapsed"]]
for (b in seq_len(N_PERM)) {
  set.seed(SEED + 2000L + b)
  # Permute party-compass within party class
  tp <- copy(tab_real)
  for (cl in unique(tp$party)) {
    ii <- which(tp$party == cl & is.finite(tp$econ_lr) & tp$identifiable_p >= 0.25)
    if (length(ii) > 1L) {
      pm <- sample(ii)
      tp[ii, `:=`(econ_lr = tp$econ_lr[pm], soc_pc = tp$soc_pc[pm])]
    }
  }
  # Permute ind-compass within each election
  ip <- copy(ind_real)
  for (el in unique(ip$election)) {
    ii <- which(ip$election == el)
    if (length(ii) > 1L) {
      pm <- sample(ii)
      ip[ii, `:=`(econ_lr = ip$econ_lr[pm], soc_pc = ip$soc_pc[pm], qual_score = ip$qual_score[pm])]
    }
  }
  DT_p <- compass_primary_features(ALL_sc, tab = tp, ind_tab = ip, cand_dt = cand_dt)
  X_p <- as.matrix(DT_p[, ..cmp_cols])
  bm_p <- DT_p$base_pred
  pr <- rep(NA_real_, nrow(DT_p))
  for (tg in scored_pairs) {
    ii <- pair_idx[[tg]]
    pr[ii] <- pmax(0, predict(r_cmp$models[[tg]], xgb.DMatrix(X_p[ii, , drop = FALSE], base_margin = bm_p[ii], missing = NA)))
  }
  perm_min_w[b] <- sqrt(stats::weighted.mean((pr[idx_min] - DT_p$actual_share[idx_min])^2, w = w_min))
  perm_ind_w[b] <- sqrt(stats::weighted.mean((pr[idx_ind] - DT_p$actual_share[idx_ind])^2, w = w_ind))
}
t_p1 <- proc.time()[["elapsed"]]
cat(sprintf("  Completed %d permutations in %.1fs\n", N_PERM, t_p1 - t_p0))
cat(sprintf("  Targeted IND/OTH/OTH_RIGHT (share-w): real=%.4f | placebo=%.4f (sd=%.4f) | gap=%+.4f | p=%.4f\n",
            s_min_w$rc, mean(perm_min_w), stats::sd(perm_min_w), s_min_w$rc - mean(perm_min_w), mean(perm_min_w <= s_min_w$rc)))
cat(sprintf("  IND only (share-w):                   real=%.4f | placebo=%.4f (sd=%.4f) | gap=%+.4f | p=%.4f\n",
            s_ind_w$rc, mean(perm_ind_w), stats::sd(perm_ind_w), s_ind_w$rc - mean(perm_ind_w), mean(perm_ind_w <= s_ind_w$rc)))

last_tg <- scored_pairs[length(scored_pairs)]
imp <- xgb.importance(feature_names = cmp_cols, model = r_cmp$models[[last_tg]])
cat(sprintf("\nSCP6 Top 15 primary features by gain (as-at %s):\n", last_tg))
print(head(imp, 15))
cat("\nSCP6b Compass feature ranks:\n")
imp[, rank := .I]
print(imp[Feature %in% COMPASS_PRIMARY_COLS])
