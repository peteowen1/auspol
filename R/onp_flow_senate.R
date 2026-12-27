# SENATE-BALLOT ANCHOR FOR THE COALITION v ONE NATION SPLIT (AUSPOL_ONP_FLOW_SENATE; Pete's decision 1 Dec 2026,
# docs/plans/prereg-flow-carry-2026-12-01.md amendment 4).
#
# Why: the per-seat flow trees put Labor voters' split between the Coalition and One Nation at 55% for vic2026
# (R/xgb_flow_override.R predict), and the One Nation calibration (R/onp_flow_cal.R) moved it only a fifth of the way to
# a history rate that itself rests on 5 elections and 11 exclusions; the whole transfer corpus holds 7 exact Labor-
# excluded Coalition v One Nation final twos. The count said about 80%. The Senate ballots at the federal election
# before the target rank the Coalition against One Nation on millions of papers, by first-preference party.
#
# What: for every per-seat flow cell where the Coalition (LNP or NAT) and One Nation both survive and the excluded class
# f is neither, the split between them starts from the Senate rate r_sen(f) = share of the target state's ballots
# (all states for a federal target) whose first preference is class f and that rank the Coalition above One Nation,
# among those ranking either; then moves toward the measured history of past contests as they accrue:
#     r = r_sen + w (r_hist - r_sen),   w = E / (E + k),   E = earlier elections measuring (f, X), k = AUSPOL_ONP_FLOW_CAL_K
# (the calibration's own history and k). Applied as an odds multiplier, Coalition + One Nation keep their total.
# Senate file: the latest federal election dated BEFORE the target (fed2016, fed2019, fed2022, fed2025; ballot-level
# files exist from 2016). No such file (targets on or before 2 July 2016), or no Senate rate for a class: that cell
# falls back to the shipped behaviour (tree, then calibration).
#
# Input: external/reference/upper-house/derived/senate-four-order-<year>-<STATE>.csv (scripts/senate_four_order.py,
# from the raw AEC zips beside it).

.SENATE_FED <- c(fed2016 = 2016L, fed2019 = 2019L, fed2022 = 2022L, fed2025 = 2025L)

#' Senate-ballot rate of ranking the Coalition above One Nation, by first-preference class
#'
#' @param target_election Label, e.g. "vic2026".
#' @param dir Directory of senate-four-order files.
#' @return data.table `from` (our class), `x` ("LNP" and "NAT", the same rate), `r_sen`, `ballots` (ranking either),
#'   `senate` (election label used), `state`; zero rows when no Senate election precedes the target.
#' @keywords internal
senate_onp_rates <- function(target_election, dir = file.path(pkg_root(), "external", "reference", "upper-house", "derived")) {
  empty <- data.table::data.table(from = character(), x = character(), r_sen = numeric(), ballots = numeric(),
                                  senate = character(), state = character())
  S <- .senate_ballots(target_election, dir)
  if (is.null(S)) return(empty)
  B <- S$B; sen <- S$sen; states <- S$states
  B <- B[!(is.na(B$pc) & is.na(B$po))]
  B[, coal_first := !is.na(pc) & (is.na(po) | pc < po)]
  R <- B[!B$from %in% c("LNP", "NAT", "ONP"), list(r_sen = (sum(n * coal_first) + 0.5) / (sum(n) + 1), ballots = sum(n)), by = "from"]   # +0.5/+1: a thin class can never pin the split at exactly 0 or 1 (review nit)
  out <- data.table::rbindlist(list(data.table::copy(R)[, x := "LNP"], data.table::copy(R)[, x := "NAT"]))
  out[, `:=`(senate = sen, state = paste(states, collapse = "+"))]
  out[, list(from, x, r_sen, ballots, senate, state)]
}

#' Senate ballots of the latest federal election before the target, with the Coalition and One Nation positions
#'
#' @param target_election Label, e.g. "vic2026".
#' @param dir Directory of senate-four-order files.
#' @return NULL when no Senate election precedes the target or no state read has a One Nation group; else a list
#'   `B` (ballot rows with `from`, `order`, `n`, `pc`, `po`), `sen` (election label), `states` (kept states).
#' @keywords internal
.senate_ballots <- function(target_election, dir) {
  d <- election_dates()
  td <- d[[target_election]]
  prior <- names(.SENATE_FED)[as.Date(unname(d[names(.SENATE_FED)])) < td]
  if (!length(prior)) return(NULL)
  sen <- prior[which.max(as.Date(unname(d[prior])))]
  yr <- .SENATE_FED[[sen]]
  rg <- sub("[0-9]+$", "", target_election)
  states <- if (rg == "fed") c("ACT", "NSW", "NT", "QLD", "SA", "TAS", "VIC", "WA") else toupper(rg)
  files <- file.path(dir, sprintf("senate-four-order-%d-%s.csv", yr, states))
  miss <- files[!file.exists(files)]
  if (length(miss)) stop("OFS9! AUSPOL_ONP_FLOW_SENATE: missing ", paste(basename(miss), collapse = ", "),
                         " -- run scripts/senate_four_order_all.sh")
  B <- data.table::rbindlist(lapply(files, data.table::fread, colClasses = c(order = "character"), showProgress = FALSE))
  if (!nrow(B)) stop("OFS9! no ballots read for ", sen)
  B[is.na(order), order := ""]
  B[, from := classify_party(first_name)]
  pos <- function(o, p) vapply(strsplit(o, ">", fixed = TRUE), function(v) { i <- match(p, v); if (is.na(i)) NA_integer_ else i }, 0L)
  B[, pc := pos(order, "COAL")]; B[, po := pos(order, "ONP")]
  # A STATE WITH NO ONE NATION GROUP (ACT 2016-2025, NT 2016-2022): no paper there can rank One Nation, so every paper
  # ranking the Coalition would read as "Coalition above One Nation". Such states are left out; a target whose only
  # state has none gets no anchor (the shipped trees + calibration).
  st_onp <- B[, list(any_onp = any(!is.na(po))), by = "state"]
  keep_st <- st_onp$state[st_onp$any_onp]
  states <- intersect(states, keep_st)
  if (!length(states)) return(NULL)
  B <- B[B$state %in% keep_st]
  list(B = B, sen = sen, states = states)
}

# SURVIVOR-CONDITIONED SENATE RATE (AUSPOL_ONP_FLOW_SENATE_COND; docs/plans/prereg-onp-flow-vic-conditioned-2026-12-01.md).
# In a House cell where Labor and/or the Greens also survive beside the Coalition and One Nation, the anchored quantity
# is the split between the Coalition and One Nation of the votes that did NOT go to the other survivors. The pairwise
# Senate rate counts every paper ranking either; the conditioned rate counts only papers whose highest-ranked of the
# same survivor set is the Coalition or One Nation. The four-order files rank only COAL, ALP, GRN and ONP, so a
# surviving independent or other candidate cannot be conditioned on (logged as partial / none).

.SENATE_EXTRA_SETS <- list(character(0), "ALP", "GRN", c("ALP", "GRN"))

#' Senate rate of ranking party `a` above One Nation among papers whose top of {a, ONP, extra} is a or ONP
#'
#' @param target_election Label, e.g. "nsw2027".
#' @param a `"COAL"` (rows for `x = LNP` and `NAT`), `"ALP"` (`x = ALP`), or `"GRN"` (`x = GRN`).
#' @param extra_sets List of character vectors from `{COAL, ALP, GRN}`: other survivors to condition on
#'   (`character(0)` = pairwise, identical to [senate_onp_rates()] for `a = "COAL"`).
#' @param dir Directory of senate-four-order files.
#' @return data.table from, x, extra ("" or "ALP", "GRN", "COAL", etc.), r_sen, ballots, senate, state; zero rows when no
#'   Senate election precedes the target.
#' @keywords internal
senate_cond_rates <- function(target_election, a = "COAL", extra_sets = NULL,
                              dir = file.path(pkg_root(), "external", "reference", "upper-house", "derived")) {
  empty <- data.table::data.table(from = character(), x = character(), extra = character(), r_sen = numeric(),
                                  ballots = numeric(), senate = character(), state = character())
  if (!a %in% c("COAL", "ALP", "GRN")) stop("senate_cond_rates: a must be \"COAL\", \"ALP\", or \"GRN\"", call. = FALSE)
  if (is.null(extra_sets)) {
    other2 <- setdiff(c("ALP", "COAL", "GRN"), a)
    extra_sets <- list(character(0), other2[1L], other2[2L], other2)
  }
  S <- .senate_ballots(target_election, dir)
  if (is.null(S)) return(empty)
  B <- data.table::copy(S$B)
  pos <- function(o, p) vapply(strsplit(o, ">", fixed = TRUE), function(v) { i <- match(p, v); if (is.na(i)) NA_integer_ else i }, 0L)
  P <- list(ALP = pos(B$order, "ALP"), COAL = B$pc, GRN = pos(B$order, "GRN"))
  B[, pa := P[[a]]]
  # Drop any state where party `a` never appears in `order` (e.g. a party-name mismatch such as
  # Queensland Greens in 2022-QLD): otherwise every ballot ranking ONP would falsely read as ONP above `a`.
  st_a <- B[, list(any_a = any(!is.na(pa))), by = "state"]
  keep_a <- st_a$state[st_a$any_a]
  if (!length(keep_a)) return(empty)
  if (length(keep_a) < length(S$states)) {
    keep_idx <- B$state %in% keep_a
    B <- B[keep_idx]
    P <- lapply(P, function(v) v[keep_idx])
    S$states <- intersect(S$states, keep_a)
  }
  own <- if (a == "COAL") c("LNP", "NAT", "ONP") else c(a, "ONP")
  out <- list()
  for (ex in extra_sets) {
    if (a %in% ex) next
    # Skip states where an extra-conditioned party never appears in `order`
    ok_st <- rep(TRUE, nrow(B))
    for (e_tok in ex) {
      st_e <- B[, list(any_e = any(!is.na(P[[e_tok]][.I]))), by = "state"]
      ok_st <- ok_st & (B$state %in% st_e$state[st_e$any_e])
    }
    if (!any(ok_st)) next
    top_pair <- pmin(B$pa, B$po, na.rm = TRUE)                       # NA only when neither is ranked
    top_ex <- if (length(ex)) do.call(pmin, c(unname(P[ex]), na.rm = TRUE)) else rep(NA_integer_, nrow(B))
    keep <- ok_st & !is.na(top_pair) & (is.na(top_ex) | top_pair < top_ex)
    b <- B[keep]
    if (!nrow(b)) next
    b[, a_first := !is.na(pa) & (is.na(po) | pa < po)]
    ex_own <- unlist(lapply(ex, function(e) if (e == "COAL") c("LNP", "NAT") else e))
    R <- b[!(b$from %in% c(own, ex_own)), list(r_sen = (sum(n * a_first) + 0.5) / (sum(n) + 1), ballots = sum(n)), by = "from"]
    R[, extra := paste(sort(ex), collapse = "+")]
    out[[length(out) + 1L]] <- R
  }
  R <- data.table::rbindlist(out)
  if (!nrow(R)) return(empty)
  xs <- if (a == "COAL") c("LNP", "NAT") else a
  res <- data.table::rbindlist(lapply(xs, function(x) data.table::copy(R)[, x := x]))
  res[, `:=`(senate = S$sen, state = paste(S$states, collapse = "+"))]
  res[, list(from, x, extra, r_sen, ballots, senate, state)]
}

#' Senate-ballot preference split of One Nation voters among surviving major/Greens parties
#'
#' Computes pairwise rates on Senate papers whose first preference is `ONP` (One Nation),
#' e.g. Coalition above Labor (`pair = "COAL_vs_ALP"`), Coalition above Greens (`"COAL_vs_GRN"`),
#' and Labor above Greens (`"ALP_vs_GRN"`). Resolves the unbuilt One Nation voter split anchor
#' noted in `docs/PETE-ASKED-FOR.md`.
#'
#' @param target_election Label, e.g. `"nsw2027"`.
#' @param dir Directory of senate-four-order files.
#' @return data.table with `from` (`"ONP"`), `a`, `b`, `r_sen` (share ranking `a` above `b`),
#'   `ballots`, `senate`, `state`.
#' @keywords internal
senate_onp_own_rates <- function(target_election, dir = file.path(pkg_root(), "external", "reference", "upper-house", "derived")) {
  empty <- data.table::data.table(from = character(), a = character(), b = character(), r_sen = numeric(),
                                  ballots = numeric(), senate = character(), state = character())
  S <- .senate_ballots(target_election, dir)
  if (is.null(S)) return(empty)
  B_all <- data.table::copy(S$B)
  pos <- function(o, p) vapply(strsplit(o, ">", fixed = TRUE), function(v) { i <- match(p, v); if (is.na(i)) NA_integer_ else i }, 0L)
  P_all <- list(ALP = pos(B_all$order, "ALP"), COAL = B_all$pc, GRN = pos(B_all$order, "GRN"))
  # Check party presence per state across ALL ballots in that state file so an unparsed/absent party
  # (e.g. Queensland Greens in 2022-QLD) never reads as 100% preference for the other party.
  st_present <- lapply(P_all, function(pv) {
    dt <- data.table::data.table(state = B_all$state, ok = !is.na(pv))
    dt[, list(any_ok = any(ok)), by = "state"][any_ok == TRUE]$state
  })
  onp_idx <- which(B_all$from == "ONP")
  if (!length(onp_idx)) return(empty)
  B <- B_all[onp_idx]
  P <- lapply(P_all, function(pv) pv[onp_idx])
  pairs <- list(c("COAL", "ALP"), c("COAL", "GRN"), c("ALP", "GRN"))
  rows <- lapply(pairs, function(pr) {
    valid_st <- intersect(st_present[[pr[1L]]], st_present[[pr[2L]]])
    if (!length(valid_st)) return(NULL)
    pa <- P[[pr[1L]]]; pb <- P[[pr[2L]]]
    keep <- (B$state %in% valid_st) & !(is.na(pa) & is.na(pb))
    if (!any(keep)) return(NULL)
    a_first <- !is.na(pa[keep]) & (is.na(pb[keep]) | pa[keep] < pb[keep])
    nn <- B$n[keep]
    data.table::data.table(
      from = "ONP", a = pr[1L], b = pr[2L],
      r_sen = (sum(nn * a_first) + 0.5) / (sum(nn) + 1),
      ballots = sum(nn), senate = S$sen, state = paste(intersect(S$states, valid_st), collapse = "+")
    )
  })
  out <- data.table::rbindlist(rows)
  if (!nrow(out)) empty else out
}

#' Switch for anchoring One Nation voters' own preference splits from Senate ballots
#' @return TRUE when `AUSPOL_ONP_FLOW_SENATE_OWN` is `"1"`.
#' @keywords internal
onp_flow_senate_own_on <- function() {
  m <- Sys.getenv("AUSPOL_ONP_FLOW_SENATE_OWN", "0")
  if (!m %in% c("0", "1")) stop("AUSPOL_ONP_FLOW_SENATE_OWN must be \"0\" or \"1\", not '", m, "'", call. = FALSE)
  identical(m, "1")
}

#' Switch for extending the Senate ONP anchor to ALP v ONP and GRN v ONP
#' @return TRUE when `AUSPOL_ONP_FLOW_SENATE_ALL` is `"1"`.
#' @keywords internal
onp_flow_senate_all_on <- function() {
  m <- Sys.getenv("AUSPOL_ONP_FLOW_SENATE_ALL", "1")   # SHIPPED 2026-12-27 (Pete); inline default follows published_flags.R
  if (!m %in% c("0", "1")) stop("AUSPOL_ONP_FLOW_SENATE_ALL must be \"0\" or \"1\", not '", m, "'", call. = FALSE)
  identical(m, "1")
}

#' Switch for the survivor-conditioned Senate rate
#' @return TRUE when AUSPOL_ONP_FLOW_SENATE_COND is "1".
#' @keywords internal
onp_flow_senate_cond_on <- function() {
  m <- Sys.getenv("AUSPOL_ONP_FLOW_SENATE_COND", "1")
  if (!m %in% c("0", "1")) stop("AUSPOL_ONP_FLOW_SENATE_COND must be \"0\" or \"1\", not '", m, "'", call. = FALSE)
  identical(m, "1")
}

#' Which other survivors of a cell the Senate file can condition on
#'
#' @param surv Survivor classes of the cell (the excluded class is not among them).
#' @param x_cls The anchored party ("LNP" or "NAT").
#' @return list `extra` ("" / "ALP" / "GRN" / "ALP+GRN") and `level` ("pair" = no other survivor, "full", "partial",
#'   "none" = only survivors the four-order files do not rank).
#' @keywords internal
senate_cond_extra <- function(surv, x_cls) {
  x_grp <- if (x_cls %in% c("LNP", "NAT")) c("LNP", "NAT") else x_cls
  others <- setdiff(surv, c(x_grp, "ONP"))
  ex_tokens <- character(0)
  if ("ALP" %in% others && !("ALP" %in% x_grp)) ex_tokens <- c(ex_tokens, "ALP")
  if (any(c("LNP", "NAT") %in% others) && !any(c("LNP", "NAT") %in% x_grp)) ex_tokens <- c(ex_tokens, "COAL")
  if ("GRN" %in% others && !("GRN" %in% x_grp)) ex_tokens <- c(ex_tokens, "GRN")
  ex_tokens <- sort(ex_tokens)
  mapped_other <- unlist(lapply(ex_tokens, function(e) if (e == "COAL") c("LNP", "NAT") else e))
  rest <- setdiff(others, mapped_other)
  level <- if (!length(others)) "pair" else if (!length(rest)) "full" else if (length(ex_tokens)) "partial" else "none"
  list(extra = paste(ex_tokens, collapse = "+"), level = level)
}

#' Switch for the Senate anchor
#' @return TRUE when AUSPOL_ONP_FLOW_SENATE is "1".
#' @keywords internal
onp_flow_senate_on <- function() {
  m <- Sys.getenv("AUSPOL_ONP_FLOW_SENATE", "1")   # SHIPPED 1 Dec 2026 (Pete); the inline default follows published_flags.R
  if (!m %in% c("0", "1")) stop("AUSPOL_ONP_FLOW_SENATE must be \"0\" or \"1\", not '", m, "'", call. = FALSE)
  identical(m, "1")
}

# SENATE-TO-HOUSE GAP (AUSPOL_ONP_FLOW_SENATE_GAP; docs/plans/prereg-onp-senate-house-gap-2026-12-01.md). House voters
# need not split between the Coalition and One Nation the way their own Senate ballots do. For each EARLIER election e
# (time-forward: the caller passes only elections before the target) the gap is logit(House share to the Coalition among
# votes reaching the Coalition or One Nation) - logit(Senate pairwise rate before e), per excluded class and cell type
# ("final2": exactly the Coalition and One Nation left; "multi": anything else with both alive), then partial-pooled
# across classes within a type and added to the Senate rate on the logit scale before the shipped history pull.

#' Mode of the Senate-to-House gap switch
#' @return "0", "1" (both cell types), "final2" or "multi".
#' @keywords internal
onp_flow_senate_gap_mode <- function() {
  m <- Sys.getenv("AUSPOL_ONP_FLOW_SENATE_GAP", "0")
  if (!m %in% c("0", "1", "final2", "multi"))
    stop("AUSPOL_ONP_FLOW_SENATE_GAP must be \"0\", \"1\", \"final2\" or \"multi\", not '", m, "'", call. = FALSE)
  m
}

.senate_rate_cache <- new.env(parent = emptyenv())

#' Senate rates per election, memoised for the life of the process (the files are tracked and fixed)
#' @param e Election label.
#' @param dir Directory of senate-four-order files.
#' @keywords internal
senate_onp_rates_cached <- function(e, dir = file.path(pkg_root(), "external", "reference", "upper-house", "derived")) {
  key <- paste(e, normalizePath(dir, mustWork = FALSE))
  if (is.null(.senate_rate_cache[[key]])) .senate_rate_cache[[key]] <- senate_onp_rates(e, dir = dir)
  .senate_rate_cache[[key]]
}

#' Survivor-conditioned Senate rates per election, memoised like [senate_onp_rates_cached()]
#' @param e Election label.
#' @param dir Directory of senate-four-order files.
#' @keywords internal
senate_cond_rates_cached <- function(e, dir = file.path(pkg_root(), "external", "reference", "upper-house", "derived")) {
  key <- paste("cond", e, normalizePath(dir, mustWork = FALSE))
  if (is.null(.senate_rate_cache[[key]])) .senate_rate_cache[[key]] <- senate_cond_rates(e, dir = dir)
  .senate_rate_cache[[key]]
}

#' Observed Senate-to-House gaps, one row per (earlier election, excluded class, cell type)
#'
#' @param hist Flow-feature rows (election, event_id, from, surv, to, votes) of elections BEFORE the target only.
#' @param dir Directory of senate-four-order files.
#' @param cond FALSE: the House split is compared with the pairwise Senate rate. TRUE (AUSPOL_ONP_FLOW_SENATE_COND):
#'   with the Senate rate conditioned on the same Labor / Greens survivors, House-vote-weighted over the cells pooled.
#' @return data.table election, from, type ("final2"/"multi"), r_house, r_sen, votes, n_excl, gap (logit).
#' @keywords internal
senate_house_gap_obs <- function(hist, dir = file.path(pkg_root(), "external", "reference", "upper-house", "derived"),
                                 cond = FALSE) {
  empty <- data.table::data.table(election = character(), from = character(), type = character(), r_house = numeric(),
                                  r_sen = numeric(), votes = numeric(), n_excl = integer(), gap = numeric())
  if (is.null(hist) || !nrow(hist)) return(empty)
  sv <- strsplit(hist$surv, "+", fixed = TRUE)
  has_onp <- vapply(sv, function(s) "ONP" %in% s, logical(1))
  has_coal <- vapply(sv, function(s) any(c("LNP", "NAT") %in% s), logical(1))
  sel <- has_onp & has_coal & !(hist$from %in% c("LNP", "NAT", "ONP"))
  if (!any(sel)) return(empty)
  H <- data.table::data.table(election = hist$election[sel], from = hist$from[sel], event_id = hist$event_id[sel],
                              type = ifelse(lengths(sv[sel]) == 2L, "final2", "multi"),
                              vx = hist$votes[sel] * (hist$to[sel] %in% c("LNP", "NAT")),
                              vo = hist$votes[sel] * (hist$to[sel] == "ONP"))
  if (cond) {   # the extra survivors the Senate file can rank (Labor, Greens); the Coalition is one Senate party
    H[, extra := vapply(sv[sel], function(s) senate_cond_extra(s, "LNP")$extra, "")]
  } else H[, extra := ""]
  A <- H[, list(vx = sum(vx), vo = sum(vo), n_excl = data.table::uniqueN(event_id)), by = c("election", "from", "type", "extra")]
  A <- A[A$vx + A$vo > 0]
  out <- list()
  for (el in unique(A$election)) {
    sen <- if (cond) senate_cond_rates_cached(el, dir = dir) else senate_onp_rates_cached(el, dir = dir)
    if (!nrow(sen)) next
    s1 <- sen[sen$x == "LNP"]
    a <- A[A$election == el]
    if (cond) {
      a[, r_sen := s1$r_sen[match(paste(a$from, a$extra), paste(s1$from, s1$extra))]]
      a <- a[!is.na(a$r_sen)]
      # one row per (election, class, type): the Senate rate weighted by the House votes of each survivor set pooled
      a <- a[, list(vx = sum(vx), vo = sum(vo), n_excl = sum(n_excl), r_sen = sum((vx + vo) * r_sen) / sum(vx + vo)),
             by = c("election", "from", "type")]
    } else {
      a[, extra := NULL]
      a[, r_sen := s1$r_sen[match(a$from, s1$from)]]
      a <- a[!is.na(a$r_sen)]
    }
    out[[length(out) + 1L]] <- a
  }
  if (!length(out)) return(empty)
  G <- data.table::rbindlist(out)
  G[, r_house := (vx + 0.5) / (vx + vo + 1)]   # same pseudo-count as the Senate rate: never exactly 0 or 1
  G[, votes := vx + vo]
  G[, gap := stats::qlogis(r_house) - stats::qlogis(r_sen)]
  G[, list(election, from, type, r_house, r_sen, votes, n_excl, gap)]
}

#' Partial-pooled Senate-to-House gap per (class, cell type)
#'
#' Within a type: class mean m_f over elections (one per election), se_f = s / sqrt(n_f) with s the pooled within-class
#' sd across elections (`s_prior` when no class has two elections), tau^2 = max(0, var(m_f) - mean(se_f^2)), type mean mu
#' precision-weighted, shrunk g_f = mu + tau^2 / (tau^2 + se_f^2) (m_f - mu).
#'
#' @param obs Output of [senate_house_gap_obs()].
#' @param s_prior Between-election sd (logit) used when no class has two elections.
#' @return data.table type, from, n_elec, m, se, g, mu, mu_se, elections; plus one row per type with from = "*" holding
#'   mu (the value for a class with no observation).
#' @keywords internal
senate_house_gap_fit <- function(obs, s_prior = 0.5) {
  if (!nrow(obs)) return(data.table::data.table(type = character(), from = character(), n_elec = integer(), m = numeric(),
                                                se = numeric(), g = numeric(), mu = numeric(), mu_se = numeric(), elections = character()))
  res <- list()
  for (ty in unique(obs$type)) {
    o <- obs[obs$type == ty]
    C <- o[, list(n_elec = .N, m = mean(gap), ss = sum((gap - mean(gap))^2),
                  elections = paste(sort(unique(election)), collapse = ",")), by = "from"]
    df <- sum(C$n_elec - 1L)
    s <- if (df > 0) sqrt(sum(C$ss) / df) else s_prior
    C[, se := s / sqrt(n_elec)]
    tau2 <- if (nrow(C) >= 2L) max(0, stats::var(C$m) - mean(C$se^2)) else 0
    wt <- 1 / (C$se^2 + tau2)
    mu <- sum(wt * C$m) / sum(wt); mu_se <- sqrt(1 / sum(wt))
    C[, g := mu + tau2 / (tau2 + se^2) * (m - mu)]
    C[, `:=`(type = ty, mu = mu, mu_se = mu_se, tau = sqrt(tau2), s = s)]
    res[[length(res) + 1L]] <- C[, list(type, from, n_elec, m, se, g, mu, mu_se, tau, s, elections)]
    res[[length(res) + 1L]] <- data.table::data.table(type = ty, from = "*", n_elec = length(unique(o$election)), m = NA_real_,
                                                      se = mu_se, g = mu, mu = mu, mu_se = mu_se, tau = sqrt(tau2), s = s,
                                                      elections = paste(sort(unique(o$election)), collapse = ","))
  }
  data.table::rbindlist(res)
}

#' Gap to add (logit) for one excluded class and cell type
#' @param fit Output of [senate_house_gap_fit()].
#' @param f_cls Excluded class.
#' @param ty "final2" or "multi".
#' @return The class's shrunk gap, else the type mean, else 0.
#' @keywords internal
senate_house_gap_for <- function(fit, f_cls, ty) {
  if (is.null(fit) || !nrow(fit)) return(0)
  j <- which(fit$type == ty & fit$from == f_cls)
  if (length(j)) return(fit$g[j[1]])
  j <- which(fit$type == ty & fit$from == "*")
  if (length(j)) fit$g[j[1]] else 0
}
