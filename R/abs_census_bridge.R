#' ABS Census SA1/SA2 Demographic Crosswalk & AEC Candidate Fundraising Priors
#'
#' Strictly-causal pre-election geographic & campaign-strength priors for
#' `auspol`:
#' \enumerate{
#'   \item [compute_candidate_fundraising_features()]: quantifies strictly-causal
#'     (`date <= asof_date`) AEC / state disclosure fundraising & Meta Ad Library
#'     spend per candidate/seat — separating genuine well-funded Teal/IND
#'     campaigns from zero-budget paper independents.
#'   \item [build_sa2_booth_demographic_priors()]: aggregates ABS Census SA1/SA2
#'     socioeconomic indicators (`median_income`, `mortgage_stress_pct`,
#'     `degree_pct`, `non_english_pct`) to booth and electorate division levels
#'     for spatial priors and election-night non-random booth correction.
#' }
#'
#' @name abs-census-bridge
NULL

#' Compute strictly-causal candidate fundraising & ad-spend campaign features
#'
#' @param disclosures Data frame / `data.table` with `division`, `candidate_id`
#'   (or `party`), `date`, and `amount_aud` (donations or Meta Ad Library spend).
#' @param asof_date Election or forecast cutoff date (`date <= asof_date`).
#' @param funded_ind_threshold Minimum AUD spend/donations to flag a serious
#'   independent campaign (`is_funded_ind`, default `50000`).
#' @return A `data.table` keyed by `(division, candidate_id)` with
#'   `total_spend_aud`, `log_spend`, `seat_spend_share`, and `is_funded_ind`.
#' @export
compute_candidate_fundraising_features <- function(disclosures,
                                                   asof_date = Sys.Date(),
                                                   funded_ind_threshold = 50000) {
  asof <- as.Date(asof_date)
  dt <- data.table::copy(data.table::as.data.table(disclosures))
  if (nrow(dt) == 0L) return(data.table::data.table())
  if (!"candidate_id" %in% names(dt) && "party" %in% names(dt)) {
    data.table::setnames(dt, "party", "candidate_id")
  }
  dt[, date := as.Date(date)]
  dt <- dt[!is.na(date) & date <= asof & is.finite(amount_aud) & amount_aud > 0]
  if (nrow(dt) == 0L) return(data.table::data.table())

  agg <- dt[, .(
    total_spend_aud = sum(as.numeric(amount_aud)),
    n_disclosures = .N
  ), by = .(division, candidate_id)]
  agg[, seat_total_aud := sum(total_spend_aud), by = division]
  agg[, `:=`(
    log_spend = log1p(total_spend_aud / 1000.0),
    seat_spend_share = data.table::fifelse(seat_total_aud > 0, total_spend_aud / seat_total_aud, 0.0),
    is_funded_ind = as.integer(total_spend_aud >= as.numeric(funded_ind_threshold))
  )]
  agg[, .(division, candidate_id, total_spend_aud, log_spend, seat_spend_share, is_funded_ind, n_disclosures)][]
}

#' Aggregate ABS SA1/SA2 Census demographics to booth or electorate level
#'
#' Performs population-weighted aggregation of ABS Census covariates across a
#' booth-to-SA2 (or division-to-SA2) crosswalk, plus standardised z-scores for
#' hierarchical spatial swing and Teal/ONP/Greens propensity models.
#'
#' @param sa2_census Data frame / `data.table` keyed by `sa2_code` with numeric
#'   demographic columns (e.g. `median_income`, `mortgage_stress_pct`,
#'   `degree_pct`, `non_english_pct`).
#' @param crosswalk Data frame / `data.table` mapping `target_id` (booth or
#'   division) to `sa2_code` with positive numeric `weight` (e.g. enrolled voters
#'   or population overlap).
#' @param cols Character vector of demographic columns to aggregate (defaults to
#'   all numeric non-key columns in `sa2_census`).
#' @return A `data.table` keyed by `target_id` with weighted averages and
#'   cross-sectional `_z` z-scores.
#' @export
build_sa2_booth_demographic_priors <- function(sa2_census, crosswalk, cols = NULL) {
  cen <- data.table::as.data.table(sa2_census)
  xw  <- data.table::copy(data.table::as.data.table(crosswalk))
  if (nrow(cen) == 0L || nrow(xw) == 0L) return(data.table::data.table())

  if (is.null(cols)) {
    cols <- setdiff(names(cen)[vapply(cen, is.numeric, logical(1L))], "sa2_code")
  }
  cols <- intersect(cols, names(cen))
  if (length(cols) == 0L) stop("No numeric demographic columns found.", call. = FALSE)

  xw[, `:=`(sa2_code = as.character(sa2_code), weight = pmax(0.0, as.numeric(weight)))]
  cen_use <- data.table::copy(cen[, c("sa2_code", cols), with = FALSE])
  cen_use[, sa2_code := as.character(sa2_code)]

  m <- merge(xw[weight > 0], cen_use, by = "sa2_code", all.x = FALSE)
  if (nrow(m) == 0L) return(data.table::data.table())

  out <- m[, lapply(.SD, function(v) {
    ok <- is.finite(v)
    if (!any(ok)) NA_real_ else stats::weighted.mean(v[ok], weight[ok])
  }), by = target_id, .SDcols = cols]

  for (cc in cols) {
    v <- out[[cc]]
    sd_v <- stats::sd(v, na.rm = TRUE)
    mu_v <- mean(v, na.rm = TRUE)
    z <- if (is.finite(sd_v) && sd_v > 1e-12) (v - mu_v) / sd_v else rep(0.0, length(v))
    out[, paste0(cc, "_z") := z]
  }
  out[]
}
