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
  d <- election_dates()
  td <- d[[target_election]]
  prior <- names(.SENATE_FED)[as.Date(unname(d[names(.SENATE_FED)])) < td]
  if (!length(prior)) return(empty)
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
  if (!length(states)) return(empty)
  B <- B[B$state %in% keep_st]
  B <- B[!(is.na(B$pc) & is.na(B$po))]
  B[, coal_first := !is.na(pc) & (is.na(po) | pc < po)]
  R <- B[!B$from %in% c("LNP", "NAT", "ONP"), list(r_sen = (sum(n * coal_first) + 0.5) / (sum(n) + 1), ballots = sum(n)), by = "from"]   # +0.5/+1: a thin class can never pin the split at exactly 0 or 1 (review nit)
  out <- data.table::rbindlist(list(data.table::copy(R)[, x := "LNP"], data.table::copy(R)[, x := "NAT"]))
  out[, `:=`(senate = sen, state = paste(states, collapse = "+"))]
  out[, list(from, x, r_sen, ballots, senate, state)]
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

#' Observed Senate-to-House gaps, one row per (earlier election, excluded class, cell type)
#'
#' @param hist Flow-feature rows (election, event_id, from, surv, to, votes) of elections BEFORE the target only.
#' @param dir Directory of senate-four-order files.
#' @return data.table election, from, type ("final2"/"multi"), r_house, r_sen, votes, n_excl, gap (logit).
#' @keywords internal
senate_house_gap_obs <- function(hist, dir = file.path(pkg_root(), "external", "reference", "upper-house", "derived")) {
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
  A <- H[, list(vx = sum(vx), vo = sum(vo), n_excl = data.table::uniqueN(event_id)), by = c("election", "from", "type")]
  A <- A[A$vx + A$vo > 0]
  out <- list()
  for (el in unique(A$election)) {
    sen <- senate_onp_rates_cached(el, dir = dir)
    if (!nrow(sen)) next
    s1 <- sen[sen$x == "LNP"]
    a <- A[A$election == el]
    a[, r_sen := s1$r_sen[match(a$from, s1$from)]]
    out[[length(out) + 1L]] <- a[!is.na(a$r_sen)]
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
