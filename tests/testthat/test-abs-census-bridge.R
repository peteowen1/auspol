test_that("compute_candidate_fundraising_features is strictly causal and flags funded independents", {
  disc <- data.table::data.table(
    division = c("Kooyong", "Kooyong", "Kooyong", "Kooyong"),
    candidate_id = c("Teal_IND", "Paper_IND", "LIB", "Paper_IND"),
    date = as.Date(c("2025-04-01", "2025-04-01", "2025-04-01", "2025-06-01")),
    amount_aud = c(300000, 1500, 450000, 999999) # 2025-06-01 post-election MUST NOT leak!
  )
  out <- compute_candidate_fundraising_features(disc, asof_date = as.Date("2025-05-03"))
  teal  <- out[candidate_id == "Teal_IND"]
  paper <- out[candidate_id == "Paper_IND"]

  expect_equal(teal$total_spend_aud, 300000)
  expect_equal(teal$is_funded_ind, 1L)
  expect_equal(paper$total_spend_aud, 1500)
  expect_equal(paper$is_funded_ind, 0L)
  expect_equal(sum(out$seat_spend_share), 1.0, tolerance = 1e-12)
})

test_that("build_sa2_booth_demographic_priors computes exact population-weighted averages and z-scores", {
  cen <- data.table::data.table(
    sa2_code = c("201", "202"),
    median_income = c(120000, 60000),
    degree_pct = c(0.60, 0.20)
  )
  xw <- data.table::data.table(
    target_id = c("Booth_Rich", "Booth_Mix", "Booth_Mix"),
    sa2_code  = c("201", "201", "202"),
    weight    = c(100, 25, 75)
  )
  res <- build_sa2_booth_demographic_priors(cen, xw)
  br <- res[target_id == "Booth_Rich"]
  bm <- res[target_id == "Booth_Mix"]

  expect_equal(br$median_income, 120000)
  expect_equal(bm$median_income, 0.25 * 120000 + 0.75 * 60000)
  expect_equal(bm$degree_pct, 0.25 * 0.60 + 0.75 * 0.20)
  expect_gt(br$median_income_z, bm$median_income_z)
})
