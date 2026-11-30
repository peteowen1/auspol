# Seat-specific preference flows from booth Census profiles ------------------
#
# Lane B of docs/plans/more-flow-data-2026-12-01.md; pre-registration
# docs/plans/prereg-flow-census-2026-12-01.md. EXPERIMENTAL: nothing in the
# forecast or the harnesses calls these functions yet.
#
# The model, at one booth with counted pair (L, R), L the more LEFT of the two
# by FLOW_CENSUS_ORDER so "flow to L" means one direction in every pairing:
#
#   TCP share of L = primary share of L + sum_k f_k * primary share of class k
#   logit f_k      = a[pairing, k] + u[election, k] + v[seat-election, k] + z . beta_k
#
# where k runs over the classes of the candidates outside the pair. `beta_k` is
# the Census effect; `u` and `v` soak up election-wide and seat/candidate quirks
# in training so they cannot leak into `beta`, and are zero for prediction.
# `a` is ridge-shrunk toward a free class mean `m_k`, which is also the value
# used for a pairing never seen in training.

# Left-to-right order used to orient a counted pair
# @keywords internal
FLOW_CENSUS_ORDER <- c("GRN", "ALP", "IND", "OTH", "LNP", "OTH_RIGHT", "ONP")

# Orient counted pairs left to right
#
# @param a,b Character vectors of the two counted candidates' classes.
# @return data.table with `left`, `right`, `pairing` ("LEFT|RIGHT") and
#   `a_is_left` (TRUE where `a` is the left one). Pairs of one class, or with a
#   class outside [FLOW_CENSUS_ORDER], get `NA` pairing.
# @keywords internal
flow_census_orient <- function(a, b) {
  ra <- match(a, FLOW_CENSUS_ORDER); rb <- match(b, FLOW_CENSUS_ORDER)
  ok <- !is.na(ra) & !is.na(rb) & ra != rb
  a_left <- ok & ra < rb
  left <- ifelse(a_left, a, b); right <- ifelse(a_left, b, a)
  data.table::data.table(left = ifelse(ok, left, NA_character_), right = ifelse(ok, right, NA_character_),
                         pairing = ifelse(ok, paste0(left, "|", right), NA_character_), a_is_left = a_left)
}

# Nearest booth for each point (Voronoi catchment), brute force in chunks
#
# @param px,py Coordinates of the points (e.g. SA1 locations), metres.
# @param bx,by Coordinates of the booths, metres.
# @param chunk Points per chunk (memory is `chunk * length(bx)` doubles).
# @return Integer index into the booths for every point.
# @keywords internal
flow_census_nearest <- function(px, py, bx, by, chunk = 2000L) {
  stopifnot(length(px) == length(py), length(bx) == length(by), length(bx) > 0L)
  out <- integer(length(px))
  for (s in seq(1L, length(px), by = chunk)) {
    i <- s:min(length(px), s + chunk - 1L)
    d <- outer(px[i], bx, "-")^2 + outer(py[i], by, "-")^2
    out[i] <- max.col(-d, ties.method = "first")
  }
  out
}

# Booth Census profile from its catchment
#
# @param census data.table, one row per SA1, with the numerator/base columns
#   named in `features`.
# @param booth_of Integer booth index per SA1 row (from [flow_census_nearest()]).
# @param n_booth Number of booths.
# @param features Named list: feature name -> c(numerator column, base column).
# @return Matrix `n_booth x length(features)` of shares (NA where the booth
#   caught no SA1 or the base is zero), with attribute `n_sa1` per booth.
# @keywords internal
flow_census_profile <- function(census, booth_of, n_booth, features) {
  stopifnot(nrow(census) == length(booth_of))
  n_sa1 <- tabulate(booth_of, nbins = n_booth)
  M <- matrix(NA_real_, n_booth, length(features), dimnames = list(NULL, names(features)))
  for (f in names(features)) {
    num <- rowsum(census[[features[[f]][1]]], booth_of, reorder = TRUE)
    den <- rowsum(census[[features[[f]][2]]], booth_of, reorder = TRUE)
    idx <- as.integer(rownames(num))
    M[idx, f] <- ifelse(den[, 1] > 0, num[, 1] / den[, 1], NA_real_)
  }
  attr(M, "n_sa1") <- n_sa1
  M
}

# The eight pre-registered features (numerator, base) of the SA1 table
# @keywords internal
FLOW_CENSUS_FEATURES <- list(
  age18_34 = c("n18_34", "adults"), age65p = c("n65p", "adults"), no_religion = c("n_norel", "rel_base"),
  degree = c("n_degree", "p15"), trades = c("n_trades", "adults"), overseas = c("n_overseas", "cob_base"),
  renting = c("n_rent", "rent_base"), income1500 = c("n_inc", "inc_base"))

# Fit the booth flow model
#
# @param booths data.table, one row per booth: `bid` (1..n, row order),
#   `election`, `se` (seat-election key), `pairing`, `T` (two-candidate total),
#   `y` (left share of the two-candidate count), `pL` (left candidate's primary
#   share of `T`).
# @param long data.table, one row per (booth, excluded class): `bid`, `k`, `x`
#   (that class's primary share of `T`).
# @param Z Numeric matrix, one row per booth (in `bid` order), standardised
#   features; ignored when `census = FALSE`.
# @param lambda Named numeric: `a`, `u`, `v`, `beta` ridge penalties.
# @param census FALSE fits the pooled model (beta fixed at zero).
# @param s2 Nominal booth residual variance (share scale). The data term is
#   divided by it, so each `lambda` reads as a prior precision on the logit
#   scale (prior sd = 1 / sqrt(2 * lambda)) whatever the data's scale.
# @param maxit Passed to [stats::optim()].
# @return A list of class `flow_census_fit`.
# @keywords internal
flow_census_fit <- function(booths, long, Z = NULL, lambda = c(a = 10, u = 10, v = 10, beta = 10),
                            census = TRUE, s2 = 0.02^2, maxit = 1000L) {
  stopifnot(all(booths$bid == seq_len(nrow(booths))), all(long$bid %in% booths$bid))
  if (census) stopifnot(!is.null(Z), nrow(Z) == nrow(booths), all(is.finite(Z)))
  ks <- sort(unique(long$k))
  pk <- paste(booths$pairing[long$bid], long$k, sep = "~")
  ek <- paste(booths$election[long$bid], long$k, sep = "~")
  sk <- paste(booths$se[long$bid], long$k, sep = "~")
  lv_a <- sort(unique(pk)); lv_u <- sort(unique(ek)); lv_v <- sort(unique(sk))
  ia <- match(pk, lv_a); iu <- match(ek, lv_u); iv <- match(sk, lv_v); ik <- match(long$k, ks)
  a_k <- match(sub("^.*~", "", lv_a), ks)
  na <- length(lv_a); nu <- length(lv_u); nv <- length(lv_v); nk <- length(ks)
  nf <- if (census) ncol(Z) else 0L
  w <- booths$T / mean(booths$T)
  bid <- long$bid; x <- long$x
  Zl <- if (census) Z[bid, , drop = FALSE] else NULL
  # parameter vector: a (na), m (nk), u (nu), v (nv), beta (nk x nf, column-major)
  unpack <- function(p) {
    o <- 0L
    a <- p[o + seq_len(na)]; o <- o + na
    m <- p[o + seq_len(nk)]; o <- o + nk
    u <- p[o + seq_len(nu)]; o <- o + nu
    v <- p[o + seq_len(nv)]; o <- o + nv
    beta <- if (nf) matrix(p[o + seq_len(nk * nf)], nk, nf) else NULL
    list(a = a, m = m, u = u, v = v, beta = beta)
  }
  eta_of <- function(q) {
    e <- q$a[ia] + q$u[iu] + q$v[iv]
    if (nf) e <- e + rowSums(Zl * q$beta[ik, , drop = FALSE])
    e
  }
  nb <- nrow(booths)
  fn_gr <- function(p, grad = FALSE) {
    q <- unpack(p)
    f <- stats::plogis(eta_of(q))
    yhat <- booths$pL + .fc_sum(x * f, bid, nb)
    r <- yhat - booths$y
    L <- sum(w * r^2) / s2 + lambda[["a"]] * sum((q$a - q$m[a_k])^2) + lambda[["u"]] * sum(q$u^2) +
      lambda[["v"]] * sum(q$v^2) + (if (nf) lambda[["beta"]] * sum(q$beta^2) else 0)
    if (!grad) return(L)
    g <- 2 * w[bid] * r[bid] * x * f * (1 - f) / s2
    da <- q$a - q$m[a_k]
    ga <- .fc_sum(g, ia, na) + 2 * lambda[["a"]] * da
    gm <- -2 * lambda[["a"]] * .fc_sum(da, a_k, nk)
    gu <- .fc_sum(g, iu, nu) + 2 * lambda[["u"]] * q$u
    gv <- .fc_sum(g, iv, nv) + 2 * lambda[["v"]] * q$v
    gb <- if (nf) {
      gbm <- rowsum(g * Zl, ik, reorder = TRUE)
      full <- matrix(0, nk, nf); full[as.integer(rownames(gbm)), ] <- gbm
      as.vector(full + 2 * lambda[["beta"]] * q$beta)
    } else numeric(0)
    c(ga, gm, gu, gv, gb)
  }
  # start: every flow at the class's crude pooled value
  p0 <- numeric(na + nk + nu + nv + nk * nf)
  opt <- stats::optim(p0, function(p) fn_gr(p), function(p) fn_gr(p, TRUE), method = "L-BFGS-B",
                      control = list(maxit = maxit, factr = 1e5))
  q <- unpack(opt$par)
  if (nf) dimnames(q$beta) <- list(ks, colnames(Z))
  structure(list(a = stats::setNames(q$a, lv_a), m = stats::setNames(q$m, ks), beta = q$beta, census = census,
                 u = stats::setNames(q$u, lv_u), lambda = lambda, value = opt$value, convergence = opt$convergence,
                 n_booth = nrow(booths), n_rows = nrow(long), features = if (nf) colnames(Z) else character(0)),
            class = "flow_census_fit")
}

# Sum `v` by integer group `idx` into a length-`n` vector (zero where empty).
.fc_sum <- function(v, idx, n) {
  out <- numeric(n)
  s <- rowsum(v, idx, reorder = TRUE)
  out[as.integer(rownames(s))] <- s[, 1]
  out
}

# Predict booth flows from a fitted model
#
# @param fit A [flow_census_fit()] result.
# @param pairing,k Character vectors (one per row): oriented pairing and
#   excluded class.
# @param Z Feature matrix, one row per prediction row (already standardised
#   with the training centre/scale); ignored for a pooled fit.
# @return Numeric flow to the LEFT candidate, with attribute `fallback`
#   (TRUE where the pairing x class was not in training and `m_k` was used).
# @keywords internal
flow_census_predict <- function(fit, pairing, k, Z = NULL) {
  key <- paste(pairing, k, sep = "~")
  a <- unname(fit$a[key])
  fb <- is.na(a)
  a[fb] <- unname(fit$m[k[fb]])
  a[is.na(a)] <- mean(fit$m)
  eta <- a
  if (isTRUE(fit$census)) {
    stopifnot(!is.null(Z), nrow(Z) == length(k))
    B <- fit$beta[match(k, rownames(fit$beta)), , drop = FALSE]
    B[is.na(B)] <- 0
    eta <- eta + rowSums(Z[, colnames(fit$beta), drop = FALSE] * B)
  }
  out <- stats::plogis(eta)
  attr(out, "fallback") <- fb
  out
}
