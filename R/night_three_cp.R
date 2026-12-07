# THREE-CANDIDATE COUNTS (30 Nov 2026, 10:40pm; Pete: "wait we ignore entirely????? i thought we'd stopped throwing data
# out like that"). In a seat where the VEC has replaced its two-candidate count with a three-candidate one (Ivanhoe and
# Williamstown from 30 Nov), the count says how the other candidates' votes split between the last three. That split
# moves the seat's own preference cells before the simulation: each of the three gets a pull (a log multiplier on its
# share of every cell in the seat where it survives with another of the three), sized so the cells' implied split of the
# others' votes matches the count, shrunk toward the cells' own split by the sample's size (kappa pseudo-votes).
# Off with NIGHT_TCP_3CP=0. File: NIGHT_TCP_3CP (default tcp-3cp.json beside NIGHT_TCP_SEAT_TOTALS), from check_tcp.py.
#
# SIZED ON THE CASCADE THE SIMULATION RUNS (2 Dec 2026, Ivanhoe; Pete: "Fix the live model for Ivanhoe"). The first
# version sized the pull on the "x|A+B+C" cells alone, weighted by first preferences, in one step. The simulation does
# not read the cells that way: it excludes the others one at a time (in Ivanhoe the independents and minor parties went
# through four- and five-way cells and passed votes to One Nation, whose pile then went 64% Liberal), and it smooths
# every transfer 0.15 toward an even split. So with the count at Labor 0.13 / Greens 0.42 / Liberal 0.45 of the others,
# the simulated last three split them 0.16 / 0.33 / 0.51, and Labor and the Greens sat level (26.2 v 26.4) where the
# count had the Greens 2.7 points ahead. The pull is now solved (fixed-point iteration) so that the seat's own exclusion
# cascade, at its first preferences and with the simulation's smoothing, gives the others' split the count implies.

.night_three_cp_file <- function() {
  f <- Sys.getenv("NIGHT_TCP_3CP")
  if (identical(f, "0")) return(NULL)
  if (!nzchar(f)) { t2 <- Sys.getenv("NIGHT_TCP_SEAT_TOTALS"); if (!nzchar(t2)) return(NULL); f <- file.path(dirname(t2), "tcp-3cp.json") }
  if (!file.exists(f)) return(NULL)
  d <- tryCatch(jsonlite::fromJSON(f, simplifyVector = FALSE), error = function(e) { message("NT3C! ", f, " not read: ", conditionMessage(e)); NULL })
  if (is.null(d) || !length(d$seats)) return(NULL)
  d
}

# NIGHT_3CP_KAPPA, the prior strength in counted votes; an empty or invalid value falls back to 50 rather than NA,
# which would blank every pulled cell (review 1 Dec 2026)
.night_3cp_kappa <- function() {
  k <- suppressWarnings(as.numeric(Sys.getenv("NIGHT_3CP_KAPPA", "50")))
  if (length(k) == 1L && is.finite(k) && k >= 0) k else 50
}

# The others' split among the three S when every other class is excluded, lowest first, from first preferences fp
# (named, percent), each transfer read as the simulation reads it: the seat's cell, else the shared tables, the
# survivors' shares smoothed toward an even split by `smooth` (max(smooth, fallback_smooth) for a shared-table cell).
# A transfer with no cell anywhere splits in proportion to the survivors' votes and is counted in `missing`.
.night_3cp_cascade <- function(fp, cells, S, fm = NULL, smooth = 0, fallback_smooth = 0) {
  v <- fp[is.finite(fp) & fp > 0]
  if (!all(S %in% names(v))) return(NULL)
  start <- v[S]; miss <- 0L; shared <- 0L
  while (length(v) > 3L) {
    oth <- setdiff(names(v), S); lo <- oth[which.min(v[oth])]; surv <- setdiff(names(v), lo)
    key <- paste0(lo, "|", paste(sort(surv), collapse = "+"))
    f <- NULL; sm <- smooth
    for (k in 1:3) {
      src <- if (k == 1L) cells else if (k == 2L) fm$conditional else fm$superset
      w <- if (is.list(src)) src[[key]] else NULL
      if (is.numeric(w) && all(surv %in% names(w)) && sum(w[surv]) > 0) {
        f <- w[surv] / sum(w[surv])
        if (k > 1L) { sm <- max(smooth, fallback_smooth); shared <- shared + 1L }
        break
      }
    }
    if (is.null(f)) { f <- v[surv] / sum(v[surv]); sm <- 0; miss <- miss + 1L }
    f <- (1 - sm) * f + sm / length(surv)
    v <- v[surv] + v[[lo]] * f[surv]
  }
  gain <- pmax(v[S] - start, 0)
  if (!all(is.finite(gain)) || sum(gain) <= 0) return(NULL)
  structure(gain / sum(gain), missing = miss, shared = shared)
}

# Every cell of `cells` in which two or more of S survive and the candidate going out is not one of S, with S's shares
# multiplied by exp(u) and rescaled to the total S held there (the other survivors keep their shares); attribute
# `moved`, the cells changed. A cell excluding one of the three ("ALP|GRN+LNP") is how that candidate's own votes split
# at the end, which the count does not measure: pulling it too (as before 2 Dec 2026) bent Labor's preferences between
# the Greens and the Liberal by the same multipliers.
.night_3cp_pull <- function(cells, S, u) {
  moved <- 0L
  for (nm in names(cells)) {
    # (a same-class key, "LNP|ALP+GRN+LNP", is a second Coalition candidate going out with the first still in: one of
    # the others, so it is pulled)
    ex <- sub("\\|.*$", "", nm); sv <- strsplit(sub("^[^|]*\\|", "", nm), "+", fixed = TRUE)[[1]]
    if (ex %in% S && !ex %in% sv) next
    v <- cells[[nm]]; if (!is.numeric(v) || is.null(names(v))) next
    inS <- intersect(names(v), S); if (length(inS) < 2L) next
    tot <- sum(v[inS]); if (!is.finite(tot) || tot <= 0) next
    v2 <- v[inS] * exp(u[inS]); v[inS] <- v2 / sum(v2) * tot
    cells[[nm]] <- v; moved <- moved + 1L
  }
  attr(cells, "moved") <- moved
  cells
}

#' The VEC's three-candidate count for one seat, in the shape the night JSON publishes (`seats[].vec_3cp`)
#'
#' @param three The parsed three-candidate file (`tcp-3cp.json`: `built_at`, `seats` -> list of `candidate`, `party`,
#'   `fp`, `flow`, `total`), or `NULL`.
#' @param seat Seat name.
#' @param labof Function: class -> the label a reader knows, or `NULL`.
#' @param cov The seat's counted formal first-preference votes, or `NULL` (then `counted_pct_of_seat` is `NULL`).
#' @return `NULL` when the seat has no count; else a list: `kind = "count"`, `built_at`, `votes`, `candidates` (by total,
#'   highest first: `party` class, `label`, `candidate`, `fp`, `flow`, `total`, `share` percent), `third_out`,
#'   `margin_second_third` (points), `counted_pct_of_seat` (percent).
#' @export
night_vec_3cp_json <- function(three, seat, labof = NULL, cov = NULL) {
  rows <- if (is.null(three) || is.null(three$seats)) NULL else three$seats[[seat]]
  if (!length(rows)) return(NULL)
  num <- function(r, k) { x <- suppressWarnings(as.numeric(r[[k]] %||% NA)); if (length(x) == 1L && is.finite(x)) x else NA_real_ }
  tot <- vapply(rows, num, 0, k = "total")
  if (anyNA(tot) || sum(tot) <= 0) return(NULL)
  n <- sum(tot); o <- order(-tot)
  cls <- classify_party(vapply(rows, function(r) as.character(r$party %||% ""), ""))
  cand <- lapply(o, function(i) list(party = cls[i], label = if (is.function(labof)) labof(cls[i]) else NULL,
                                     candidate = rows[[i]]$candidate, fp = num(rows[[i]], "fp"), flow = num(rows[[i]], "flow"),
                                     total = tot[i], share = round(100 * tot[i] / n, 2)))
  sh <- 100 * tot[o] / n
  list(kind = "count", built_at = three$built_at, votes = n, candidates = cand, third_out = cls[o[length(o)]],
       margin_second_third = if (length(o) >= 3L) round(sh[2] - sh[3], 2) else NULL,
       counted_pct_of_seat = if (!is.null(cov) && is.finite(cov) && cov > 0) round(100 * n / cov, 1) else NULL)
}

#' Pull a seat's preference cells toward the VEC's three-candidate count
#'
#' The pull is solved so that the seat's exclusion cascade (every class but the three excluded lowest first from the
#' seat's first preferences, each transfer read from the seat's cells, else `fm`'s shared tables, and smoothed by
#' `smooth` as [simulate_seat_contests()] does) splits the others' votes among the three as the count does, shrunk
#' toward the cascade's own split by `kappa` pseudo-votes.
#' @param ov Per-seat cell list (`st$htv_ov`, or one of the how-to-vote mixes), named by seat.
#' @param shares Seat x class matrix of first preferences (percent).
#' @param three The parsed three-candidate file (`seats` -> list of `party`, `fp`, `flow`, `total`).
#' @param kappa Prior strength in votes: the cascade's own split counts as this many others' votes.
#' @param fm Shared flow tables (`st$fm`: `conditional`, `superset`) for transfers with no seat cell, or `NULL`.
#' @param smooth,fallback_smooth The simulation's smoothing toward an even split (`st$smooth`, `st$fb_smooth`); 0 (the
#'   default) reads the cells unsmoothed.
#' @return `ov` with the seats moved; attribute `three_cp`, one row per seat and party: `model_split` (the cascade's
#'   split before the pull), `count_split`, `used_split` (the target), `realised_split` (the cascade's split after the
#'   pull), `pull`, `cells_moved`, and `cells_shared` / `cells_missing` (cascade steps read from the shared tables, which
#'   the pull cannot reach, or from no table at all).
#' @export
night_three_cp_apply <- function(ov, shares, three, kappa = .night_3cp_kappa(), fm = NULL, smooth = 0, fallback_smooth = 0) {
  if (is.null(ov) || is.null(three) || !length(three$seats)) return(ov)
  if (length(smooth) != 1L || !is.finite(smooth)) smooth <- 0
  if (length(fallback_smooth) != 1L || !is.finite(fallback_smooth)) fallback_smooth <- 0
  det <- list()
  for (s in intersect(names(three$seats), rownames(shares))) {
    rows <- three$seats[[s]]
    cl <- classify_party(vapply(rows, function(r) as.character(r$party %||% ""), ""))
    if (length(unique(cl)) != 3L || is.null(ov[[s]])) next
    fl <- vapply(rows, function(r) as.numeric(r$flow), 0); n <- sum(fl)
    if (!is.finite(n) || n <= 0) next
    S <- sort(cl)
    cells0 <- ov[[s]]; fp <- shares[s, ]
    cas <- function(u) .night_3cp_cascade(fp, .night_3cp_pull(cells0, S, u), S, fm, smooth, fallback_smooth)
    u <- stats::setNames(rep(0, 3), S)
    g <- cas(u)
    if (is.null(g)) { message("NT3C! ", s, ": the three are not all in the seat's first preferences; count not used"); next }
    q <- stats::setNames(fl[match(S, cl)] / n, S)
    qh <- (n * q + kappa * g[S]) / (n + kappa)
    # fixed point: each step moves u by the log gap between the target and what the cascade now gives. Smoothing and the
    # other survivors damp the response, so the gap shrinks every step. A share below what smoothing alone hands a class
    # cannot be reached: the loop then stops at its cap with the gap shown in realised_split.
    gu <- g
    for (it in seq_len(200L)) {
      d <- log(pmax(qh, 1e-6) / pmax(gu[S], 1e-6))
      if (max(abs(d)) < 1e-5) break
      u1 <- pmin(pmax(u + d, -20), 20); u1 <- u1 - mean(u1)
      g1 <- cas(u1); if (is.null(g1)) break
      u <- u1; gu <- g1
    }
    cells <- .night_3cp_pull(cells0, S, u); moved <- attr(cells, "moved"); attr(cells, "moved") <- NULL
    ov[[s]] <- cells
    det[[length(det) + 1]] <- data.table::data.table(seat = s, party = S, sample_others = n, model_split = round(unname(g[S]), 3),
                                                     count_split = round(unname(q), 3), used_split = round(unname(qh), 3),
                                                     realised_split = round(unname(gu[S]), 3), pull = round(unname(u), 3),
                                                     cells_moved = moved, cells_shared = attr(gu, "shared"), cells_missing = attr(gu, "missing"))
  }
  attr(ov, "three_cp") <- if (length(det)) data.table::rbindlist(det) else NULL
  ov
}

# The last three standing in a seat and their shares, by the same reading of the cells as .night_3cp_cascade(): the lowest
# candidate goes out and its votes split by the seat's cell, else the shared tables, else in proportion. `fp` named percent.
# NULL with fewer than three candidates. Used to tell which seats end Labor, Greens, Liberal (the three-way flow's scope)
# and whether a third candidate is within reach of the commission's counted pair (NIGHT_PAIR_REACH).
.night_last_three <- function(fp, cells, fm = NULL, n = 3L) {
  v <- fp[is.finite(fp) & fp > 0]
  if (length(v) < n || is.null(names(v)) || anyDuplicated(names(v))) return(NULL)
  while (length(v) > n) {
    lo <- names(v)[which.min(v)]; surv <- setdiff(names(v), lo)
    key <- paste0(lo, "|", paste(sort(surv), collapse = "+")); f <- NULL
    for (k in 1:3) {
      src <- if (k == 1L) cells else if (k == 2L) fm$conditional else fm$superset
      w <- if (is.list(src)) src[[key]] else NULL
      if (is.numeric(w) && all(surv %in% names(w)) && sum(w[surv]) > 0) { f <- w[surv] / sum(w[surv]); break }
    }
    if (is.null(f)) f <- v[surv] / sum(v[surv])
    v <- v[surv] + v[[lo]] * f[surv]
  }
  v
}
