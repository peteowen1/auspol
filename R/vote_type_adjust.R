# AUSPOL_VOTE_TYPE_FEAT (plans/prereg-vote-type-followup-2026-12-01.md): independents' primary moved by
# a time-forward slope on LAST election's postal and absent vote share by seat. An extension of early_share_adjust()
# (R/demographic_residual.R): called from demographic_residual_apply() beside Labor's early-share shift, before the same
# row rebalance, so every harness, fit_seats_full.R and promote_rebuild.R reach it through the call they already make.
# Internal functions only (no @export), so NAMESPACE and man/ are untouched.

# Which class reads which column of the previous election's vote-type table. OTH_RIGHT on absent share was in the
# prereg and REFUSED on AEF-7 (real minus placebo -0.018 points^2, SE 0.020; its fitted slope keeps 0-6% of itself), so
# it is not read.
VOTE_TYPE_TERMS <- list(IND = c("prev_postal", "prev_absent"))

# "0" off (default and published), "1" on, "shuffle" the placebo (each column permuted between seats within each
# election, fixed seed).
vote_type_mode <- function() {
  v <- Sys.getenv("AUSPOL_VOTE_TYPE_FEAT", "0")
  if (!v %in% c("0", "1", "shuffle")) stop("AUSPOL_VOTE_TYPE_FEAT must be \"0\", \"1\" or \"shuffle\", not ", v)
  v
}

# Path of the table (scripts/build_prev_vote_type_share.R): external/reference/vote-type/prev-vote-type-share.csv.
# AUSPOL_VOTE_TYPE_FILE overrides it, so a screen can read another copy.
# The table is tracked in git (it is small and changes only when an election's vote-type counts do), so a deciding
# run from a worktree snapshot and the promote step read the same vintage.
vote_type_path <- function() {
  f <- Sys.getenv("AUSPOL_VOTE_TYPE_FILE", "")
  if (nzchar(f)) f else file.path(pkg_root(), "external", "reference", "vote-type", "prev-vote-type-share.csv")
}

# Per-class shifts for one election. `shares` is the seat x class matrix (rows named by seat). Returns NULL when off or
# when nothing can be fitted; otherwise a named list of shift vectors (one per class that got a fit), each zero on seats
# with no value or where the class has no candidate (share 0): an independent's vote is never created where none stands.
vote_type_adjust <- function(shares, pair, training, census, feats, tab = NULL) {
  mode <- vote_type_mode()
  if (identical(mode, "0")) return(NULL)
  if (is.null(tab)) {
    f <- vote_type_path()
    if (!file.exists(f)) {
      cat(sprintf("VTF0! %s missing; vote-type shift SKIPPED (run scripts/build_prev_vote_type_share.R)\n", f))
      return(NULL)
    }
    tab <- data.table::fread(f, showProgress = FALSE)
  }
  cols <- unique(unlist(VOTE_TYPE_TERMS))
  vt <- data.table::as.data.table(tab)[, c("pair", "seat", cols), with = FALSE]
  if (identical(mode, "shuffle")) for (k in seq_along(cols)) vt <- .er_shuffle(vt, cols[k], 20261201L + k)
  .p <- pair
  tg <- vt[vt$pair == .p]
  seats <- rownames(shares)
  idx <- match(seats, tg$seat)
  out <- list()
  for (cl in intersect(names(VOTE_TYPE_TERMS), colnames(shares))) {
    terms <- VOTE_TYPE_TERMS[[cl]]
    stands <- shares[, cl] > 0
    Z <- matrix(0, length(seats), length(terms), dimnames = list(seats, terms))
    usable <- character(0)
    for (tm in terms) {
      v <- rep(NA_real_, length(seats)); ok <- !is.na(idx)
      v[ok] <- as.numeric(tg[[tm]][idx[ok]]); ok <- is.finite(v)
      if (sum(ok) < 10 || sum(ok & stands) < 2) next
      s <- stats::sd(v[ok]); if (!is.finite(s) || s <= 0) next
      # Scaled by the spread over every seat with a value (a seat trait), CENTRED over the seats where the class
      # stands, exactly as vote_type_slope() re-centres its rows: the shifts sum to zero over the seats that receive
      # one, so no election-wide level shift rides in that the fit never estimated (prereg ADDENDUM 1 Dec 12:20pm).
      z <- (v[ok] - mean(v[ok])) / s
      Z[ok, tm] <- z - mean(z[stands[ok]])
      usable <- c(usable, tm)
    }
    if (!length(usable)) { cat(sprintf("VTF1 %s %s: no previous vote-type share on file; no shift\n", pair, cl)); next }
    fit <- vote_type_slope(pair, training, census, feats, vt, cl, usable)
    if (is.null(fit)) { cat(sprintf("VTF1 %s %s: too few earlier elections to fit; no shift\n", pair, cl)); next }
    adj <- as.vector(Z[, names(fit$b_shrunk), drop = FALSE] %*% fit$b_shrunk)
    adj[!stands] <- 0
    out[[cl]] <- adj
    cat(sprintf("VTF1 %s %s vote-type shift ON%s (%d seats in %d earlier elections): %s; %d seats standing and shifted, mean |%.2f| max |%.2f| points\n",
                pair, cl, if (identical(mode, "shuffle")) " (SHUFFLED PLACEBO)" else "", fit$n, fit$n_el,
                paste(sprintf("%s slope %+.3f SE %.3f kept %.0f%%", names(fit$b), fit$b, fit$se, 100 * fit$w), collapse = "; "),
                sum(stands & adj != 0), if (any(adj != 0)) mean(abs(adj[adj != 0])) else 0, max(abs(adj))))
  }
  if (!length(out)) return(NULL)
  out
}

# The slopes for one class: its as-at miss (actual_share - xgb_pred) on the within-election z of each term, over seat
# rows where the class stood (xgb_pred > 0) in elections held strictly before `pair`, the census columns partialled out,
# no intercept. Each coefficient shrunk by b^2 / (b^2 + se^2), se clustered on election with G/(G-1): no cut-off, a
# noise slope keeps almost nothing. NULL with fewer than 3 earlier elections or 100 rows. Same recipe as
# early_share_slope().
vote_type_slope <- function(pair, training, census, feats, vt, cl, terms) {
  O <- if (is.data.frame(training)) data.table::as.data.table(training) else {
    if (!file.exists(training)) return(NULL)
    data.table::fread(training, showProgress = FALSE)
  }
  .ex <- pair; .cl <- cl
  O <- O[O$party == .cl & elections_before(O$pair, .ex)]
  if (!nrow(O)) return(NULL)
  # z over ALL the election's seats with a value (a seat trait), then keep the rows where the class stood
  vz <- data.table::copy(vt[vt$pair %in% unique(O$pair)])
  for (tm in terms) {
    x <- vz[[tm]]
    mu <- stats::ave(x, vz$pair, FUN = function(a) mean(a, na.rm = TRUE))
    sdv <- stats::ave(x, vz$pair, FUN = function(a) stats::sd(a, na.rm = TRUE))
    data.table::set(vz, j = paste0("z_", tm), value = (x - mu) / sdv)
  }
  M <- merge(O, vz[, c("pair", "seat", paste0("z_", terms)), with = FALSE], by = c("pair", "seat"))
  M <- M[M$xgb_pred > 0]
  cf <- character(0)
  if (file.exists(census)) {
    C <- unique(data.table::fread(census, showProgress = FALSE), by = c("pair", "seat"))
    cf <- intersect(feats, names(C))
    if (length(cf)) M <- merge(M, C[, c("pair", "seat", cf), with = FALSE], by = c("pair", "seat"), all.x = TRUE)
  }
  X <- as.matrix(M[, paste0("z_", terms), with = FALSE]); colnames(X) <- terms
  X[!is.finite(X)] <- 0                                   # no value for this seat: no information
  y <- M$actual_share - M$xgb_pred
  keep <- is.finite(y) & rowSums(X != 0) > 0
  if (sum(keep) < 100 || length(unique(M$pair[keep])) < 3) return(NULL)
  if (length(cf)) { Zc <- .demo_z(M, cf); Zc[!is.finite(Zc)] <- 0; X <- cbind(X, Zc) }
  X <- X[keep, , drop = FALSE]; y <- y[keep]; pr <- M$pair[keep]
  y <- y - stats::ave(y, pr)
  for (j in seq_len(ncol(X))) X[, j] <- X[, j] - stats::ave(X[, j], pr)
  sdx <- apply(X, 2, stats::sd)
  X <- X[, is.finite(sdx) & sdx > 0, drop = FALSE]
  q <- qr(X)
  if (q$rank < ncol(X)) X <- X[, q$pivot[seq_len(q$rank)], drop = FALSE]
  tt <- intersect(terms, colnames(X))
  if (!length(tt)) return(NULL)
  XtXi <- solve(crossprod(X))
  beta <- as.vector(XtXi %*% crossprod(X, y)); names(beta) <- colnames(X)
  u <- as.vector(y - X %*% beta)
  meat <- Reduce(`+`, lapply(split(seq_along(u), pr), function(i) {
    sc <- crossprod(X[i, , drop = FALSE], u[i]); sc %*% t(sc)
  }))
  G <- length(unique(pr))
  V <- (XtXi %*% meat %*% XtXi) * (G / (G - 1)); dimnames(V) <- list(colnames(X), colnames(X))
  b <- beta[tt]; se <- sqrt(pmax(diag(V)[tt], 0))
  if (any(!is.finite(b)) || any(!is.finite(se))) return(NULL)
  w <- ifelse(b == 0, 0, b^2 / (b^2 + se^2))
  list(b = b, se = se, w = w, b_shrunk = w * b, n = length(y), n_el = G)
}
