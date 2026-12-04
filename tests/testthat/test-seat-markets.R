test_that("summarise_correlated_seat_markets conserves government probabilities and detects seat correlation", {
  sh <- matrix(c(
    41, 39, 20,
    41, 39, 20,
    41, 39, 20
  ), nrow = 3, byrow = TRUE, dimnames = list(c("s1", "s2", "s3"), c("ALP", "LNP", "GRN")))
  fm <- build_flow_matrix(data.table::data.table(
    election = "x", seat = rep(c("a", "b"), each = 2), round = 1L,
    from = "GRN", to = c("ALP", "LNP", "ALP", "LNP"),
    votes = c(500, 500, 500, 500)), min_n = 1L)
  # Pure statewide swing -> seats are perfectly correlated!
  sim <- simulate_seat_contests(sh, fm, party_sd = c(ALP = 5, LNP = 5, GRN = 1),
                                seat_sd = 0, n_sims = 500, seed = 7)
  mkt <- summarise_correlated_seat_markets(sim, majority = 2L,
                                           party_thresholds = list(ALP = c(1L, 3L)))
  gov_sum <- sum(mkt$government$prob[mkt$government$market %in% c("ALP_majority", "Coalition_majority", "Hung_parliament")])
  expect_equal(gov_sum, 1.0, tolerance = 1e-12)
  expect_equal(nrow(mkt$thresholds), 2L)

  # Correlated 2-seat ALP sweep must have corr_ratio > 1.3 vs naive independent product
  combo <- price_seat_combo(sim, c(s1 = "ALP", s2 = "ALP"))
  expect_gt(combo$corr_ratio, 1.3)
  expect_equal(length(combo$hit_draws), 500L)
})
