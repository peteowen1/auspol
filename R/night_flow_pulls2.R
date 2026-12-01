# PARTY PULLS, VERSION 2 (30 Nov 2026; switch NIGHT_FLOW_SHIFT=pulls2, OFF unless set). Same model as
# night_flow_pulls_est() (R/night_flow_shift.R): the share of class X's preferences reaching survivor k is proportional to
#   h_k(X, S) * exp(p_k + q_{k@X})
# and then, for every pair A < B (sorted) that both survive in the cell, A's share of what A and B hold together moves
# by d_AB on the logit scale (the other survivors' total kept). Three changes from version 1:
#  1. The pair departure d reaches EVERY cell where both members survive, not only the final two. Version 1 left a
#     Labor-v-Greens departure out of the three-candidate stage that decides seats like Williamstown.
#  2. Prior scales come from past elections, not by hand (C:/night28/pulls2-prior/prior_scales.R, from the time-forward
#     shift files of scripts/flow_shift_history.R; 31 elections, 147 election x pair shifts, 30,006 events):
#     - pulls p: one scale per party, iid, 0.193 (maximum marginal likelihood of shift_AB = u_A - u_B + d_AB with one
#       common departure scale; 90% 0.15 to 0.20 in the per-pair version). Every party's pull is free (Labor's too),
#       so only differences matter and the prior is symmetric; `p_rel` reports them against Labor.
#     - pair departures d: per-pair maximum likelihood, shrunk on the log scale toward the common 0.126 by precision
#       (w = t2 / (t2 + se^2), t2 by DerSimonian-Laird). The Labor pairs are not separable from the pulls in the past
#       data (their own estimates run 0 to 74), so they sit at the common value; the rest keep most of their own.
#     - class departures q: between-group spread of (event deviation by excluded class) minus the election-pair shift,
#       0.266 for q_AX - q_BX over 535 election x pair x class groups, so 0.266 / sqrt(2) = 0.188 per party and class.
#     Priors are Student t, 3 df (heavy tails: Coalition v One Nation moved 1.35 on 28 Nov, four times its spread).
#  3. The VEC's three-candidate counts (R/night_three_cp.R file) are observations too: the others' votes split among
#     the last three, a multinomial weighted by an effective count that adds the same seat-to-seat spread the
#     two-candidate rows get (so 1,700 sampled votes count like one more seat, not like 30 of them).
# The fit returns the posterior mode and a Laplace covariance (numerical Hessian of the negative log posterior).

.NFP2_SCALE <- list(p = 0.193, q = 0.188, d_other = 0.126,
                    d = c("ALP|GRN" = 0.123, "ALP|LNP" = 0.115, "ALP|ONP" = 0.121, "GRN|LNP" = 0.160, "GRN|ONP" = 0.210, "LNP|ONP" = 0.206))

# Move one cell (named shares over its survivors) from class X by pulls, class departures and pair departures.
# th: list(p = named pulls, q = named "k@X", d = named "A|B" with A < B). The pairs are taken in sorted key order.
.nfp2_move <- function(v, X, th) {
  tot <- sum(v); if (!is.finite(tot) || tot <= 0) return(v)
  k <- names(v)
  pk <- th$p[k]; pk[is.na(pk)] <- 0
  qk <- th$q[paste(k, X, sep = "@")]; qk[is.na(qk)] <- 0
  v2 <- v * exp(pk + qk); v2 <- v2 / sum(v2) * tot
  if (length(k) >= 2L && length(th$d)) {
    sk <- sort(k)
    for (i in seq_len(length(sk) - 1L)) for (j in (i + 1L):length(sk)) {
      key <- paste(sk[i], sk[j], sep = "|"); dd <- th$d[key]
      if (is.na(dd) || dd == 0) next
      t2 <- v2[[sk[i]]] + v2[[sk[j]]]; if (!is.finite(t2) || t2 <= 0) next
      sa <- min(max(v2[[sk[i]]] / t2, 1e-6), 1 - 1e-6); na <- stats::plogis(stats::qlogis(sa) + dd)
      v2[[sk[i]]] <- na * t2; v2[[sk[j]]] <- (1 - na) * t2
    }
  }
  v2
}

#' Party pulls with data-based priors and three-candidate counts (version 2)
#'
#' @param obs [night_tcp_obs()] output (`seat`, `a`, `b`, `flow`, `flow_se`, `fp_a`, `fp_b`, optional `booths`); may
#'   be `NULL` or empty when `three` is given.
#' @param shares Seat x class matrix of first preferences (percent).
#' @param cell Function `(seat, class, survivors)` returning the pre-election shares of that class's preferences over
#'   the survivors (named numeric, any scale), or `NULL`.
#' @param three Parsed three-candidate file (`seats` -> list of `party`, `fp`, `flow`, `total`), or `NULL`.
#' @param spread,early As in [night_flow_shift_est()].
#' @param scale_p,scale_q Prior scales (logit) for pulls and class departures; defaults from past elections (header).
#' @param scale_d Named pair-departure scales by key `"A|B"` (sorted).
#' @param scale_d_other Departure scale for a pair not listed in `scale_d`.
#' @param hessian `TRUE`: also the Laplace covariance (`cov`); `FALSE` skips it (leave-one-out fits).
#' @return list(`par` named mode, `p`, `p_rel` (against Labor), `q` named `"k@X"`, `d` named by pair, `cov` (or
#'   `NULL`), `n2` two-candidate rows, `n3` three-candidate rows, `conv`, `scales`), or `NULL` with nothing to fit.
#' @export
night_flow_pulls2_est <- function(obs, shares, cell, three = NULL, spread = 1.5, early = 0,
                                  scale_p = .NFP2_SCALE$p, scale_q = .NFP2_SCALE$q, scale_d = .NFP2_SCALE$d,
                                  scale_d_other = .NFP2_SCALE$d_other, hessian = TRUE) {
  cls <- colnames(shares); r2 <- list(); r3 <- list()
  if (!is.null(obs) && nrow(obs)) for (i in seq_len(nrow(obs))) {
    s <- obs$seat[i]; if (!s %in% rownames(shares)) next
    A <- obs$a[i]; B <- obs$b[i]; oth <- setdiff(cls, c(A, B)); w <- shares[s, oth]; w[!is.finite(w)] <- 0
    h <- vapply(oth, function(o) { v <- cell(s, o, c(A, B)); if (is.null(v) || !all(c(A, B) %in% names(v)) || (v[[A]] + v[[B]]) <= 0) NA_real_ else v[[A]] / (v[[A]] + v[[B]]) }, 0)
    ok <- w > 0 & is.finite(h); if (!any(ok) || sum(w[ok]) <= 0) next
    rest <- max(0.005, (100 - obs$fp_a[i] - obs$fp_b[i]) / 100)
    nb <- if ("booths" %in% names(obs) && is.finite(obs$booths[i]) && obs$booths[i] > 0) obs$booths[i] else Inf
    sd <- sqrt(obs$flow_se[i]^2 + (spread / 100 / rest)^2 + (early / 100 / rest / sqrt(nb))^2)
    if (!is.finite(obs$flow[i]) || !is.finite(sd) || sd <= 0) next
    r2[[length(r2) + 1L]] <- list(A = A, B = B, X = oth[ok], w = w[ok] / sum(w[ok]), lh = stats::qlogis(pmin(pmax(h[ok], 0.005), 0.995)),
                                  y = obs$flow[i], sd = sd)
  }
  if (!is.null(three) && length(three$seats)) for (s in intersect(names(three$seats), rownames(shares))) {
    rows <- three$seats[[s]]
    cl <- classify_party(vapply(rows, function(r) as.character(if (is.null(r$party)) "" else r$party), ""))
    if (length(unique(cl)) != 3L) next
    fl <- vapply(rows, function(r) as.numeric(r$flow), 0); tt <- vapply(rows, function(r) as.numeric(r$total), 0)
    n <- sum(fl); if (!is.finite(n) || n <= 0) next
    S <- sort(cl); y <- stats::setNames(fl[match(S, cl)] / n, S)
    oth <- setdiff(cls[is.finite(shares[s, ]) & shares[s, ] > 0], S)
    cells <- list(); w <- numeric()
    for (x in oth) { v <- cell(s, x, S); if (is.numeric(v) && all(S %in% names(v)) && sum(v[S]) > 0) { cells[[x]] <- v[S] / sum(v[S]); w[x] <- shares[s, x] } }
    if (!length(cells)) next
    rest <- max(0.005, if (is.finite(sum(tt)) && sum(tt) > 0) n / sum(tt) else 0.2)
    s2 <- (spread / 100 / rest)^2; yv <- y * (1 - y)
    neff <- mean(yv / (yv / n + s2))
    r3[[length(r3) + 1L]] <- list(seat = s, S = S, y = y, cells = cells, w = w / sum(w), neff = neff, n = n)
  }
  if (!length(r2) && !length(r3)) return(NULL)
  parties <- sort(unique(c(unlist(lapply(r2, function(r) c(r$A, r$B))), unlist(lapply(r3, function(r) r$S)))))
  qkeys <- unique(c(unlist(lapply(r2, function(r) c(paste(r$A, r$X, sep = "@"), paste(r$B, r$X, sep = "@")))),
                    unlist(lapply(r3, function(r) as.vector(outer(r$S, names(r$cells), paste, sep = "@"))))))
  pairs_of <- function(S) { S <- sort(S); out <- character(); for (i in seq_along(S)) for (j in seq_along(S)) if (i < j) out <- c(out, paste(S[i], S[j], sep = "|")); out }
  dkeys <- unique(c(vapply(r2, function(r) paste(sort(c(r$A, r$B)), collapse = "|"), ""), unlist(lapply(r3, function(r) pairs_of(r$S)))))
  np <- length(parties); nq <- length(qkeys); nd <- length(dkeys)
  sdv <- vapply(dkeys, function(k) if (k %in% names(scale_d)) scale_d[[k]] else scale_d_other, 0)
  t3 <- function(z, s) -2 * log1p((z / s)^2 / 3)
  pn <- c(paste0("p:", parties), paste0("q:", qkeys), paste0("d:", dkeys))
  unpack <- function(th) list(p = stats::setNames(th[seq_len(np)], parties), q = stats::setNames(th[np + seq_len(nq)], qkeys),
                              d = stats::setNames(th[np + nq + seq_len(nd)], dkeys))
  # two-candidate rows, vectorised: one entry per (row, class)
  if (length(r2)) {
    ri <- rep(seq_along(r2), vapply(r2, function(r) length(r$X), 0L))
    lh <- unlist(lapply(r2, `[[`, "lh")); ww <- unlist(lapply(r2, `[[`, "w"))
    Av <- vapply(r2, `[[`, "", "A")[ri]; Bv <- vapply(r2, `[[`, "", "B")[ri]; Xv <- unlist(lapply(r2, `[[`, "X"))
    iA <- match(Av, parties); iB <- match(Bv, parties)
    qA <- np + match(paste(Av, Xv, sep = "@"), qkeys); qB <- np + match(paste(Bv, Xv, sep = "@"), qkeys)
    id <- np + nq + match(ifelse(Av < Bv, paste(Av, Bv, sep = "|"), paste(Bv, Av, sep = "|")), dkeys); sg <- ifelse(Av < Bv, 1, -1)
    y2 <- vapply(r2, `[[`, 0, "y"); sd2 <- vapply(r2, `[[`, 0, "sd")
  }
  nll <- function(th) {
    v <- 0
    if (length(r2)) {
      z <- lh + th[iA] - th[iB] + th[qA] - th[qB] + sg * th[id]
      pred <- as.vector(tapply(ww * stats::plogis(z), ri, sum))
      v <- v + 0.5 * sum(((y2 - pred) / sd2)^2)
    }
    if (length(r3)) { u <- unpack(th)
      for (r in r3) {
        pr <- stats::setNames(rep(0, 3), r$S)
        for (x in names(r$cells)) pr <- pr + r$w[[x]] * .nfp2_move(r$cells[[x]], x, u)[r$S]
        v <- v - r$neff * sum(r$y * log(pmax(pr, 1e-9) / pmax(r$y, 1e-9)))
      }
    }
    v - sum(t3(th[seq_len(np)], scale_p)) - sum(t3(th[np + seq_len(nq)], scale_q)) - sum(t3(th[np + nq + seq_len(nd)], sdv))
  }
  fit <- stats::optim(rep(0, np + nq + nd), nll, method = "BFGS", control = list(maxit = 1000, reltol = 1e-10))
  par <- stats::setNames(fit$par, pn); u <- unpack(fit$par)
  cv <- NULL
  if (isTRUE(hessian)) {
    H <- tryCatch(stats::optimHess(fit$par, nll), error = function(e) NULL)
    if (!is.null(H)) {
      H <- (H + t(H)) / 2; eg <- eigen(H, symmetric = TRUE)
      if (min(eg$values) <= 1e-8) message(sprintf("NFS3! pulls2 Hessian not positive definite (smallest eigenvalue %.2g): floored at 1e-6", min(eg$values)))
      ev <- pmax(eg$values, 1e-6); cv <- eg$vectors %*% diag(1 / ev, length(ev)) %*% t(eg$vectors); dimnames(cv) <- list(pn, pn)
    } else message("NFS3! pulls2 Hessian failed: no covariance")
  }
  p_rel <- if ("ALP" %in% parties) u$p - u$p[["ALP"]] else u$p - u$p[[1]]
  list(par = par, p = u$p, p_rel = p_rel, q = u$q, d = u$d, cov = cv, n2 = length(r2), n3 = length(r3),
       three_seats = vapply(r3, `[[`, "", "seat"), conv = fit$convergence, value = fit$value,
       scales = list(p = scale_p, q = scale_q, d = sdv))
}

#' Draw parameter vectors from the Laplace approximation of a [night_flow_pulls2_est()] fit
#' @param fit [night_flow_pulls2_est()] output with `cov`.
#' @param n Number of draws.
#' @return Matrix, one draw per row, columns named as `fit$par`.
#' @export
night_flow_pulls2_draws <- function(fit, n) {
  if (is.null(fit$cov)) stop("NFS3! the fit has no covariance (hessian = FALSE?)", call. = FALSE)
  L <- chol(fit$cov + diag(1e-10, nrow(fit$cov)))
  z <- matrix(stats::rnorm(n * length(fit$par)), n)
  sweep(z %*% L, 2, fit$par, `+`)
}

#' Apply version-2 party pulls to a flow table
#'
#' Every cell `X|S`: each survivor's share times exp(pull + class departure), renormalised to the cell's old total;
#' then, for every pair A < B both in S, A's share of what A and B hold moves by the pair's departure (logit), the
#' others' total kept. Unlike [night_flow_pulls_apply()] the pair departure reaches cells with three or more survivors.
#' @param cells As in [night_flow_shift_apply()].
#' @param fit [night_flow_pulls2_est()] output.
#' @param draw `NULL` (the posterior mode) or one parameter vector named as `fit$par` (e.g. a row of
#'   [night_flow_pulls2_draws()]).
#' @return `cells`, moved; attribute `moved`.
#' @export
night_flow_pulls2_apply <- function(cells, fit, draw = NULL) {
  if (is.null(cells) || !length(cells) || is.null(fit)) return(cells)
  th <- if (is.null(draw)) fit$par else draw
  if (is.null(names(th)) || !identical(names(th), names(fit$par))) stop("NFS3! draw must be named exactly as fit$par", call. = FALSE)
  grab <- function(pre) { i <- startsWith(names(th), pre); stats::setNames(th[i], substring(names(th)[i], nchar(pre) + 1L)) }
  u <- list(p = grab("p:"), q = grab("q:"), d = grab("d:"))
  moved <- 0L
  for (nm in names(cells)) {
    v <- cells[[nm]]; if (!is.numeric(v) || is.null(names(v)) || length(v) < 2L) next
    X <- sub("[|].*$", "", nm)
    v2 <- .nfp2_move(v, X, u)
    if (!isTRUE(all.equal(v2, v, tolerance = 1e-12))) { cells[[nm]] <- v2; moved <- moved + 1L }
  }
  attr(cells, "moved") <- moved
  cells
}
