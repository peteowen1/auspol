#' NSW Optional Preferential Voting (OPV) exhaustion rates for live & backtest runs
#'
#' Shared helper extracted from `scripts/backtest_candidate_nsw.R` so live
#' `nsw2027` forecasts (`scripts/fit_seats_full.R`), `night-state-nsw-*.rds`
#' dumps, and the live election-night runner (`R/night_runner.R`) all use the
#' exact same time-forward measured exhaustion vector (`output/nsw-exhaust-measured.csv`).
#'
#' For non-NSW elections (compulsory preferential voting), returns `0`.
#'
#' @param target Election label (e.g. `"nsw2027"`, `"nsw2023"`, `"vic2026"`).
#' @param shares_cols Character vector of party-class column names in `shares`.
#' @param measured_path Path to `output/nsw-exhaust-measured.csv`.
#' @return Named numeric vector of per-class exhaustion rates in percent (0-100),
#'   or scalar `0` when exhaustion is disabled or not applicable.
#' @export
nsw_exhaust_rates <- function(target, shares_cols, measured_path = file.path("output", "nsw-exhaust-measured.csv")) {
  if (!is.character(target) || length(target) != 1L || !grepl("^nsw[0-9]{4}$", target)) return(0)
  if (!identical(Sys.getenv("AUSPOL_NSW_EXHAUST", "1"), "1")) return(0)

  src_mode <- Sys.getenv("AUSPOL_NSW_EXHAUST_SRC", "measured")
  ex <- 0
  if (identical(src_mode, "measured") && file.exists(measured_path)) {
    m <- data.table::fread(measured_path, showProgress = FALSE)
    m_el <- unique(m$election)
    m_prior <- m_el[elections_before(m_el, target)]
    if (length(m_prior)) {
      ed <- election_dates()
      src <- m_prior[which.max(vapply(m_prior, function(e) as.numeric(ed[[e]]), 0))]
      ms <- m[m$election == src]
      mr <- stats::setNames(ms$rate, ms$cls)
      pick <- function(k) {
        if (!is.na(mr[k])) unname(mr[k])
        else if (!is.na(mr["OTH_RIGHT"])) unname(mr["OTH_RIGHT"])
        else if (!is.na(mr["OTH"])) unname(mr["OTH"])
        else 0
      }
      ex <- vapply(c("ALP", "LNP", "GRN", "ONP", "OTH_RIGHT", "OTH", "IND"), pick, 0)
      if (identical(Sys.getenv("AUSPOL_NSW_EXHAUST_MEAS_MAJORS", "0"), "0")) {
        ex[c("ALP", "LNP")] <- 0
      }
      message(sprintf("NXE1 %s OPV exhaust rates measured from %s (%s)", target, src,
                      paste(sprintf("%s=%.1f%%", names(ex), ex), collapse = " ")))
    }
  }

  if (is.numeric(ex) && !is.null(names(ex))) {
    keep_cols <- intersect(names(ex), shares_cols)
    if (!length(keep_cols)) return(0)
    ex <- ex[keep_cols]
    if (all(ex == 0)) return(0)
  }
  ex
}

#' Check whether an election uses Optional Preferential Voting (OPV)
#'
#' @param pair Election label (e.g. `"nsw2027"`, `"nsw2023"`, `"vic2026"`).
#' @return Logical scalar (`TRUE` for NSW state elections).
#' @export
is_opv_election <- function(pair) {
  is.character(pair) && length(pair) == 1L && grepl("^nsw[0-9]{4}$", tolower(pair))
}
