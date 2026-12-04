#' Coherent Joint Multi-Seat & Derivative Election Market Pricing
#'
#' Prices correlated Australian election derivative markets directly from the
#' joint Monte Carlo draws of [simulate_seat_contests()]: government formation
#' (majority / hung parliament), party seat-count bands, and correlated
#' multi-seat combo/sweep probabilities (with exact correlation lift over
#' independent marginals).
#'
#' @name seat-markets
NULL

#' Summarise government formation and party seat-count markets from joint draws
#'
#' @param sim Output list from [simulate_seat_contests()] containing `totals`
#'   (`n_sims x K` integer seat-count matrix).
#' @param majority Integer seat threshold for outright majority (default
#'   `floor(n_seats / 2) + 1L`).
#' @param party_thresholds Optional named list of integer cutoffs per party
#'   for `P(seats >= k)` pricing (e.g. `list(ONP = c(1L, 3L, 5L), GRN = c(3L, 5L))`).
#' @return A list with `government` (`data.frame` of majority/hung/plurality
#'   probabilities), `party_summary` (mean, median, 5-95% intervals), and
#'   `thresholds` (`data.frame` of `P(seats >= k)` if requested).
#' @export
summarise_correlated_seat_markets <- function(sim,
                                              majority = NULL,
                                              party_thresholds = NULL) {
  tot <- as.matrix(sim$totals)
  if (nrow(tot) == 0L || ncol(tot) == 0L) stop("sim$totals must be non-empty.", call. = FALSE)
  parties <- colnames(tot)
  n_sims <- nrow(tot)
  n_seats <- as.integer(round(stats::median(rowSums(tot))))
  maj <- if (is.null(majority)) as.integer(floor(n_seats / 2) + 1L) else as.integer(majority)

  get_col <- function(p) if (p %in% parties) as.numeric(tot[, p]) else rep(0.0, n_sims)
  alp <- get_col("ALP")
  lnp <- get_col("LNP") + get_col("NAT")
  xb  <- rowSums(tot) - alp - lnp

  gov <- data.frame(
    market = c("ALP_majority", "Coalition_majority", "Hung_parliament",
               "ALP_plurality", "Coalition_plurality", "ALP_or_tied_most"),
    prob = c(
      mean(alp >= maj),
      mean(lnp >= maj),
      mean(alp < maj & lnp < maj),
      mean(alp > lnp),
      mean(lnp > alp),
      mean(alp >= lnp)
    ),
    stringsAsFactors = FALSE
  )

  ps_rows <- lapply(parties, function(p) {
    v <- as.numeric(tot[, p])
    qs <- unname(stats::quantile(v, probs = c(0.05, 0.25, 0.50, 0.75, 0.95), names = FALSE))
    data.frame(
      party = p, mean = mean(v), sd = stats::sd(v),
      q05 = qs[1], q25 = qs[2], q50 = qs[3], q75 = qs[4], q95 = qs[5],
      p_at_least_1 = mean(v >= 1),
      stringsAsFactors = FALSE
    )
  })
  party_summary <- do.call(rbind, ps_rows)
  party_summary <- rbind(
    party_summary,
    data.frame(
      party = "CROSSBENCH", mean = mean(xb), sd = stats::sd(xb),
      q05 = unname(stats::quantile(xb, 0.05)), q25 = unname(stats::quantile(xb, 0.25)),
      q50 = unname(stats::quantile(xb, 0.50)), q75 = unname(stats::quantile(xb, 0.75)),
      q95 = unname(stats::quantile(xb, 0.95)), p_at_least_1 = mean(xb >= 1),
      stringsAsFactors = FALSE
    )
  )

  thresh_df <- NULL
  if (!is.null(party_thresholds) && length(party_thresholds) > 0L) {
    t_rows <- list()
    for (p in names(party_thresholds)) {
      v <- if (identical(p, "CROSSBENCH")) xb else if (identical(p, "COALITION")) lnp else get_col(p)
      for (k in as.integer(party_thresholds[[p]])) {
        t_rows[[length(t_rows) + 1L]] <- data.frame(
          party = p, threshold = k, p_ge = mean(v >= k), p_lt = mean(v < k),
          stringsAsFactors = FALSE
        )
      }
    }
    thresh_df <- do.call(rbind, t_rows)
  }

  list(n_sims = n_sims, n_seats = n_seats, majority = maj,
       government = gov, party_summary = party_summary, thresholds = thresh_df)
}

#' Price a correlated multi-seat combo / sweep directly from joint draws
#'
#' Computes the exact joint probability that every specified seat is won by its
#' target party simultaneously (`P(all)`), alongside the naive independent
#' marginal product (`P_indep`) and their correlation ratio (`P_joint / P_indep`).
#'
#' @param sim Output list from [simulate_seat_contests()] with `tcp_winner`
#'   (`n_sims x n_seats` matrix).
#' @param targets Named character vector `c(SeatA = "ALP", SeatB = "GRN", ...)`.
#' @return A list with `p_joint`, `p_indep`, `corr_ratio`, `marginals`, and
#'   `hit_draws` (logical vector of length `n_sims`).
#' @export
price_seat_combo <- function(sim, targets) {
  if (is.null(names(targets)) || length(targets) == 0L) {
    stop("targets must be a non-empty named character vector c(seat = party).", call. = FALSE)
  }
  wmat <- sim$tcp_winner
  if (is.null(wmat) || !is.matrix(wmat)) stop("sim$tcp_winner matrix is required.", call. = FALSE)
  seats <- names(targets)
  miss <- setdiff(seats, colnames(wmat))
  if (length(miss) > 0L) stop("Seat(s) not found in sim$tcp_winner: ", paste(miss, collapse = ", "), call. = FALSE)

  n_sims <- nrow(wmat)
  hit <- rep(TRUE, n_sims)
  margs <- numeric(length(seats))
  names(margs) <- seats
  for (i in seq_along(seats)) {
    ok_i <- !is.na(wmat[, seats[i]]) & (wmat[, seats[i]] == unname(targets[i]))
    margs[i] <- mean(ok_i)
    hit <- hit & ok_i
  }
  p_joint <- mean(hit)
  p_indep <- prod(margs)
  list(
    p_joint = p_joint,
    p_indep = p_indep,
    corr_ratio = if (p_indep > 0) p_joint / p_indep else NA_real_,
    marginals = margs,
    hit_draws = hit
  )
}
