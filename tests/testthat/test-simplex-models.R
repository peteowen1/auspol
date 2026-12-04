test_that("fit_primary_simplex_xgb outputs exact sum-to-100 positive primary shares", {
  skip_if_not_installed("xgboost")
  set.seed(42)
  n_seats <- 40L
  parties <- c("ALP", "LNP", "GRN", "IND")
  seat_key <- rep(sprintf("s%02d", seq_len(n_seats)), each = length(parties))
  party <- rep(parties, times = n_seats)
  base_pred <- rep(c(38, 36, 14, 12), times = n_seats) + rnorm(n_seats * 4L, 0, 3)
  base_pred <- pmax(1, base_pred)
  X <- cbind(
    base_pred = base_pred,
    is_alp = as.numeric(party == "ALP"),
    is_lnp = as.numeric(party == "LNP"),
    is_grn = as.numeric(party == "GRN"),
    feat = rnorm(length(base_pred))
  )
  # Generate true shares on simplex with positive lift on feat
  gid <- as.integer(factor(seat_key))
  z_true <- log(base_pred) + 0.25 * X[, "feat"]
  y <- 100 * auspol:::.auspol_group_softmax(z_true, gid)

  fit <- fit_primary_simplex_xgb(X, y, base_pred, seat_key, loss = "simplex_mse",
                                 seeds = 42L, nrounds = 30L, nthread = 2L)
  pr <- predict_primary_simplex_xgb(fit, X, base_pred, seat_key)

  expect_equal(length(pr), length(y))
  expect_true(all(pr > 0))
  seat_sums <- as.numeric(rowsum(pr, gid))
  expect_true(all(abs(seat_sums - 100) < 1e-6))
  expect_lt(sqrt(mean((pr - y)^2)), sqrt(mean((base_pred - y)^2)))
})

test_that("compute_eb_flow_prior and fit_flow_simplex_xgb sum to 1 per event", {
  skip_if_not_installed("xgboost")
  set.seed(7)
  n_ev <- 50L
  ev <- rep(sprintf("e%02d", seq_len(n_ev)), each = 3L)
  cr <- rep(c(0.60, 0.30, 0.10), times = n_ev)
  cn <- rep(c(20, 20, 20), times = n_ev)
  pr_p <- rep(c(0.55, 0.30, 0.15), times = n_ev)
  pn <- rep(c(50, 50, 50), times = n_ev)
  eb <- compute_eb_flow_prior(cr, cn, pr_p, pn, n_survivors = 3L, event_id = ev)
  gid <- as.integer(factor(ev))
  expect_true(all(abs(as.numeric(rowsum(eb, gid)) - 1.0) < 1e-9))

  X <- cbind(eb = eb, to_prim = rnorm(length(eb), 30, 8), feat = rnorm(length(eb)))
  y <- auspol:::.auspol_group_softmax(log(eb) + 0.3 * X[, "feat"], gid)

  fit <- fit_flow_simplex_xgb(X, y, eb, ev, seeds = 42L, nrounds = 30L, min_child_weight = 1, nthread = 2L)
  pf <- predict_flow_simplex_xgb(fit, X, eb, ev)
  expect_true(all(pf > 0 & pf < 1))
  expect_true(all(abs(as.numeric(rowsum(pf, gid)) - 1.0) < 1e-6))
  expect_lt(sqrt(mean((pf - y)^2)), sqrt(mean((eb - y)^2)))
})

test_that("apply_standing_tail_floor protects 3rd-place emergences and zeros non-standing parties", {
  P <- rbind(
    c(1.0, 0.0, 0.0, 0.0),
    c(0.55, 0.45, 0.0, 0.0)
  )
  S <- rbind(
    c(60, 30, 10, 0),
    c(40, 38, 22, 0)
  )
  out <- apply_standing_tail_floor(P, S, eps_stand = 0.002)
  expect_true(all(abs(rowSums(out) - 1.0) < 1e-12))
  # Non-standing 4th party gets exact 0
  expect_equal(out[, 4], c(0, 0))
  # Standing 3rd-place candidate gets positive emergence tail probability (never 0.00000!)
  expect_gt(out[1, 3], 0)
  expect_gt(out[2, 3], 0)
  # Safe seat is NOT capped down to 0.995 (stays > 0.998!)
  expect_gt(out[1, 1], 0.998)
})

test_that("draw_correlated_flow_shocks matches target marginal SD and cross-seat correlation", {
  sh <- draw_correlated_flow_shocks(n_sims = 8000L, n_seats = 20L, flow_sd = 6.0, rho = 0.50, seed = 123L)
  expect_equal(dim(sh), c(8000L, 20L))
  expect_equal(mean(apply(sh, 2L, sd)), 6.0, tolerance = 0.25)
  cm <- stats::cor(sh)
  off_diag <- cm[upper.tri(cm)]
  expect_equal(mean(off_diag), 0.50, tolerance = 0.04)
})
