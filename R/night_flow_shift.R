# Preference flows on election night as BASELINE + ONE SHIFT PER PAIR (docs/plans/flows-baseline-shift-2026-11-30.md;
# Pete's calls 30 Nov 2026). Switch: `flow_shift` in night_run_update() / --flow-shift=on, OFF by default.
#
# Before 30 Nov the night model learned preference flows from the count only between the final two (night_apply_tcp,
# night_flow_pool). The exclusions BEFORE the final two, which decide who reaches it, kept the pre-election flows. On
# 28 Nov the Coalition-versus-One-Nation flow ran about 1.35 on the logit scale above history, four times the usual
# year-to-year spread, and the model kept One Nation in final twos it did not reach (Kororoit 59%) until the flow was
# changed by hand on 30 Nov. This estimates that shift from the counted seats and applies it to EVERY exclusion where
# the pair both survive, before the simulation runs.
#
# The shift for pair a v b (logit scale, positive = toward a): each counted seat says the share of everyone else's votes
# that reached a is  sum_o w_o expit(logit(h_o) + d) / sum_o w_o,  h_o the pre-election flow of class o to a over b in
# that seat, w_o its first-preference share. Prior: Student t, 3 df (heavy tails: a shift several times the usual is
# reachable within a few seats), centre `prior$centre` (carried from earlier elections), scale `prior$scale` (spread of
# past shifts, scripts/flow_shift_history.R). Per-seat error: the seat's own flow_se, plus `spread` points of seat-to-
# seat variation (as a share of the others' vote), plus `early` points / sqrt(booths) while few booths are in.
# Posterior on a grid. Replayed on vic2026 (scripts/night_side/what_swung/shift_replay.py) it reached +1.31 by 7:31pm on
# 28 Nov; the final count says +1.32 to +1.35.
#
# Applying: a cell X|S with both a and b among the survivors S keeps the part a and b get together, and moves its split
# between them by the pair's shift (logit). Pairs are applied one at a time in a fixed order; with three or more of the
# four main parties surviving, each pair's split is moved within the part those two hold, which keeps every cell summing
# to its old total. (Party-level "pulls", which would make the moves consistent across pairs, are the next step; see the
# plan.)

.NFS_TAU <- c("ALP|LNP" = 0.21, "ALP|GRN" = 0.27, "GRN|LNP" = 0.27, "ALP|ONP" = 0.28, "LNP|ONP" = 0.33, "GRN|ONP" = 0.43)

#' Shift per preference pair from the counted two-candidate seats
#'
#' @param obs [night_tcp_obs()] output: one row per counted seat with `seat`, `a`, `b`, `flow` (share of the votes for
#'   neither reaching `a`), `flow_se`, `fp_a`, `fp_b` (percent).
#' @param shares Seat x class matrix of first preferences (percent).
#' @param base Function `(seat, o, a, b)` returning the pre-election share (0-1) of class `o`'s preferences reaching `a`
#'   over `b` in that seat, or `NA`.
#' @param prior Named list by pair key (`"a|b"`, sorted) of `list(centre, scale)`; missing pairs use centre 0 and the
#'   built-in scale (0.31 for an unlisted pair).
#' @param spread Seat-to-seat spread, points of the two-candidate share (1.5).
#' @param early Extra points while few booths are in, divided by sqrt(`obs$booths`) when that column exists (0).
#' @return data.table, one row per pair with at least one counted seat: `pair`, `a`, `b`, `seats`, `shift` (posterior
#'   mean, toward `a` = the first name in `pair`), `lo90`, `hi90`, `prior_centre`, `prior_scale`.
#' @export
night_flow_shift_est <- function(obs, shares, base, prior = list(), spread = 1.5, early = 0) {
  if (is.null(obs) || !nrow(obs)) return(data.table::data.table())
  grid <- seq(-3, 3, by = 0.01); lg <- stats::qlogis; ex <- stats::plogis
  key <- ifelse(obs$a < obs$b, paste(obs$a, obs$b, sep = "|"), paste(obs$b, obs$a, sep = "|"))
  out <- list()
  for (k in unique(key)) {
    ab <- strsplit(k, "|", fixed = TRUE)[[1]]; A <- ab[1]; B <- ab[2]
    pr <- prior[[k]]; ctr <- if (is.null(pr$centre)) 0 else pr$centre
    sc <- if (is.null(pr$scale)) (if (is.na(.NFS_TAU[k])) 0.31 else unname(.NFS_TAU[k])) else pr$scale
    lp <- -2 * log1p(((grid - ctr) / sc)^2 / 3)
    rows <- which(key == k); n_used <- 0L
    for (i in rows) {
      s <- obs$seat[i]; if (!s %in% rownames(shares)) next
      oth <- setdiff(colnames(shares), c(A, B)); w <- shares[s, oth]; w[!is.finite(w)] <- 0
      h <- vapply(oth, function(o) { v <- base(s, o, A, B); if (is.null(v) || length(v) != 1L) NA_real_ else v }, 0)
      ok <- w > 0 & is.finite(h); if (!any(ok) || sum(w[ok]) <= 0) next
      h <- pmin(pmax(h[ok], 0.005), 0.995); w <- w[ok] / sum(w[ok])
      y <- if (identical(obs$a[i], A)) obs$flow[i] else 1 - obs$flow[i]           # flow toward A
      rest <- max(0.005, (100 - obs$fp_a[i] - obs$fp_b[i]) / 100)
      nb <- if ("booths" %in% names(obs) && is.finite(obs$booths[i]) && obs$booths[i] > 0) obs$booths[i] else Inf
      sd <- sqrt(obs$flow_se[i]^2 + (spread / 100 / rest)^2 + (early / 100 / rest / sqrt(nb))^2)
      if (!is.finite(y) || !is.finite(sd) || sd <= 0) next
      pred <- vapply(grid, function(d) sum(w * ex(lg(h) + d)), 0)
      lp <- lp - 0.5 * ((y - pred) / sd)^2; n_used <- n_used + 1L
    }
    if (!n_used) next
    p <- exp(lp - max(lp)); p <- p / sum(p); cp <- cumsum(p)
    out[[k]] <- data.table::data.table(pair = k, a = A, b = B, seats = n_used, shift = sum(grid * p),
                                       lo90 = grid[which(cp >= 0.05)[1]], hi90 = grid[which(cp >= 0.95)[1]],
                                       prior_centre = ctr, prior_scale = sc)
  }
  data.table::rbindlist(out)
}

#' Apply per-pair shifts to a flow table: every cell where both members of a pair survive
#'
#' @param cells A named list of named numeric vectors in `matrix$conditional`'s shape (`"FROM|A+B+C"` -> shares over the
#'   survivors, any scale): one seat's conditional override, or the shared `fm$conditional`.
#' @param est [night_flow_shift_est()] output.
#' @param min_seats Pairs measured on fewer counted seats are left alone (1: any).
#' @return `cells`, moved; attribute `moved` = number of cells changed.
#' @export
night_flow_shift_apply <- function(cells, est, min_seats = 1L) {
  if (is.null(cells) || !length(cells) || is.null(est) || !nrow(est)) return(cells)
  est <- est[est$seats >= min_seats & is.finite(est$shift)]
  if (!nrow(est)) return(cells)
  lg <- stats::qlogis; ex <- stats::plogis; moved <- 0L
  for (nm in names(cells)) {
    v <- cells[[nm]]; if (!is.numeric(v) || is.null(names(v))) next
    ch <- FALSE
    for (r in seq_len(nrow(est))) {
      A <- est$a[r]; B <- est$b[r]
      if (!all(c(A, B) %in% names(v))) next
      t <- v[[A]] + v[[B]]; if (!is.finite(t) || t <= 0) next
      sa <- min(max(v[[A]] / t, 1e-4), 1 - 1e-4)
      na <- ex(lg(sa) + est$shift[r])
      v[[A]] <- na * t; v[[B]] <- (1 - na) * t; ch <- TRUE
    }
    if (ch) { cells[[nm]] <- v; moved <- moved + 1L }
  }
  attr(cells, "moved") <- moved
  cells
}
