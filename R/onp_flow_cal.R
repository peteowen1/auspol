# ONE NATION PAIRWISE FLOW CALIBRATION (AUSPOL_ONP_FLOW_CAL, SHIPPED "1" at k = 20 on 2026-11-27; "0" = trees unchanged).
# docs/plans/prereg-onp-flow-calibration-2026-11-26.md
#
# The per-seat flow trees lean toward One Nation in every key that includes it: live vic2026, the other candidates'
# votes in One Nation v Coalition seats end 48% with the Coalition against 66.5% in sa2026's real counts. The trees
# have few One Nation rows per exact key and read a big One Nation primary as a reason to send it more.
#
# For every key whose survivors include ONP and a party X in {ALP, LNP, NAT}, excluded class f not X or ONP, the tree's
# split X : ONP moves toward the measured history rate for (f, X), pooled over every earlier survivor set where both
# were alive:  r_new = r_tree + w (r_hist - r_tree),  w = E / (E + k),  E = elections with such exclusions.
# Applied as an odds multiplier on X; X and ONP are rescaled to their original total, other survivors unchanged.

#' Measured pairwise split X vs One Nation, by excluded class, from earlier elections
#'
#' @param hist Flow-feature rows (columns election, event_id, from, surv, to, votes), already restricted to elections
#'   before the target.
#' @param target_date Date of the target election (recency weights).
#' @param hl Recency half-life in years (<= 0 or NA: equal weight per election).
#' @param dates Named Date vector of election dates.
#' @return data.table: from, x, r_hist (share to X of the votes reaching X or ONP), n_elec, n_excl.
#' @keywords internal
onp_pair_rates <- function(hist, target_date, hl, dates) {
  out <- list()
  sv <- strsplit(hist$surv, "+", fixed = TRUE)
  has_onp <- vapply(sv, function(s) "ONP" %in% s, logical(1))
  for (x_cls in c("ALP", "LNP", "NAT")) {
    has_x <- vapply(sv, function(s) x_cls %in% s, logical(1))
    sel <- has_onp & has_x & !(hist$from %in% c(x_cls, "ONP"))
    if (!any(sel)) next
    H <- hist[sel]
    to_x <- H$to == x_cls; to_o <- H$to == "ONP"
    H[, `:=`(vx = votes * to_x, vo = votes * to_o)]
    pe <- H[, list(vx = sum(vx), vo = sum(vo), n_ev = data.table::uniqueN(event_id)), by = c("election", "from")]
    pe <- pe[pe$vx + pe$vo > 0]
    if (!nrow(pe)) next
    pe[, r := vx / (vx + vo)]
    age <- as.numeric(target_date - dates[pe$election]) / 365.25
    if (anyNA(age)) stop("onp_pair_rates: no election date for ", paste(unique(pe$election[is.na(age)]), collapse = ", "))
    pe[, wt := if (is.finite(hl) && hl > 0) 0.5^(age / hl) else 1]
    # n_eff: the elections counted at their recency weight (AUSPOL_ONP_FLOW_CAL_NEFF; the same weights r_hist uses)
    agg <- pe[, list(r_hist = sum(wt * r) / sum(wt), n_elec = .N, n_excl = sum(n_ev),
                     r_min = min(r), r_max = max(r), n_eff = sum(wt)), by = "from"]
    agg[, x := x_cls]
    out[[length(out) + 1L]] <- agg
  }
  if (!length(out)) return(data.table::data.table(from = character(), x = character(), r_hist = numeric(),
                                                  n_elec = integer(), n_excl = integer(), r_min = numeric(), r_max = numeric(),
                                                  n_eff = numeric()))
  data.table::rbindlist(out, use.names = TRUE)
}

#' Apply the One Nation pairwise calibration to a per-seat conditional override list
#'
#' A no-op unless `AUSPOL_ONP_FLOW_CAL=1`.
#'
#' @param ov Per-seat override list from [xgb_flow_conditional_override_for()].
#' @param rates Output of [onp_pair_rates()].
#' @param k Shrinkage constant: weight E / (E + k) on the history rate, E = elections measured.
#' @param target_election For the log line.
#' @param anchor `NULL` (the shipped calibration), or [senate_onp_rates()] output: where it has a rate for (from, x),
#'   that pair's split starts at the Senate rate, moves toward history by E/(E+k), and is set inside the pair's own
#'   combined share (other survivors untouched).
#' @param gap `NULL`, or [senate_house_gap_fit()] output (AUSPOL_ONP_FLOW_SENATE_GAP): an anchored pair's Senate rate
#'   is first shifted by the fitted logit gap for its excluded class and cell type.
#' @param gap_mode "1" (both cell types), "final2" or "multi": which anchored cells take the gap.
#' @return `ov`, adjusted.
#' @keywords internal
onp_flow_cal_apply <- function(ov, rates, k, target_election, anchor = NULL, gap = NULL, gap_mode = "1") {
  # ANCHOR (AUSPOL_ONP_FLOW_SENATE, R/onp_flow_senate.R): where `anchor` has a rate for (from, x) the split starts there
  # instead of at the tree, then moves toward history by the same w: r = r_anchor + w (r_hist - r_anchor); no history
  # row for the pair = the anchor itself. NULL = the shipped calibration exactly.
  if (!nrow(rates) && is.null(anchor)) { cat(sprintf("ONC1! %s: no history rates for One Nation pairs, flows unchanged\n", target_election)); return(ov) }
  akey <- if (is.null(anchor)) character(0) else paste(anchor$from, anchor$x)
  rkey <- paste(rates$from, rates$x)
  n_cells <- 0L; d_log <- list()
  for (si in seq_along(ov)) {
    so <- ov[[si]]
    if (is.null(so)) next
    for (ky in names(so)) {
      v <- so[[ky]]
      if (!"ONP" %in% names(v)) next
      f_cls <- sub("[|].*$", "", ky)
      if (f_cls == "ONP") next
      xs <- intersect(c("ALP", "LNP", "NAT"), setdiff(names(v), f_cls))
      if (!length(xs) || !(v[["ONP"]] > 0)) next
      grp <- c(xs, "ONP"); tot <- sum(v[grp])
      changed <- FALSE
      anchored <- character(0)
      for (x_cls in xs) {
        j <- match(paste(f_cls, x_cls), rkey)
        a <- match(paste(f_cls, x_cls), akey)
        if ((is.na(j) && is.na(a)) || !(v[[x_cls]] > 0)) next
        if (!is.na(a)) { anchored <- c(anchored, x_cls); next }   # anchored pairs: after the shipped step, below
        r_tree <- v[[x_cls]] / (v[[x_cls]] + v[["ONP"]])
        r_new <- r_tree + rates$n_elec[j] / (rates$n_elec[j] + k) * (rates$r_hist[j] - r_tree)
        v[[x_cls]] <- v[[x_cls]] * (r_new / (1 - r_new)) / (r_tree / (1 - r_tree))
        changed <- TRUE
        d_log[[length(d_log) + 1L]] <- c(r_tree = r_tree, r_new = r_new)
      }
      if (changed) v[grp] <- v[grp] * tot / sum(v[grp])
      # ANCHORED PAIRS move only INSIDE their own combined share (X + One Nation), every other survivor untouched: a
      # Senate ranking of the Coalition against One Nation says nothing about Labor. (Amendment 5: the first version
      # went through the odds-and-rescale step above and took Labor's share from 0.60 to 0.23 in a three-left cell.)
      for (x_cls in anchored) {
        j <- match(paste(f_cls, x_cls), rkey); a <- match(paste(f_cls, x_cls), akey)
        t2 <- v[[x_cls]] + v[["ONP"]]
        if (!(t2 > 0)) next
        r_tree <- v[[x_cls]] / t2
        r_base <- anchor$r_sen[a]
        if (!is.null(gap)) {   # AUSPOL_ONP_FLOW_SENATE_GAP: Senate-to-House shift, logit scale, by class and cell type
          ty <- if (length(v) == 2L) "final2" else "multi"
          if (gap_mode %in% c("1", ty)) r_base <- stats::plogis(stats::qlogis(r_base) + senate_house_gap_for(gap, f_cls, ty))
        }
        r_new <- if (is.na(j)) r_base else r_base + rates$n_elec[j] / (rates$n_elec[j] + k) * (rates$r_hist[j] - r_base)
        r_new <- min(max(r_new, 0), 1)
        v[[x_cls]] <- r_new * t2; v[["ONP"]] <- (1 - r_new) * t2
        changed <- TRUE
        d_log[[length(d_log) + 1L]] <- c(r_tree = r_tree, r_new = r_new)
      }
      if (changed) {
        so[[ky]] <- v; n_cells <- n_cells + 1L
      }
    }
    ov[[si]] <- so
  }
  if (length(d_log)) {
    d <- do.call(rbind, d_log)
    cat(sprintf("ONC1 %s: One Nation pairwise flow calibration (k %.2g): %d key-seat cells, %d pair splits; median split to the non-One-Nation side %.1f -> %.1f\n",
                target_election, k, n_cells, nrow(d), 100 * stats::median(d[, "r_tree"]), 100 * stats::median(d[, "r_new"])))
  } else cat(sprintf("ONC1 %s: One Nation pairwise flow calibration: no cell matched\n", target_election))
  ov
}

#' Gate for the calibration, called from [xgb_flow_conditional_override_for()]
#'
#' @param ov Per-seat override list.
#' @param hist Flow-feature rows of elections before the target.
#' @param target_election Target election label, e.g. "vic2026".
#' @return `ov`, adjusted when `AUSPOL_ONP_FLOW_CAL=1`, otherwise unchanged.
#' @keywords internal
onp_flow_cal <- function(ov, hist, target_election) {
  mode <- Sys.getenv("AUSPOL_ONP_FLOW_CAL", "1")   # SHIPPED 2026-11-27 at k = 20 (prereg amendment 2)
  if (!mode %in% c("0", "1")) stop("AUSPOL_ONP_FLOW_CAL must be \"0\" or \"1\", not '", mode, "'", call. = FALSE)
  sen_on <- onp_flow_senate_on()   # AUSPOL_ONP_FLOW_SENATE (R/onp_flow_senate.R): acts even with the calibration off
  if (identical(mode, "0") && !sen_on) return(ov)
  k <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_ONP_FLOW_CAL_K", "20")))
  if (!is.finite(k) || k < 0) stop("AUSPOL_ONP_FLOW_CAL_K must be a non-negative number", call. = FALSE)
  hl <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_FLOW_RATE_HL", "2")))
  d <- election_dates()
  rates <- onp_pair_rates(hist, d[[target_election]], hl, d)
  for (i in seq_len(nrow(rates)))
    cat(sprintf("ONC0 %s history: %-9s between %s and ONP: %.1f%% to %s (%d elections, %d exclusions, range %.1f-%.1f)\n",
                target_election, rates$from[i], rates$x[i], 100 * rates$r_hist[i], rates$x[i], rates$n_elec[i],
                rates$n_excl[i], 100 * rates$r_min[i], 100 * rates$r_max[i]))
  # DECAYED EFFECTIVE COUNT (AUSPOL_ONP_FLOW_CAL_NEFF=1; prereg-flow-carry-2026-12-01.md amendment 6, Pete 1 Dec): the
  # shrink weight w = E/(E+k) counts each election at its recency weight 0.5^(age/hl), the weight r_hist already uses,
  # so a recent election earns trust fast and old ones fade. "0" = every election counts 1 (shipped).
  neff <- Sys.getenv("AUSPOL_ONP_FLOW_CAL_NEFF", "0")
  if (!neff %in% c("0", "1")) stop("AUSPOL_ONP_FLOW_CAL_NEFF must be \"0\" or \"1\", not '", neff, "'", call. = FALSE)
  if (identical(neff, "1") && nrow(rates)) {
    cat(sprintf("ONC2 %s: shrink weight uses the decayed election count: %s\n", target_election,
                paste(sprintf("%s/%s %d -> %.2f", rates$from, rates$x, rates$n_elec, rates$n_eff), collapse = ", ")))
    rates$n_elec <- rates$n_eff
  }
  anchor <- NULL
  if (sen_on) {
    anchor <- senate_onp_rates(target_election)
    if (!nrow(anchor)) {
      cat(sprintf("OFS1 %s: no Senate anchor (no ballot-level Senate file before this election, they start with fed2016; or One Nation had no Senate group in this state): Coalition v One Nation splits stay on the trees + calibration\n", target_election))
      anchor <- NULL
    } else {
      a1 <- anchor[anchor$x == "LNP"]
      cat(sprintf("OFS1 %s: Senate anchor from %s (%s), Coalition above One Nation: %s\n", target_election, a1$senate[1], a1$state[1],
                  paste(sprintf("%s %.1f%% (%s ballots)", a1$from, 100 * a1$r_sen, format(a1$ballots, big.mark = ",")), collapse = ", ")))
    }
    if (identical(mode, "0")) rates <- rates[0]   # calibration off: the anchor alone, no history pull
  }
  # SENATE-TO-HOUSE GAP (AUSPOL_ONP_FLOW_SENATE_GAP, R/onp_flow_senate.R): fitted from `hist` only, which the caller has
  # already cut to elections BEFORE the target (time-forward). Needs the anchor; the startup check stops a run that sets
  # the gap without it, and this stops one that gets past it.
  gap_mode <- onp_flow_senate_gap_mode()
  gap <- NULL
  if (!identical(gap_mode, "0")) {
    if (!sen_on) stop("AUSPOL_ONP_FLOW_SENATE_GAP needs AUSPOL_ONP_FLOW_SENATE=1", call. = FALSE)
    if (!is.null(anchor)) {
      obs <- senate_house_gap_obs(hist)
      if (nrow(obs) && any(as.Date(unname(d[obs$election])) >= as.Date(d[[target_election]])))
        stop("OSG9! Senate-to-House gap: an observation from the target or a later election reached the fit", call. = FALSE)
      gap <- senate_house_gap_fit(obs)
      if (!nrow(gap)) cat(sprintf("OSG1 %s: Senate-to-House gap (%s): no earlier election measures it, shift 0\n", target_election, gap_mode))
      for (i in seq_len(nrow(gap)))
        cat(sprintf("OSG1 %s: Senate-to-House gap (%s) %-6s %-9s %+.2f logit (raw %s, SE %.2f, %d elections: %s)\n", target_election,
                    gap_mode, gap$type[i], if (gap$from[i] == "*") "any other" else gap$from[i], gap$g[i],
                    if (is.na(gap$m[i])) "type mean" else sprintf("%+.2f", gap$m[i]), gap$se[i], gap$n_elec[i], gap$elections[i]))
    }
  }
  onp_flow_cal_apply(ov, rates, k, target_election, anchor = anchor, gap = gap, gap_mode = gap_mode)
}
