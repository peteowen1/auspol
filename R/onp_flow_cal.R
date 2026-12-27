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

#' Measured pairwise splits of One Nation's own excluded votes from earlier elections
#'
#' Computes recency-weighted House history rates for `from == "ONP"` across the three Senate-ranked
#' major/Greens pairs: `COAL` (`LNP`/`NAT`) vs `ALP`, `COAL` vs `GRN`, and `ALP` vs `GRN`.
#'
#' @param hist Flow-feature rows of elections strictly before the target.
#' @param target_date Date of the target election.
#' @param hl Recency half-life in years (<= 0 or NA: equal weight per election).
#' @param dates Named Date vector of election dates.
#' @return data.table: `a`, `b`, `r_hist` (share to `a` of votes reaching `a` or `b`), `n_elec`, `n_excl`,
#'   `r_min`, `r_max`, `n_eff`.
#' @keywords internal
onp_own_pair_rates <- function(hist, target_date, hl, dates) {
  empty <- data.table::data.table(a = character(), b = character(), r_hist = numeric(),
                                  n_elec = integer(), n_excl = integer(), r_min = numeric(), r_max = numeric(),
                                  n_eff = numeric())
  if (is.null(hist) || !nrow(hist)) return(empty)
  H0 <- hist[hist$from == "ONP"]
  if (!nrow(H0)) return(empty)
  sv <- strsplit(H0$surv, "+", fixed = TRUE)
  has_tok <- list(
    COAL = vapply(sv, function(s) any(c("LNP", "NAT") %in% s), logical(1)),
    ALP  = vapply(sv, function(s) "ALP" %in% s, logical(1)),
    GRN  = vapply(sv, function(s) "GRN" %in% s, logical(1))
  )
  to_tok <- function(v, tok) if (tok == "COAL") v %in% c("LNP", "NAT") else v == tok
  pairs <- list(c("COAL", "ALP"), c("COAL", "GRN"), c("ALP", "GRN"))
  out <- list()
  for (pr in pairs) {
    a_tok <- pr[1L]; b_tok <- pr[2L]
    sel <- has_tok[[a_tok]] & has_tok[[b_tok]]
    if (!any(sel)) next
    H <- data.table::copy(H0[sel])
    H[, `:=`(va = votes * to_tok(to, a_tok), vb = votes * to_tok(to, b_tok))]
    pe <- H[, list(va = sum(va), vb = sum(vb), n_ev = data.table::uniqueN(event_id)), by = "election"]
    pe <- pe[pe$va + pe$vb > 0]
    if (!nrow(pe)) next
    pe[, r := va / (va + vb)]
    age <- as.numeric(target_date - dates[pe$election]) / 365.25
    if (anyNA(age)) stop("onp_own_pair_rates: no election date for ", paste(unique(pe$election[is.na(age)]), collapse = ", "))
    pe[, wt := if (is.finite(hl) && hl > 0) 0.5^(age / hl) else 1]
    out[[length(out) + 1L]] <- data.table::data.table(
      a = a_tok, b = b_tok,
      r_hist = sum(pe$wt * pe$r) / sum(pe$wt),
      n_elec = nrow(pe), n_excl = sum(pe$n_ev),
      r_min = min(pe$r), r_max = max(pe$r),
      n_eff = sum(pe$wt)
    )
  }
  if (!length(out)) empty else data.table::rbindlist(out, use.names = TRUE)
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
#' @param anchor_cond `NULL`, or [senate_cond_rates()] output (AUSPOL_ONP_FLOW_SENATE_COND): an anchored pair in a cell
#'   where Labor and/or the Greens also survive starts from the Senate rate conditioned on those survivors instead of
#'   the pairwise `anchor` rate.
#' @param joint_coal FALSE (shipped): with both the Liberals and Nationals alive, each is anchored against One Nation
#'   in turn. TRUE (the shared-table path, AUSPOL_ONP_FLOW_SENATE_SHARED): their combined share against One Nation is
#'   set once, their own ratio kept (idempotent).
#' @return `ov`, adjusted.
#' @keywords internal
onp_flow_cal_apply <- function(ov, rates, k, target_election, anchor = NULL, gap = NULL, gap_mode = "1", anchor_cond = NULL,
                               joint_coal = FALSE, anchor_own = NULL, own_rates = NULL) {
  # ANCHOR (AUSPOL_ONP_FLOW_SENATE, R/onp_flow_senate.R): where `anchor` has a rate for (from, x) the split starts there
  # instead of at the tree, then moves toward history by the same w: r = r_anchor + w (r_hist - r_anchor); no history
  # row for the pair = the anchor itself. NULL = the shipped calibration exactly.
  has_own <- !is.null(anchor_own) && nrow(anchor_own) > 0L
  if (!nrow(rates) && is.null(anchor) && !has_own) { cat(sprintf("ONC1! %s: no history rates for One Nation pairs, flows unchanged\n", target_election)); return(ov) }
  akey <- if (is.null(anchor)) character(0) else paste(anchor$from, anchor$x)
  ckey <- if (is.null(anchor_cond)) character(0) else paste(anchor_cond$from, anchor_cond$x, anchor_cond$extra)
  okey <- if (has_own) paste(anchor_own$a, anchor_own$b) else character(0)
  orkey <- if (!is.null(own_rates) && nrow(own_rates)) paste(own_rates$a, own_rates$b) else character(0)
  cond_n <- c(pair = 0L, full = 0L, partial = 0L, none = 0L, missing = 0L)
  rkey <- paste(rates$from, rates$x)
  n_cells <- 0L; d_log <- list()
  for (si in seq_along(ov)) {
    so <- ov[[si]]
    if (is.null(so)) next
    for (ky in names(so)) {
      v <- so[[ky]]
      f_cls <- sub("[|].*$", "", ky)
      # AUSPOL_ONP_FLOW_SENATE_OWN: anchor One Nation voters' own preference split on ONP-excluded cells.
      # Mutually exclusive pair selection (COAL:ALP when both alive, else COAL:GRN, else ALP:GRN) keeps all
      # other survivors' shares untouched (e.g. never distorts ALP:GRN in 3-way ALP+GRN+LNP cells) and is idempotent.
      if (f_cls == "ONP") {
        if (!has_own) next
        coal_alive <- intersect(c("LNP", "NAT"), names(v))
        coal_alive <- coal_alive[v[coal_alive] > 0]
        alp_alive <- "ALP" %in% names(v) && v[["ALP"]] > 0
        grn_alive <- "GRN" %in% names(v) && v[["GRN"]] > 0
        a_tok <- b_tok <- NULL; a_cols <- b_cols <- character(0)
        if (length(coal_alive) && alp_alive) {
          a_tok <- "COAL"; b_tok <- "ALP"; a_cols <- coal_alive; b_cols <- "ALP"
        } else if (length(coal_alive) && grn_alive) {
          a_tok <- "COAL"; b_tok <- "GRN"; a_cols <- coal_alive; b_cols <- "GRN"
        } else if (alp_alive && grn_alive) {
          a_tok <- "ALP"; b_tok <- "GRN"; a_cols <- "ALP"; b_cols <- "GRN"
        }
        if (is.null(a_tok)) next
        oa <- match(paste(a_tok, b_tok), okey)
        if (is.na(oa)) next
        va <- sum(v[a_cols]); vb <- sum(v[b_cols]); tab <- va + vb
        if (!(tab > 0)) next
        r_tree <- va / tab
        r_base <- anchor_own$r_sen[oa]
        oj <- match(paste(a_tok, b_tok), orkey)
        r_new <- if (is.na(oj)) r_base else r_base + own_rates$n_elec[oj] / (own_rates$n_elec[oj] + k) * (own_rates$r_hist[oj] - r_base)
        r_new <- min(max(r_new, 0), 1)
        v[a_cols] <- r_new * tab * v[a_cols] / va
        v[b_cols] <- (1 - r_new) * tab * v[b_cols] / vb
        so[[ky]] <- v; n_cells <- n_cells + 1L
        d_log[[length(d_log) + 1L]] <- c(r_tree = r_tree, r_new = r_new)
        next
      }
      if (!"ONP" %in% names(v)) next
      base_xs <- if (!is.null(anchor) && "GRN" %in% anchor$x) c("ALP", "LNP", "NAT", "GRN") else c("ALP", "LNP", "NAT")
      xs <- intersect(base_xs, setdiff(names(v), f_cls))
      if (!length(xs) || !(v[["ONP"]] > 0)) next
      grp <- c(xs, "ONP"); tot <- sum(v[grp])
      changed <- FALSE
      anchored <- character(0)
      # When Coalition (LNP/NAT) is alive and has a Senate anchor in this cell, keep ALP/GRN
      # on the shipped history-calibration path (never co-anchoring ALP/GRN alongside Coalition:
      # the trees already have deep House history for ALP:LNP and GRN:LNP, and co-anchoring or
      # skipping ALP's shipped pull distorts ALP:LNP in 3-way cells). Non-Coalition cells
      # (ALP v ONP, GRN v ONP, ALP+GRN+ONP) receive the Senate ALP/GRN anchors cleanly.
      has_coal_anchor <- any(vapply(intersect(c("LNP", "NAT"), xs),
                                    function(xc) !is.na(match(paste(f_cls, xc), akey)) && v[[xc]] > 0,
                                    logical(1)))
      for (x_cls in xs) {
        j <- match(paste(f_cls, x_cls), rkey)
        a <- if (has_coal_anchor && x_cls %in% c("ALP", "GRN")) NA_integer_ else match(paste(f_cls, x_cls), akey)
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
      # BOTH COALITION PARTIES ALIVE (joint_coal, AUSPOL_ONP_FLOW_SENATE_SHARED): the Senate's COAL is one party, so
      # the Liberal + National share against One Nation is set once, the Liberal:National ratio kept. One pair after
      # the other (the shipped path, below) lets the second pair undo the first's ratio and drifts if re-applied.
      if (joint_coal && all(c("LNP", "NAT") %in% anchored)) {
        rn <- vapply(c("LNP", "NAT"), function(x_cls) {
          j <- match(paste(f_cls, x_cls), rkey); a <- match(paste(f_cls, x_cls), akey)
          r_base <- anchor$r_sen[a]
          if (!is.null(anchor_cond)) {
            ce <- senate_cond_extra(names(v), x_cls)
            if (nzchar(ce$extra)) { ci <- match(paste(f_cls, x_cls, ce$extra), ckey); if (!is.na(ci)) r_base <- anchor_cond$r_sen[ci] }
          }
          if (!is.null(gap)) {
            ty <- if (length(v) == 2L) "final2" else "multi"
            if (gap_mode %in% c("1", ty)) r_base <- stats::plogis(stats::qlogis(r_base) + senate_house_gap_for(gap, f_cls, ty))
          }
          r <- if (is.na(j)) r_base else r_base + rates$n_elec[j] / (rates$n_elec[j] + k) * (rates$r_hist[j] - r_base)
          min(max(r, 0), 1)
        }, 0)
        t3 <- v[["LNP"]] + v[["NAT"]] + v[["ONP"]]; tc <- v[["LNP"]] + v[["NAT"]]
        if (t3 > 0 && tc > 0) {
          r_tree <- tc / t3; r_new <- mean(rn)
          v[["LNP"]] <- r_new * t3 * v[["LNP"]] / tc; v[["NAT"]] <- r_new * t3 * v[["NAT"]] / tc; v[["ONP"]] <- (1 - r_new) * t3
          changed <- TRUE
          d_log[[length(d_log) + 1L]] <- c(r_tree = r_tree, r_new = r_new)
        }
        anchored <- character(0)
      }
      if (length(anchored) >= 2L && !all(anchored %in% c("LNP", "NAT"))) {
        # Simultaneous odds solution for multiple non-Coalition anchored parties (e.g. ALP+GRN+ONP):
        # preserves exact pairwise ratios v[x]/(v[x]+v[ONP]) = r_new[x] simultaneously and is idempotent.
        t_all <- sum(v[anchored]) + v[["ONP"]]
        if (t_all > 0) {
          odds <- vapply(anchored, function(x_cls) {
            j <- match(paste(f_cls, x_cls), rkey); a <- match(paste(f_cls, x_cls), akey)
            r_base <- anchor$r_sen[a]
            if (!is.null(anchor_cond)) {
              ce <- senate_cond_extra(names(v), x_cls)
              if (nzchar(ce$extra)) {
                ci <- match(paste(f_cls, x_cls, ce$extra), ckey)
                if (!is.na(ci)) r_base <- anchor_cond$r_sen[ci] else ce$level <- "missing"
              }
              cond_n[[ce$level]] <<- cond_n[[ce$level]] + 1L
            }
            if (!is.null(gap)) {
              ty <- if (length(v) == 2L) "final2" else "multi"
              if (gap_mode %in% c("1", ty)) r_base <- stats::plogis(stats::qlogis(r_base) + senate_house_gap_for(gap, f_cls, ty))
            }
            r_new <- if (is.na(j)) r_base else r_base + rates$n_elec[j] / (rates$n_elec[j] + k) * (rates$r_hist[j] - r_base)
            r_new <- min(max(r_new, 1e-4), 1 - 1e-4)
            r_new / (1 - r_new)
          }, 0)
          r_tree <- sum(v[anchored]) / t_all
          denom <- 1 + sum(odds)
          for (idx in seq_along(anchored)) v[[anchored[idx]]] <- t_all * odds[[idx]] / denom
          v[["ONP"]] <- t_all / denom
          changed <- TRUE
          d_log[[length(d_log) + 1L]] <- c(r_tree = r_tree, r_new = sum(odds) / denom)
        }
        anchored <- character(0)
      }
      for (x_cls in anchored) {
        j <- match(paste(f_cls, x_cls), rkey); a <- match(paste(f_cls, x_cls), akey)
        t2 <- v[[x_cls]] + v[["ONP"]]
        if (!(t2 > 0)) next
        r_tree <- v[[x_cls]] / t2
        r_base <- anchor$r_sen[a]
        if (!is.null(anchor_cond)) {   # AUSPOL_ONP_FLOW_SENATE_COND: condition on the Labor / Greens survivors
          ce <- senate_cond_extra(names(v), x_cls)
          if (nzchar(ce$extra)) {
            ci <- match(paste(f_cls, x_cls, ce$extra), ckey)
            if (!is.na(ci)) r_base <- anchor_cond$r_sen[ci] else ce$level <- "missing"
          }
          cond_n[[ce$level]] <- cond_n[[ce$level]] + 1L
        }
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
  if (!is.null(anchor_cond))
    cat(sprintf("OSC1 %s: Senate rate conditioned on survivors: %d anchored splits with no other survivor (pairwise), %d fully conditioned (Labor/Greens only), %d partly (also an independent or other the Senate file cannot rank), %d not at all (only such survivors), %d with no conditioned rate (pairwise kept)\n",
                target_election, cond_n[["pair"]], cond_n[["full"]], cond_n[["partial"]], cond_n[["none"]], cond_n[["missing"]]))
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
  s <- onp_flow_cal_setup(hist, target_election)
  if (is.null(s)) return(ov)
  onp_flow_cal_apply(ov, s$rates, s$k, target_election, anchor = s$anchor, gap = s$gap, gap_mode = s$gap_mode,
                     anchor_cond = s$anchor_cond, anchor_own = s$anchor_own, own_rates = s$own_rates)
}

#' Everything the One Nation calibration and Senate anchor apply, for one target (logs ONC0, OFS1, OSC0, OSG1, OTC1)
#'
#' @param hist Flow-feature rows of elections before the target.
#' @param target_election Target election label.
#' @return NULL when both the calibration and the anchor are off; else a list `rates`, `k`, `anchor`, `gap`,
#'   `gap_mode`, `anchor_cond` for [onp_flow_cal_apply()]. Also used for the shared tables (R/onp_flow_shared.R).
#' @keywords internal
onp_flow_cal_setup <- function(hist, target_election) {
  mode <- Sys.getenv("AUSPOL_ONP_FLOW_CAL", "1")   # SHIPPED 2026-11-27 at k = 20 (prereg amendment 2)
  if (!mode %in% c("0", "1")) stop("AUSPOL_ONP_FLOW_CAL must be \"0\" or \"1\", not '", mode, "'", call. = FALSE)
  sen_on <- onp_flow_senate_on()   # AUSPOL_ONP_FLOW_SENATE (R/onp_flow_senate.R): acts even with the calibration off
  if (identical(mode, "0") && !sen_on) return(NULL)
  k <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_ONP_FLOW_CAL_K", "20")))
  if (!is.finite(k) || k < 0) stop("AUSPOL_ONP_FLOW_CAL_K must be a non-negative number", call. = FALSE)
  hl <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_FLOW_RATE_HL", "2")))
  d <- election_dates()
  # TWO-CANDIDATE COMPOSITES (AUSPOL_ONP_FLOW_TCP_HIST, below): elections counted but with no distribution of
  # preferences in the flow file yet join this history only, earlier elections only.
  if (onp_flow_tcp_hist_on()) hist <- onp_tcp_hist_add(hist, target_election)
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
  all_on <- onp_flow_senate_all_on()
  if (sen_on) {
    anchor <- senate_onp_rates(target_election)
    if (all_on && nrow(anchor)) {
      ext_alp <- senate_cond_rates(target_election, a = "ALP", extra_sets = list(character(0)))
      ext_grn <- senate_cond_rates(target_election, a = "GRN", extra_sets = list(character(0)))
      anchor <- data.table::rbindlist(list(
        anchor,
        ext_alp[, list(from, x, r_sen, ballots, senate, state)],
        ext_grn[, list(from, x, r_sen, ballots, senate, state)]
      ), use.names = TRUE)
    }
    if (!nrow(anchor)) {
      cat(sprintf("OFS1 %s: no Senate anchor (no ballot-level Senate file before this election, they start with fed2016; or One Nation had no Senate group in this state): Coalition v One Nation splits stay on the trees + calibration\n", target_election))
      anchor <- NULL
    } else {
      a1 <- anchor[anchor$x == "LNP"]
      cat(sprintf("OFS1 %s: Senate anchor from %s (%s), Coalition above One Nation: %s%s\n", target_election, a1$senate[1], a1$state[1],
                  paste(sprintf("%s %.1f%% (%s ballots)", a1$from, 100 * a1$r_sen, format(a1$ballots, big.mark = ",")), collapse = ", "),
                  if (all_on) " [+ALP/GRN v ONP]" else ""))
    }
    if (identical(mode, "0")) rates <- rates[0]   # calibration off: the anchor alone, no history pull
  }
  # SURVIVOR-CONDITIONED SENATE RATE (AUSPOL_ONP_FLOW_SENATE_COND, R/onp_flow_senate.R): needs the anchor.
  cond_on <- onp_flow_senate_cond_on()
  anchor_cond <- NULL
  if (cond_on) {
    if (!sen_on) stop("AUSPOL_ONP_FLOW_SENATE_COND needs AUSPOL_ONP_FLOW_SENATE=1", call. = FALSE)
    if (!is.null(anchor)) {
      anchor_cond <- senate_cond_rates(target_election, a = "COAL")
      if (all_on) {
        anchor_cond <- data.table::rbindlist(list(
          anchor_cond,
          senate_cond_rates(target_election, a = "ALP"),
          senate_cond_rates(target_election, a = "GRN")
        ), use.names = TRUE)
      }
      c1 <- anchor_cond[anchor_cond$x == "LNP" & nzchar(anchor_cond$extra) & anchor_cond$from %in% c("ALP", "GRN", "IND", "OTH", "OTH_RIGHT")]
      cat(sprintf("OSC0 %s: Senate rate conditioned on survivors (%s), Coalition above One Nation: %s\n", target_election,
                  anchor_cond$senate[1], paste(sprintf("%s|%s %.1f%%", c1$from, c1$extra, 100 * c1$r_sen), collapse = ", ")))
    }
  }
  # SENATE-TO-HOUSE GAP (AUSPOL_ONP_FLOW_SENATE_GAP, R/onp_flow_senate.R): fitted from `hist` only, which the caller has
  # already cut to elections BEFORE the target (time-forward). Needs the anchor; the startup check stops a run that sets
  # the gap without it, and this stops one that gets past it.
  gap_mode <- onp_flow_senate_gap_mode()
  gap <- NULL
  if (!identical(gap_mode, "0")) {
    if (!sen_on) stop("AUSPOL_ONP_FLOW_SENATE_GAP needs AUSPOL_ONP_FLOW_SENATE=1", call. = FALSE)
    if (!is.null(anchor)) {
      obs <- senate_house_gap_obs(hist, cond = cond_on)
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
  own_on <- onp_flow_senate_own_on()
  anchor_own <- NULL
  own_rates <- NULL
  if (own_on) {
    if (!sen_on) stop("AUSPOL_ONP_FLOW_SENATE_OWN needs AUSPOL_ONP_FLOW_SENATE=1", call. = FALSE)
    ao <- senate_onp_own_rates(target_election)
    if (nrow(ao)) {
      anchor_own <- ao
      own_rates <- onp_own_pair_rates(hist, d[[target_election]], hl, d)
      if (identical(neff, "1") && nrow(own_rates)) own_rates$n_elec <- own_rates$n_eff
      if (identical(mode, "0")) own_rates <- own_rates[0]
      cat(sprintf("OFS2 %s: One Nation own-flow Senate anchor from %s (%s): %s\n", target_election,
                  ao$senate[1], ao$state[1],
                  paste(sprintf("%s>%s %.1f%% (%s ballots)", ao$a, ao$b, 100 * ao$r_sen, format(ao$ballots, big.mark = ",")), collapse = ", ")))
    }
  }
  list(rates = rates, k = k, anchor = anchor, gap = gap, gap_mode = gap_mode, anchor_cond = anchor_cond,
       anchor_own = anchor_own, own_rates = own_rates)
}

# TWO-CANDIDATE COMPOSITES IN THE ONE NATION HISTORY (AUSPOL_ONP_FLOW_TCP_HIST; prereg-onp-flow-vic-conditioned-2026-12-01.md).
# An election that has been counted but whose distribution of preferences is not yet in the flow feature file
# (vic2026 on 1 Dec 2026: the VEC posts district distributions weeks after polling day) still tells the next election
# how everyone else split between the final two. scripts/build_tcp_composite_flows.R turns each seat's two-candidate
# count into rows shaped like flow-feature rows (one per class, surviving pair only; per-class split IMPUTED by one
# common logit shift from the Senate rates, so only the seat composite is measured). They join `hist` here, for the One
# Nation calibration and the Senate-to-House gap only (never the trees), and only for elections before the target.

#' Switch for the two-candidate composite history rows
#' @return TRUE when AUSPOL_ONP_FLOW_TCP_HIST is "1".
#' @keywords internal
onp_flow_tcp_hist_on <- function() {
  m <- Sys.getenv("AUSPOL_ONP_FLOW_TCP_HIST", "1")
  if (!m %in% c("0", "1")) stop("AUSPOL_ONP_FLOW_TCP_HIST must be \"0\" or \"1\", not '", m, "'", call. = FALSE)
  identical(m, "1")
}

#' Stop if any history row comes from the target election or a later one
#' @param hist Rows with an `election` column.
#' @param target_election Target label.
#' @param code Log code for the error.
#' @keywords internal
assert_hist_before <- function(hist, target_election, code = "OTC9!") {
  if (is.null(hist) || !nrow(hist)) return(invisible(TRUE))
  d <- election_dates()
  ed <- as.Date(unname(d[unique(hist$election)]))
  if (anyNA(ed)) stop(code, " no election date for ", paste(unique(hist$election)[is.na(ed)], collapse = ", "), call. = FALSE)
  if (any(ed >= as.Date(d[[target_election]])))
    stop(code, " a history row from ", paste(unique(hist$election)[ed >= as.Date(d[[target_election]])], collapse = ", "),
         " (the target ", target_election, " or later) reached the One Nation flow history", call. = FALSE)
  invisible(TRUE)
}

#' Add two-candidate composite rows of EARLIER elections to the One Nation flow history
#'
#' @param hist Flow-feature rows of elections before the target.
#' @param target_election Target label.
#' @param file The composite file (scripts/build_tcp_composite_flows.R).
#' @return `hist` with the composite rows of elections strictly before the target (by polling day) and not already in
#'   `hist` appended (columns election, event_id, seat, round, from, surv, to, votes, y).
#' @keywords internal
onp_tcp_hist_add <- function(hist, target_election, file = election_data_path("tcp-composite-flows.csv")) {
  if (!file.exists(file)) stop("OTC9! AUSPOL_ONP_FLOW_TCP_HIST=1 but ", file, " is missing -- run scripts/build_tcp_composite_flows.R", call. = FALSE)
  tcp <- data.table::fread(file, showProgress = FALSE)
  d <- election_dates()
  td <- as.Date(d[[target_election]])
  ed <- as.Date(unname(d[tcp$election]))
  if (anyNA(ed)) stop("OTC9! no election date for ", paste(unique(tcp$election[is.na(ed)]), collapse = ", "), call. = FALSE)
  add <- tcp[ed < td & !(tcp$election %in% unique(hist$election))]
  assert_hist_before(add, target_election)
  if (!nrow(add)) {
    cat(sprintf("OTC1 %s: two-candidate composite history: no earlier election to add (%s in the file)\n",
                target_election, paste(unique(tcp$election), collapse = ", ")))
    return(hist)
  }
  cols <- c("election", "event_id", "seat", "from", "surv", "to", "votes", "y")   # no `round`: a composite has none
  miss <- setdiff(cols, names(add))
  if (length(miss)) stop("OTC9! ", file, " lacks column(s) ", paste(miss, collapse = ", "), call. = FALSE)
  add <- add[, cols, with = FALSE]
  cat(sprintf("OTC1 %s: two-candidate composite history added: %s (%d seats, %d rows; per-class split imputed, seat composite measured)\n",
              target_election, paste(unique(add$election), collapse = ", "), data.table::uniqueN(paste(add$election, add$seat)), nrow(add)))
  data.table::rbindlist(list(hist, add), use.names = TRUE, fill = TRUE)
}
