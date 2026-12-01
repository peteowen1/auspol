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
