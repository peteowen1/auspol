# SENATE ANCHOR IN THE SHARED FLOW TABLES (AUSPOL_ONP_FLOW_SENATE_SHARED; docs/plans/prereg-onp-flow-vic-conditioned-2026-12-01.md,
# amendment 1). The shipped anchor (AUSPOL_ONP_FLOW_SENATE, R/onp_flow_senate.R) moves only each seat's own override
# cells (onp_flow_cal(), inside xgb_flow_conditional_override_for()). A seat with no cell of its own for a key falls
# back, in the simulator, to the shared conditional table, then the superset table, then the pairwise / pooled row
# renormalised over the survivors, and none of those were anchored: in Victoria 2026's 14 Coalition v One Nation seats
# GRN|LNP+ONP, IND|LNP+ONP and OTH|LNP+ONP had no per-seat cell, so the Greens split stayed at 50.8% to the Coalition
# against a Senate rate of 84.6% (coordinator, 1 Dec evening).
#
# "1": the same anchored split (same Senate rate, history pull, gap and conditioning switches) is applied to every key of
# matrix$conditional and matrix$superset where the Coalition and One Nation both survive; and for every such key a seat
# could reach that is in NEITHER table (it would fall to the pairwise / pooled row), the row the simulator would use is
# written into matrix$superset, anchored. The superset table is a fallback to the simulator exactly as the pooled row is
# (same smoothing, same extra noise, counted as a fallback), so only the split moves. Applied once per run where the
# final simulation is called: seat_state_sim() (every harness) and scripts/fit_seats_full.R (published). "0": nothing.

#' Switch for anchoring the shared flow tables
#' @return TRUE when AUSPOL_ONP_FLOW_SENATE_SHARED is "1".
#' @keywords internal
onp_flow_senate_shared_on <- function() {
  m <- Sys.getenv("AUSPOL_ONP_FLOW_SENATE_SHARED", "0")
  if (!m %in% c("0", "1")) stop("AUSPOL_ONP_FLOW_SENATE_SHARED must be \"0\" or \"1\", not '", m, "'", call. = FALSE)
  identical(m, "1")
}

#' Flow-feature rows of elections before the target (the history the per-seat calibration reads)
#' @param target_election Target label.
#' @param feat_f The flow feature file.
#' @keywords internal
onp_flow_hist <- function(target_election, feat_f = out_path("xgb-flows-v1-features.csv")) {
  if (!file.exists(feat_f)) stop("OFS9! ", feat_f, " missing -- the shared-table anchor needs the flow history", call. = FALSE)
  TR <- data.table::fread(feat_f, showProgress = FALSE, select = c("election", "seat", "round", "event_id", "from", "surv", "to", "votes"))
  TR[elections_before(TR$election, target_election)]
}

#' Write the pairwise / pooled fallback row into the superset table for every Coalition-and-One-Nation key in neither table
#'
#' Mirrors the simulator's fallback (src/seat_sim_core.cpp: superset, else the pairwise row when the matrix has a
#' pairwise table and that row has weight, else the pooled row), restricted to the survivors.
#' @param fm Flow matrix (conditional, superset, pairwise, pooled).
#' @param parties The simulator's party classes (colnames of shares).
#' @return `fm` with entries added to `fm$superset`; attribute "added" = how many.
#' @keywords internal
onp_anchor_fill_superset <- function(fm, parties) {
  coal <- intersect(c("LNP", "NAT"), parties)
  added <- 0L
  if (!"ONP" %in% parties || !length(coal)) { attr(fm, "added") <- added; return(fm) }
  ss <- if (is.null(fm$superset)) list() else fm$superset
  cn <- names(fm$conditional)
  use_pw <- !is.null(fm$pairwise) && length(fm$pairwise)
  for (f in setdiff(parties, c("LNP", "NAT", "ONP"))) {
    row <- NULL
    if (use_pw) {
      r <- fm$pairwise[[f]]
      if (!is.null(r) && sum(pmax(0, r[intersect(names(r), parties)])) > 0) row <- r
    }
    if (is.null(row)) row <- fm$pooled[[f]]
    if (is.null(row)) next
    others <- setdiff(parties, f)
    bits <- bitwShiftL(1L, seq_along(others) - 1L)
    for (m in seq_len(2^length(others) - 1L)) {
      S <- others[bitwAnd(m, bits) != 0L]
      if (length(S) < 2L || !"ONP" %in% S || !any(coal %in% S)) next
      key <- paste0(f, "|", paste(sort(S), collapse = "+"))
      if (key %in% cn || !is.null(ss[[key]])) next
      v <- stats::setNames(numeric(length(S)), sort(S))
      k <- intersect(names(row), S)
      v[k] <- pmax(0, row[k])
      if (!(sum(v) > 0)) next
      ss[[key]] <- v
      added <- added + 1L
    }
  }
  fm$superset <- ss
  attr(fm, "added") <- added
  fm
}

#' Anchor the shared conditional and superset tables (AUSPOL_ONP_FLOW_SENATE_SHARED)
#'
#' @param fm Flow matrix.
#' @param target_election Target label.
#' @param parties The simulator's party classes.
#' @param hist Flow-feature rows before the target (default: read them, [onp_flow_hist()]).
#' @return `fm`, anchored; prints OFS2.
#' @keywords internal
onp_anchor_matrix <- function(fm, target_election, parties, hist = NULL) {
  if (is.null(fm)) return(fm)
  if (is.null(hist)) hist <- onp_flow_hist(target_election)
  lg <- utils::capture.output(s <- onp_flow_cal_setup(hist, target_election))
  if (is.null(s) || is.null(s$anchor)) {
    cat(sprintf("OFS2 %s: shared flow tables NOT anchored (no Senate anchor for this target)\n", target_election))
    return(fm)
  }
  rates <- s$rates[s$rates$x %in% c("LNP", "NAT")]
  fm <- onp_anchor_fill_superset(fm, parties)
  n_add <- attr(fm, "added"); attr(fm, "added") <- NULL
  ap <- function(tab) {
    if (is.null(tab) || !length(tab)) return(tab)
    utils::capture.output(o <- onp_flow_cal_apply(list(tab), rates, s$k, target_election, anchor = s$anchor, gap = s$gap,
                                                  gap_mode = s$gap_mode, anchor_cond = s$anchor_cond))
    o[[1]]
  }
  moved <- function(a, b) sum(vapply(names(a), function(k) !isTRUE(all.equal(a[[k]], b[[k]])), logical(1)))
  c0 <- fm$conditional; s0 <- fm$superset
  fm$conditional <- ap(c0); fm$superset <- ap(s0)
  a1 <- s$anchor[s$anchor$x == "LNP"]
  cat(sprintf("OFS2 %s: Senate anchor applied to the shared flow tables: %d of %d conditional cells and %d of %d superset cells moved (%d superset cells written from the pairwise / pooled fallback); Senate %s, e.g. %s\n",
              target_election, moved(c0, fm$conditional), length(c0), moved(s0, fm$superset), length(s0), n_add,
              a1$senate[1], paste(sprintf("%s %.1f%%", a1$from, 100 * a1$r_sen), collapse = ", ")))
  fm
}

#' Apply the shared-table anchor to a simulate_seat_contests() argument list (every harness, via seat_state_sim())
#' @param pair Election label.
#' @param args Argument list.
#' @return Argument list (unchanged when AUSPOL_ONP_FLOW_SENATE_SHARED is not "1").
#' @keywords internal
onp_anchor_args <- function(pair, args) {
  if (!onp_flow_senate_shared_on()) return(args)
  if (!onp_flow_senate_on()) stop("AUSPOL_ONP_FLOW_SENATE_SHARED needs AUSPOL_ONP_FLOW_SENATE=1", call. = FALSE)
  args <- seat_state_named_args(args)
  args$matrix <- onp_anchor_matrix(args$matrix, pair, colnames(as.matrix(args$shares)))
  args
}
