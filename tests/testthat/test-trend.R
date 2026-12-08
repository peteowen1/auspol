# Synthetic-data recovery: the trend model must recover a known latent path
# and known house effects from data it generated itself.
# (make_synthetic lives in helper-synthetic.R, shared with test-hyperpars.R)

test_that("fit_trend recovers latent path and house effects from synthetic data", {
  syn <- make_synthetic()
  fit <- fit_trend(syn$polls, "ALP", prior_result = 35, scale = "points")

  # Latent path recovered within half a point on average
  est <- fit$trend$mean[match(syn$dates, fit$trend$date)]
  mae <- mean(abs(est - syn$latent), na.rm = TRUE)
  expect_lt(mae, 0.5)

  # House effects recovered to within ~0.5 pts (relative to their mean,
  # since the model centres them via soft sum-to-zero)
  he <- fit$house_effects
  truth <- syn$house[he$firm] - mean(syn$house)
  expect_lt(max(abs(he$effect - truth)), 0.6)

  # 95% band covers the truth close to nominally (allow 85%+)
  lo <- fit$trend$lo95[match(syn$dates, fit$trend$date)]
  hi <- fit$trend$hi95[match(syn$dates, fit$trend$date)]
  coverage <- mean(syn$latent >= lo & syn$latent <= hi, na.rm = TRUE)
  expect_gt(coverage, 0.85)
})

test_that("fit_trend errors on too few polls", {
  syn <- make_synthetic(n_polls = 4)
  expect_error(fit_trend(syn$polls, "ALP", scale = "points"), "not enough")
})

test_that("AUSPOL_TREND_SZC=recent downweights dormant early-cycle firms in the sum-to-zero centre", {
  syn <- make_synthetic(n_polls = 45)
  early_dates <- seq(min(syn$dates), min(syn$dates) + 57, length.out = 20L)
  early_alp <- syn$latent[match(as.Date(early_dates), syn$dates)] + 8
  p_all <- wrap_polls(
    c(syn$polls$date, as.Date(early_dates)),
    c(syn$polls$firm, rep("EarlyBiased", 20L)),
    c(syn$polls$ALP, early_alp),
    T_days = 400
  )
  fit_polls <- withr::with_envvar(c(AUSPOL_TREND_SZC = "polls"), fit_trend(p_all, "ALP", prior_result = 35, scale = "points"))
  fit_recent <- withr::with_envvar(c(AUSPOL_TREND_SZC = "recent"), fit_trend(p_all, "ALP", prior_result = 35, scale = "points"))
  truth_end <- tail(syn$latent, 1)
  err_polls <- abs(tail(fit_polls$trend$mean, 1) - truth_end)
  err_recent <- abs(tail(fit_recent$trend$mean, 1) - truth_end)
  # Recency-weighted SZC prevents the dormant early-cycle firm from dragging the late-campaign level
  expect_lt(err_recent, err_polls)
})
