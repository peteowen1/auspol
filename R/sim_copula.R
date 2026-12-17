# Strictly time-forward simulator covariance & per-party SD calibration
# (AUSPOL_SIM_COPULA, AUSPOL_SEAT_PARTY_COR, AUSPOL_PARTY_SD_CAL).
#
# Why these three exist (26-election strictly time-forward benchmark, 17 Dec 2026):
#   1. AUSPOL_SIM_COPULA="1": Under AUSPOL_SEAT_CLUSTER_COR="both", summing a
#      thin-tailed Gaussian cluster shock rnorm() with a fat-tailed empirical
#      error_q own-seat shock diluted upset tails via CLT (+0.0031 All-26 LL,
#      +0.0586 Non-Major LL). Combining Z_tot = Z_clu + Z_own on the unit-variance
#      Gaussian scale first, then mapping through Q_k(pnorm(Z_tot)), preserves
#      100% exact empirical error_q marginals AND full joint cluster correlation.
#   2. AUSPOL_SEAT_PARTY_COR="1": Empirical demeaned seat residuals exhibit strong
#      zero-sum within-seat anti-correlation (Cor(ALP, LNP) = -0.327,
#      Cor(ALP, IND) = -0.327, Cor(LNP, IND) = -0.296, Cor(LNP, OTH_RIGHT) = -0.297).
#      Applying the strictly time-forward Cholesky factor L_seat to both cluster
#      and own-seat latent Gaussian draws captures real seat-level vote trade-offs.
#   3. AUSPOL_PARTY_SD_CAL="damp": Relative to party-blind level_sd (1.10, 8.67),
#      59-feature normalized seat-error SDs vary cleanly across classes (GRN ~0.64,
#      OTH ~0.64, ALP ~0.88, LNP ~0.91, ONP ~0.95, OTH_RIGHT ~1.21, IND ~1.26).
#      Damped 50% time-forward per-party calibration cuts All-26 LL -0.0053 and
#      Non-Major LL -0.1359 while holding Joint Seat-Total CRPS identical (2.847)
#      and achieving the best Majority-Probability Log-Loss (0.2589).

.sim_copula_cache <- new.env(parent = emptyenv())

.sim_copula_residuals <- function(pred_path = NULL) {
  if (is.null(pred_path)) {
    p1 <- out_path("xgb-primary-asat-predictions.csv")
    p2 <- file.path("output", "xgb-primary-asat-predictions.csv")
    pred_path <- if (file.exists(p1)) p1 else if (file.exists(p2)) p2 else p1
  }
  if (!file.exists(pred_path)) return(NULL)
  mt <- as.character(file.info(pred_path)$mtime)
  key <- paste0(normalizePath(pred_path, winslash = "/", mustWork = FALSE), "|", mt)
  if (exists(key, envir = .sim_copula_cache, inherits = FALSE)) {
    return(get(key, envir = .sim_copula_cache, inherits = FALSE))
  }
  dt <- tryCatch(
    data.table::fread(pred_path, select = c("pair", "seat", "party", "actual_share", "xgb_pred"), showProgress = FALSE),
    error = function(e) NULL
  )
  if (is.null(dt) || !nrow(dt)) return(NULL)
  dt <- dt[is.finite(actual_share) & is.finite(xgb_pred)]
  if (!nrow(dt)) return(NULL)
  dt[, err := actual_share - xgb_pred]
  dt[, seat_err := err - mean(err), by = list(pair, party)]
  dt[, base_sd := 1.10 + 8.67 * sqrt(pmax(xgb_pred, 0.5) * (100 - pmin(xgb_pred, 99.5))) / 100]
  dt[, z_err := seat_err / base_sd]
  dt <- dt[is.finite(z_err)]
  assign(key, dt, envir = .sim_copula_cache)
  dt
}

.make_pd_cor <- function(M, shrink = 0.15, eig_floor = 0.05) {
  k <- nrow(M)
  if (k <= 1L) return(matrix(1, k, k, dimnames = dimnames(M)))
  M[!is.finite(M)] <- 0
  diag(M) <- 1
  M <- 0.5 * (M + t(M))
  M <- (1 - shrink) * M + shrink * diag(k)
  ev <- eigen(M, symmetric = TRUE)
  M2 <- ev$vectors %*% (pmax(ev$values, eig_floor) * t(ev$vectors))
  d <- sqrt(diag(M2))
  out <- M2 / outer(d, d)
  diag(out) <- 1
  dimnames(out) <- dimnames(M)
  out
}

#' Strictly time-forward within-seat cross-party correlation matrix
#'
#' Estimates the residual correlation matrix across party classes using ONLY
#' elections strictly prior to `target_election` in `xgb-primary-asat-predictions.csv`,
#' shrunk toward identity and eigen-floored to guarantee positive definiteness.
#' Returns `NULL` gracefully when the prediction file is absent or fewer than
#' `min_elections` prior elections exist.
#'
#' @param target_election Election label, e.g. `"nsw2027"`.
#' @param parties Character vector of share column names.
#' @param pred_path Optional path to `xgb-primary-asat-predictions.csv`.
#' @param shrink Shrinkage weight toward the identity matrix in `[0, 1]` (default `0.15`).
#' @param min_elections Minimum prior elections required before returning non-`NULL` (default `4L`).
#' @param quiet Suppress diagnostic log line.
#' @return A `K x K` positive-definite correlation matrix with dimnames `list(parties, parties)`
#'   and attribute `n_elections`, or `NULL`.
#' @export
seat_party_cor_for <- function(target_election, parties, pred_path = NULL,
                               shrink = 0.15, min_elections = 4L, quiet = TRUE) {
  K <- length(parties)
  if (K < 2L) return(NULL)
  dt <- .sim_copula_residuals(pred_path)
  if (is.null(dt)) return(NULL)
  prior_mask <- tryCatch(elections_before(dt$pair, target_election), error = function(e) NULL)
  if (is.null(prior_mask)) return(NULL)
  pr <- dt[prior_mask]
  n_el <- length(unique(pr$pair))
  if (n_el < as.integer(min_elections)) return(NULL)
  W <- data.table::dcast(pr, pair + seat ~ party, value.var = "z_err", fun.aggregate = mean)
  C <- diag(K)
  dimnames(C) <- list(parties, parties)
  avail <- intersect(parties, names(W))
  if (length(avail) >= 2L) {
    sub <- as.matrix(W[, avail, with = FALSE])
    cm <- suppressWarnings(stats::cor(sub, use = "pairwise.complete.obs"))
    C[avail, avail] <- cm
  }
  C <- .make_pd_cor(C, shrink = shrink)
  attr(C, "n_elections") <- n_el
  if (!quiet) {
    al <- if (all(c("ALP", "LNP") %in% parties)) C["ALP", "LNP"] else NA_real_
    li <- if (all(c("LNP", "IND") %in% parties)) C["LNP", "IND"] else NA_real_
    cat(sprintf("SPC1 %s: seat party cor from %d prior elections (ALP-LNP %+.2f, LNP-IND %+.2f)\n",
                target_election, n_el, al, li))
  }
  C
}

#' Strictly time-forward per-party seat-SD calibration multipliers
#'
#' Computes shrunk per-party multipliers on `level_sd` using ONLY elections strictly
#' prior to `target_election`. Supports `"damp"` (50% damped toward 1.0 across all
#' classes, preserving joint seat-total CRPS while improving single-seat and
#' non-major log-loss), `"minor"` (non-majors only, majors held at 1.0), `"full"`
#' (undamped), and `"0"` (off, returns `NULL`).
#'
#' @param target_election Election label, e.g. `"nsw2027"`.
#' @param parties Character vector of share column names.
#' @param mode One of `"0"`, `"damp"`, `"minor"`, `"full"`.
#' @param pred_path Optional path to `xgb-primary-asat-predictions.csv`.
#' @param min_elections Minimum prior elections required (default `4L`).
#' @param min_cells Minimum prior cells for a class to move off `1.0` (default `50L`).
#' @param k_shrink Empirical-Bayes shrinkage pseudocount toward `1.0` (default `150`).
#' @param quiet Suppress diagnostic log line.
#' @return Named numeric vector over `parties` (with attribute `n_elections`), or `NULL`.
#' @export
party_sd_cal_for <- function(target_election, parties, mode = "damp",
                             pred_path = NULL, min_elections = 4L,
                             min_cells = 50L, k_shrink = 150, quiet = TRUE) {
  if (is.null(mode) || !nzchar(mode) || identical(mode, "0")) return(NULL)
  if (!mode %in% c("damp", "minor", "full")) {
    stop("AUSPOL_PARTY_SD_CAL must be \"0\", \"damp\", \"minor\" or \"full\"; got \"", mode, "\"", call. = FALSE)
  }
  dt <- .sim_copula_residuals(pred_path)
  if (is.null(dt)) return(NULL)
  prior_mask <- tryCatch(elections_before(dt$pair, target_election), error = function(e) NULL)
  if (is.null(prior_mask)) return(NULL)
  pr <- dt[prior_mask]
  n_el <- length(unique(pr$pair))
  if (n_el < as.integer(min_elections)) return(NULL)
  raw <- stats::setNames(rep(1.0, length(parties)), parties)
  for (p in parties) {
    zp <- pr$z_err[pr$party == p]
    n_p <- length(zp)
    if (n_p >= as.integer(min_cells)) {
      w <- n_p / (n_p + k_shrink)
      raw[[p]] <- min(max(w * stats::sd(zp) + (1 - w) * 1.0, 0.55), 1.45)
    }
  }
  mult <- switch(mode,
    damp  = 1.0 + 0.50 * (raw - 1.0),
    minor = ifelse(names(raw) %in% c("ALP", "LNP"), 1.0, raw),
    full  = raw
  )
  names(mult) <- parties
  attr(mult, "n_elections") <- n_el
  if (!quiet) {
    cat(sprintf("PSD1 %s: party SD cal (%s, %d prior elections): %s\n",
                target_election, mode, n_el,
                paste(sprintf("%s=%.2f", names(mult), mult), collapse = " ")))
  }
  mult
}

#' Apply per-party SD calibration multipliers to an `sd_override` matrix
#'
#' Computes the effective per-cell SD matrix from `level_sd`, `level_mult`, and
#' `sd_override`, then multiplies each column by `party_sd_cal[col]`. When
#' `party_sd_cal` is `NULL` (or all `1.0`) or `level_sd` is `NULL`, returns
#' `sd_override` unchanged.
#'
#' @param sd_override Optional existing `sd_override` matrix (may contain `NA`), or `NULL`.
#' @param shares Seats x classes predicted shares matrix.
#' @param level_sd Two-element `c(a, b)` vector, or `NULL`.
#' @param level_mult Optional named per-class multiplier vector.
#' @param party_sd_cal Optional named numeric multiplier vector from [party_sd_cal_for()].
#' @return Updated `sd_override` matrix (same dimnames as `shares`), or `sd_override` unchanged.
#' @export
apply_party_sd_cal <- function(sd_override, shares, level_sd, level_mult = NULL, party_sd_cal = NULL) {
  if (is.null(party_sd_cal) || is.null(level_sd)) return(sd_override)
  sh <- as.matrix(shares)
  parties <- colnames(sh)
  K <- ncol(sh)
  nseat <- nrow(sh)
  mv <- rep(1.0, K)
  hit <- match(names(party_sd_cal), parties)
  ok <- !is.na(hit) & is.finite(party_sd_cal)
  mv[hit[ok]] <- as.numeric(party_sd_cal[ok])
  if (all(abs(mv - 1.0) < 1e-12)) return(sd_override)
  lm_vec <- rep(1.0, K)
  if (!is.null(level_mult)) {
    hl <- match(names(level_mult), parties)
    okl <- !is.na(hl) & is.finite(level_mult)
    lm_vec[hl[okl]] <- as.numeric(level_mult[okl])
  }
  ppm <- pmin(pmax(unname(sh), 0), 100) / 100
  base <- level_sd[1L] + level_sd[2L] * matrix(lm_vec, nseat, K, byrow = TRUE) * sqrt(ppm * (1 - ppm))
  dimnames(base) <- dimnames(sh)
  if (!is.null(sd_override)) {
    ov <- as.matrix(sd_override)
    if (!is.null(rownames(ov)) && !is.null(rownames(sh))) ov <- ov[rownames(sh), , drop = FALSE]
    if (!is.null(colnames(ov)) && !is.null(parties)) ov <- ov[, parties, drop = FALSE]
    use_ov <- is.finite(ov)
    base[use_ov] <- ov[use_ov]
  }
  out <- base * matrix(mv, nseat, K, byrow = TRUE)
  dimnames(out) <- dimnames(sh)
  out
}
