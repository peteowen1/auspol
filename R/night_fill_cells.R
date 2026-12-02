# MISSING MULTI-SURVIVOR FLOW CELLS (2 Dec 2026; Pete, AskUserQuestion ~9am: "fix the missing flow"). No seat in the
# Victorian night state has the cell for Labor going out while the Greens, the Coalition and One Nation are all still in
# ("ALP|GRN+LNP+ONP"), in its own cells or in the shared tables. The simulator then falls back to Labor's statewide
# pairwise row used as weights (Greens 77.9, Coalition 32.0, One Nation 26.1: 57 / 24 / 19), while the seat's own two-way
# cells say Labor's voters put the Greens over the Coalition 74.5 / 25.5 and the Coalition over One Nation 83 / 17. In
# Evelyn that handed One Nation about 14 points too much of Labor's vote, and the Greens never passed One Nation in any
# draw although the commission chose Greens v Liberal as its pair after counting began.
#
# A cell with three or more survivors that a seat would otherwise take from that fallback is now built from the SAME
# seat's two-way cells for the same excluded class (seat cell, else the shared conditional table, else the superset
# table): Luce's choice rule, each survivor's weight fitted to the log-odds of every two-way cell among the survivors.
# Checked on every historic exclusion with 3+ survivors in output/xgb-flows-v1-features.csv (1,293 events, each built
# leaving its own election out): vote-weighted mean absolute error 8.77 points against 8.62 for the pairwise-row
# fallback overall, 8.76 against 10.71 where Labor was the excluded class (36,834 votes; no historic event has Labor out
# with the Greens and One Nation both in). Overall a tie; the gain is that the cell carries the seat's own how-to-vote
# reading. A survivor set the two-way cells do not connect keeps the old fallback. NIGHT_FILL_CELLS=0 turns it off.

.night_fill_on <- function() !identical(Sys.getenv("NIGHT_FILL_CELLS"), "0")

# a two-way cell f|a+b as a's share of a+b, from the seat's cells, then the shared tables; NA when none
.night_pair_share <- function(cells, fm, f, a, b) {
  key <- paste0(f, "|", paste(sort(c(a, b)), collapse = "+"))
  for (src in list(cells, fm$conditional, fm$superset)) {
    v <- if (is.list(src)) src[[key]] else NULL
    if (is.numeric(v) && all(c(a, b) %in% names(v)) && (v[[a]] + v[[b]]) > 0) return(v[[a]] / (v[[a]] + v[[b]]))
  }
  NA_real_
}

# Luce weights over survivors S from the excluded class f's two-way cells: least squares on the pairs' log-odds, weights
# summing to one; NULL when the pairs present do not connect every survivor
.night_luce_cell <- function(cells, fm, f, S) {
  pr <- utils::combn(S, 2L); rows <- list()
  for (j in seq_len(ncol(pr))) {
    p <- .night_pair_share(cells, fm, f, pr[1, j], pr[2, j])
    if (is.finite(p)) { p <- min(max(p, 1e-4), 1 - 1e-4); rows[[length(rows) + 1L]] <- c(j = j, y = stats::qlogis(p)) }
  }
  if (!length(rows)) return(NULL)
  R <- do.call(rbind, rows); m <- length(S)
  X <- matrix(0, nrow(R), m)
  for (i in seq_len(nrow(R))) { j <- R[i, "j"]; X[i, match(pr[1, j], S)] <- 1; X[i, match(pr[2, j], S)] <- -1 }
  # connected: the pair graph spans every survivor (rank m - 1)
  if (qr(X)$rank < m - 1L) return(NULL)
  X1 <- rbind(X, rep(1, m)); y1 <- c(R[, "y"], 0)
  w <- tryCatch(qr.solve(X1, y1), error = function(e) NULL)
  if (is.null(w) || !all(is.finite(w))) return(NULL)
  e <- exp(w - max(w)); stats::setNames(100 * e / sum(e), S)
}

#' Build a seat's missing multi-survivor flow cells from its own two-way cells
#'
#' For each seat and each key "F|A+B+..." (three or more survivors, every class standing in the seat) that is in neither
#' the seat's cells nor the shared conditional or superset table, so that the simulator would take the excluded class's
#' pairwise or pooled row, a cell is written from F's two-way cells by Luce's choice rule. Keys the two-way cells cannot
#' connect are left to the old fallback.
#' @param ov Per-seat cell list (`st$htv_ov`), named by seat.
#' @param shares Seat x class matrix of first preferences (percent): the classes standing in each seat.
#' @param fm Shared flow tables (`st$fm`).
#' @return `ov` with cells added; attribute `filled` (named integer: cells added per seat).
#' @export
night_fill_cells <- function(ov, shares, fm) {
  if (is.null(ov)) return(ov)
  at <- attributes(ov); added <- stats::setNames(integer(0), character(0))
  for (s in intersect(names(ov), rownames(shares))) {
    cells <- ov[[s]]; if (is.null(cells)) next
    cl <- colnames(shares)[is.finite(shares[s, ]) & shares[s, ] > 0]
    if (length(cl) < 4L) next
    n0 <- length(cells)
    for (f in cl) {
      others <- setdiff(cl, f); k <- length(others)
      for (m in 3:k) {
        cmb <- utils::combn(others, m)
        for (j in seq_len(ncol(cmb))) {
          S <- sort(cmb[, j]); key <- paste0(f, "|", paste(S, collapse = "+"))
          if (!is.null(cells[[key]]) || !is.null(fm$conditional[[key]]) || !is.null(fm$superset[[key]])) next
          v <- .night_luce_cell(cells, fm, f, S)
          if (!is.null(v)) cells[[key]] <- v
        }
      }
    }
    if (length(cells) > n0) { ov[[s]] <- cells; added[s] <- length(cells) - n0 }
  }
  for (a in setdiff(names(at), "names")) attr(ov, a) <- at[[a]]
  attr(ov, "filled") <- added
  ov
}
