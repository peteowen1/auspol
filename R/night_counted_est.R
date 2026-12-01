# Our estimate of the two- and three-candidate count ON THE VOTES COUNTED SO FAR (ITG for Pete, 1 Dec 2026: "like the
# ABC's Preference estimate box"). The counted first preferences of each party class are run through an exclusion
# cascade using the seat's own flow cells (st$htv_ov[[seat]], then the shared table, then the superset table, the same
# order the night code reads them), lowest class excluded first, until two remain. An ESTIMATE, not a count: it uses the
# model's flows, and none of the night's pooling of the counted two-candidate results (that reaches only the simulated
# final, which also covers the votes still to come).

.nce_cell <- function(ov, fm, excl, surv) {
  key <- paste0(excl, "|", paste(sort(surv), collapse = "+"))
  for (src in list(ov, fm$conditional, fm$superset)) {
    v <- if (is.list(src)) src[[key]] else NULL
    if (is.numeric(v) && all(surv %in% names(v)) && sum(v[surv]) > 0) return(list(f = v[surv] / sum(v[surv]), from_table = TRUE))
  }
  # no cell anywhere: the simulator's own fallback (src/seat_sim_core.cpp), the excluded class's pairwise row as weights
  # over the survivors, else its pooled row. Before 2 Dec 2026 this split the votes in proportion to the survivors' own
  # votes, which gave the Greens in Evelyn almost none of Labor's (16.9 at the last three).
  for (row in list(fm$pairwise[[excl]], fm$pooled[[excl]])) {
    if (is.numeric(row) && !is.null(names(row))) {
      w <- stats::setNames(pmax(0, row[surv]), surv); w[is.na(w)] <- 0
      if (sum(w) > 0) return(list(f = w / sum(w), from_table = FALSE))
    }
  }
  list(f = NULL, from_table = FALSE)
}

#' Our estimate of the final two and three on the votes counted so far
#'
#' @param votes Named numeric vector: counted first-preference votes by party class in one seat.
#' @param ov The seat's flow cells (`st$htv_ov[[seat]]`), a named list of share vectors keyed `"EXCL|A+B+..."`.
#' @param fm The shared flow tables (`st$fm`, with `conditional` and `superset`).
#' @return A list: `three` (the last three with their estimated votes and shares), `third_out` (the class excluded
#'   third from last), `two` (the last two), `votes_covered`, and `cells_missing` (exclusions where no flow cell existed:
#'   the votes then follow the excluded class's pairwise or pooled row in `fm`, as in the simulation, else are split in
#'   proportion to the survivors' votes). `NULL` when fewer than two classes have votes.
#' @export
night_counted_est <- function(votes, ov, fm) {
  v <- votes[is.finite(votes) & votes > 0]
  if (length(v) < 2L || anyDuplicated(names(v))) return(NULL)
  tot <- sum(v); three <- NULL; third_out <- NULL; miss <- 0L
  while (length(v) > 2L) {
    if (length(v) == 3L) three <- v
    lo <- names(v)[which.min(v)]; surv <- setdiff(names(v), lo)
    cell <- .nce_cell(ov, fm, lo, surv)
    if (!cell$from_table) miss <- miss + 1L
    f <- if (!is.null(cell$f)) cell$f else v[surv] / sum(v[surv])
    if (length(v) == 3L) third_out <- lo
    v <- v[surv] + v[[lo]] * f[surv]
  }
  sh <- function(x) lapply(names(x), function(p) list(party = p, votes = round(x[[p]]), share = round(100 * x[[p]] / sum(x), 2)))
  list(three = if (is.null(three)) NULL else sh(three[order(-three)]), third_out = third_out,
       two = sh(v[order(-v)]), votes_covered = round(tot), cells_missing = miss)
}
