# EVERY CANDIDATE'S HOW-TO-VOTE CARD AS FLOW INFORMATION (AUSPOL_FLOW_HTV, lane A of
# docs/plans/more-flow-data-2026-12-01.md; prereg docs/plans/prereg-flow-htv-2026-12-01.md).
#
# The shipped card logic (R/htv_flow.R) knows one card: the Liberal order between Labor and the Greens. Every other
# excluded candidate's split comes from its CLASS's history, so a Socialist who puts the Greens second and a One Nation
# candidate who puts Labor above the Greens both inherit their bucket's average. A registered card is public before
# polling day, so it is a legitimate input: these functions turn a card's order into a shift on the class-history
# split, with the size of the shift (beta, log-odds per rank step) fitted on earlier card elections only and shrunk.
#
# Model, for an excluded candidate whose card ranks surviving recipient classes:
#   u_j = log h_j + beta_g * (s_j - sbar_j)        s_j = -(position of j among the survivors on the card)
# h = the class-history split (whatever the flow model already gives), sbar = the mean s over the same election's
# cards of the same class (centring: history keeps the class average; cards move a candidate within its class).
# For two survivors this is logit p = logit h + beta * (d - dbar), d = s_A - s_B.

#' Position score of each recipient class on a card
#'
#' @param ranks Named numeric: the number the card puts beside each recipient class's candidate (lower = preferred).
#'   `NA` or an empty vector (open card, no card) gives zeros.
#' @param alive Character: the surviving recipient classes to score among.
#' @return Named numeric over `alive`: -(position among `alive`), centred to mean 0 (top of three +1, bottom -1).
#'   Zeros when any of `alive` is unranked.
#' @export
flow_htv_scores <- function(ranks, alive) {
  out <- stats::setNames(rep(0, length(alive)), alive)
  r <- ranks[alive]
  if (length(alive) < 2L || anyNA(r) || length(r) != length(alive)) return(out)
  s <- -rank(r, ties.method = "average")
  s - mean(s)
}

#' Fit the card effect on earlier card elections, shrunk
#'
#' Vote-weighted quasi-binomial fit of `y` (share to A of a pair) on the card direction, with the class history as an
#' offset; one common slope shrunk toward 0, then one slope per excluded group shrunk toward the common one:
#' `post = prior + w (est - prior)`, `w = sd^2 / (sd^2 + se^2)`.
#'
#' @param train data.frame with `y`, `w` (votes to the pair), `h` (history share to A), `group` (GRN, IND, MINOR,
#'   MAJOR; MAJOR rows are left out) and the direction column named by `col`.
#' @param col Direction column (`"dc"` centred, `"d"` uncentred).
#' @param prior_sd_common,prior_sd_group Prior SDs in log-odds per rank step (prereg: 1 and 0.5).
#' @return list(common, groups = c(GRN, IND, MINOR), n, est, se). All zero with fewer than 3 informative rows.
#' @export
flow_htv_beta <- function(train, col = "dc", prior_sd_common = 1, prior_sd_group = 0.5) {
  zero <- list(common = 0, groups = c(GRN = 0, IND = 0, MINOR = 0), n = 0L, est = NA_real_, se = NA_real_)
  if (is.null(train) || !nrow(train)) return(zero)
  x <- train[[col]]
  keep <- train$group != "MAJOR" & is.finite(x) & x != 0 & is.finite(train$y) & train$w > 0
  tr <- data.frame(y = train$y[keep], w = train$w[keep], x = x[keep], group = train$group[keep],
                   off = stats::qlogis(pmin(pmax(train$h[keep], 0.005), 0.995)))
  if (nrow(tr) < 3L) { zero$n <- nrow(tr); return(zero) }
  fit1 <- function(d) {
    g <- suppressWarnings(stats::glm(y ~ 0 + x + offset(off), family = stats::quasibinomial(),
                                     weights = d$w / mean(tr$w), data = d))
    c(est = unname(stats::coef(g)["x"]), se = unname(sqrt(diag(stats::vcov(g)))["x"]))
  }
  f <- fit1(tr)
  if (!all(is.finite(f))) { zero$n <- nrow(tr); return(zero) }
  common <- prior_sd_common^2 / (prior_sd_common^2 + f[["se"]]^2) * f[["est"]]
  groups <- c(GRN = common, IND = common, MINOR = common)
  for (g in names(groups)) {
    dg <- tr[tr$group == g, , drop = FALSE]
    if (nrow(dg) < 3L || stats::var(dg$x) == 0) next
    fg <- fit1(dg)
    if (!all(is.finite(fg))) next
    groups[[g]] <- common + prior_sd_group^2 / (prior_sd_group^2 + fg[["se"]]^2) * (fg[["est"]] - common)
  }
  list(common = common, groups = groups, n = nrow(tr), est = f[["est"]], se = f[["se"]])
}

#' Is the per-candidate card switch on?
#'
#' `AUSPOL_FLOW_HTV` ("0" default, off; "1" on). Prereg `docs/plans/prereg-flow-htv-2026-12-01.md`.
#' @return Logical.
#' @export
flow_htv_on <- function() identical(Sys.getenv("AUSPOL_FLOW_HTV", "0"), "1")

#' Every candidate's card for an election, ranks by recipient class
#'
#' Reads `external/reference/htv/<election>/card-orders.csv` (`scripts/parse_htv_cards_vec.py`); keeps cards whose
#' numbers ran exactly 1..n ("full"), and within each card only classes with one candidate in the district. Several
#' cards from one candidate are averaged rank by rank.
#' @param election Election label, e.g. "vic2026".
#' @param dir Directory holding `<election>/card-orders.csv`.
#' @return data.table `district`, `from` (the recommending candidate's class), `ranks` (list of named numeric), or
#'   NULL when the election has no card file.
#' @export
flow_htv_cards <- function(election, dir = file.path("external", "reference", "htv")) {
  f <- file.path(dir, election, "card-orders.csv")
  if (!file.exists(f)) return(NULL)
  co <- data.table::fread(f, showProgress = FALSE, colClasses = list(character = "rank"))
  co <- co[co$card_status == "full" & nzchar(co$card_first)]
  if (!nrow(co)) return(NULL)
  co[, rank_n := suppressWarnings(as.numeric(rank))]
  co[, cls := classify_party(party)]
  rec <- unique(co[co$candidate == co$card_first, list(district, file, from = cls)])
  co <- merge(co, rec, by = c("district", "file"))
  one <- co[, list(n_cand = data.table::uniqueN(candidate)), by = c("district", "file", "cls")]
  co <- merge(co, one, by = c("district", "file", "cls"))
  co <- co[co$n_cand == 1L & is.finite(co$rank_n)]
  per <- co[, list(r = mean(rank_n)), by = c("district", "from", "cls")]
  per[, list(ranks = list(stats::setNames(r, cls))), by = c("district", "from")]
}

#' The fitted card effect for a target election
#'
#' Reads `external/reference/htv/flow-htv-beta.csv` (written by `scripts/score_flow_htv.R`; each row fitted only on
#' card elections dated before `target`). No row: zeros (the switch then changes nothing).
#' @param target Election label.
#' @param path The beta table.
#' @return Named numeric c(GRN, IND, MINOR), log-odds per rank step.
#' @export
flow_htv_beta_for <- function(target, path = file.path("external", "reference", "htv", "flow-htv-beta.csv")) {
  z <- c(GRN = 0, IND = 0, MINOR = 0)
  if (!file.exists(path)) return(z)
  b <- as.data.frame(data.table::fread(path, showProgress = FALSE))
  want <- target   # never a bare `target` inside [ ]: the table has a column of that name (data.table NSE)
  b <- b[b$target == want, , drop = FALSE]
  if (!nrow(b)) return(z)
  z[intersect(names(z), b$group)] <- b$beta[match(intersect(names(z), b$group), b$group)]
  z
}

#' Move each seat's flow cells by the excluded candidates' own cards (`AUSPOL_FLOW_HTV`)
#'
#' For every seat with a parsed card for an excluded class (one candidate of that class in the seat), every
#' conditional key `"<class>|<survivors>"` has its survivors' shares moved by [flow_htv_apply()], with the card's
#' position scores centred on the mean over this election's cards from the same class. Labor and Coalition cards are
#' never applied (the Liberal card ships through [htv_flow_override()]). Shares keep their key's total.
#'
#' @param ov Per-seat conditional list (the output of [htv_flow_override()]) or `NULL`.
#' @param fm A [build_flow_matrix()] result (its `conditional` seeds seats with no entry).
#' @param target_election Election label.
#' @param seats Seat names.
#' @param cards,beta Injectable for tests; default [flow_htv_cards()] and [flow_htv_beta_for()].
#' @return `ov` with the seats moved (attribute `flow_htv` = seats and keys touched), or `ov` unchanged.
#' @export
flow_htv_override <- function(ov, fm, target_election, seats, cards = NULL, beta = NULL) {
  cd <- if (is.null(cards)) flow_htv_cards(target_election) else data.table::as.data.table(cards)
  b <- if (is.null(beta)) flow_htv_beta_for(target_election) else beta
  if (is.null(cd) || !nrow(cd)) {
    cat(sprintf("CHV0! %s: no parsed card file (external/reference/htv/%s/card-orders.csv, gitignored: run scripts/parse_htv_cards_vec.py) -- AUSPOL_FLOW_HTV does NOTHING this run\n",
                target_election, target_election))
    return(ov)
  }
  if (all(b == 0)) {
    cat(sprintf("CHV0 %s: card effect is zero for this target (no earlier card election in flow-htv-beta.csv) -- flow cells unchanged\n", target_election))
    return(ov)
  }
  cd <- cd[!cd$from %in% c("ALP", "LNP")]
  grp_of <- function(k) if (k == "GRN") "GRN" else if (k == "IND") "IND" else "MINOR"
  # centring: the class's mean position score per survivor set, over this election's cards
  sbar_for <- function(k, alive) {
    rr <- cd$ranks[cd$from == k]
    sc <- lapply(rr, flow_htv_scores, alive = alive)
    sc <- sc[vapply(sc, function(v) any(v != 0), logical(1))]
    if (!length(sc)) return(stats::setNames(rep(0, length(alive)), alive))
    Reduce(`+`, sc) / length(sc)
  }
  out <- if (is.null(ov)) list() else ov
  n_seats <- 0L; n_keys <- 0L
  sb_cache <- list()
  for (s in intersect(seats, cd$district)) {
    here <- cd[cd$district == s]
    L <- if (!is.null(out[[s]])) out[[s]] else fm$conditional
    touched <- FALSE
    # Cells are keyed by CLASS, so two candidates of one class in a seat (the Socialists and the West Party are both
    # OTH) share one cell: their cards' scores are averaged, unweighted (first preferences are not known here). The
    # flow-level score measured each candidate on its own pile, so this is coarser than what was scored.
    for (k in unique(here$from)) {
      bk <- b[[grp_of(k)]]
      if (!is.finite(bk) || bk == 0) next
      rk_list <- here$ranks[here$from == k]
      for (key in names(L)[startsWith(names(L), paste0(k, "|"))]) {
        r <- L[[key]]
        alive <- names(r)
        if (length(alive) < 2L) next
        s_j <- Reduce(`+`, lapply(rk_list, flow_htv_scores, alive = alive)) / length(rk_list)
        if (all(s_j == 0)) next
        ck <- paste(k, paste(sort(alive), collapse = "+"))
        if (is.null(sb_cache[[ck]])) sb_cache[[ck]] <- sbar_for(k, alive)
        tot <- sum(r)
        if (!is.finite(tot) || tot <= 0) next
        p <- flow_htv_apply(r / tot, s_j - sb_cache[[ck]][alive], bk)
        L[[key]] <- p * tot; touched <- TRUE; n_keys <- n_keys + 1L
      }
    }
    if (touched) { out[[s]] <- L; n_seats <- n_seats + 1L }
  }
  cat(sprintf("CHV22 %s: candidate cards moved %d flow cells in %d of %d seats (beta GRN %.2f IND %.2f MINOR %.2f)\n",
              target_election, n_keys, n_seats, length(seats), b[["GRN"]], b[["IND"]], b[["MINOR"]]))
  if (n_seats == 0L) return(ov)
  if (!is.null(ov)) for (a in setdiff(names(attributes(ov)), "names")) attr(out, a) <- attr(ov, a)
  attr(out, "flow_htv") <- list(seats = n_seats, keys = n_keys)
  out
}

#' Move a class-history split by a card
#'
#' @param h Named numeric: history shares over the surviving recipient classes (sums to 1).
#' @param s Named numeric over the same names: the card's position scores ([flow_htv_scores()]), already centred on
#'   the class's mean for this election when the centred arm is used.
#' @param beta Card effect for the excluded candidate's group (0 leaves `h` unchanged).
#' @return Named numeric shares, summing to 1.
#' @export
flow_htv_apply <- function(h, s, beta) {
  if (!is.finite(beta) || beta == 0) return(h)
  s <- s[names(h)]; s[is.na(s)] <- 0
  p <- exp(log(pmax(h, 1e-6)) + beta * s)
  p / sum(p)
}
