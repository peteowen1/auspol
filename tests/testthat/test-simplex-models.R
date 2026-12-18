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

test_that("save/load helpers preserve exact predictions for primary and flow simplex models", {
  skip_if_not_installed("xgboost")
  td <- tempfile("simplex_io_")
  dir.create(td)
  on.exit(unlink(td, recursive = TRUE), add = TRUE)

  # Primary round-trip
  set.seed(11)
  n_s <- 25L; pts <- c("ALP", "LNP", "GRN", "ONP")
  sk <- rep(sprintf("s%02d", seq_len(n_s)), each = 4L)
  bp <- pmax(1, rep(c(35, 35, 15, 15), times = n_s) + rnorm(n_s * 4L, 0, 2))
  Xp <- cbind(base_pred = bp, x1 = rnorm(length(bp)))
  gid <- as.integer(factor(sk))
  yp <- 100 * auspol:::.auspol_group_softmax(log(bp) + 0.15 * Xp[, "x1"], gid)
  fp <- fit_primary_simplex_xgb(Xp, yp, bp, sk, seeds = c(1L, 2L), nrounds = 15L, nthread = 2L)
  p1 <- predict_primary_simplex_xgb(fp, Xp, bp, sk)
  pref_p <- file.path(td, "prim_sm")
  save_primary_simplex_xgb(fp, pref_p)
  fp2 <- load_primary_simplex_xgb(pref_p)
  p2 <- predict_primary_simplex_xgb(fp2, Xp, bp, sk)
  expect_equal(p1, p2, tolerance = 1e-6)

  # Flow round-trip
  n_ev <- 30L
  ev <- rep(sprintf("e%02d", seq_len(n_ev)), each = 3L)
  eb <- compute_eb_flow_prior(rep(c(0.5, 0.3, 0.2), n_ev), rep(10, 3L * n_ev),
                              rep(c(0.5, 0.3, 0.2), n_ev), rep(40, 3L * n_ev), 3L, ev)
  Xf <- cbind(eb = eb, x1 = rnorm(length(eb)))
  yf <- auspol:::.auspol_group_softmax(log(eb) + 0.2 * Xf[, "x1"], as.integer(factor(ev)))
  ff <- fit_flow_simplex_xgb(Xf, yf, eb, ev, seeds = c(3L, 4L), nrounds = 15L, min_child_weight = 1, nthread = 2L)
  q1 <- predict_flow_simplex_xgb(ff, Xf, eb, ev)
  pref_f <- file.path(td, "flow_sm")
  save_flow_simplex_xgb(ff, pref_f)
  ff2 <- load_flow_simplex_xgb(pref_f)
  q2 <- predict_flow_simplex_xgb(ff2, Xf, eb, ev)
  expect_equal(q1, q2, tolerance = 1e-6)
})

test_that("add_seat_context_features builds exact cross-party seat context without reordering", {
  dt <- data.table::data.table(
    pair = c(rep("vic2026", 10L)),
    seat = c(rep("Inner", 5L), rep("Outer", 5L)),
    party = rep(c("ALP", "LNP", "GRN", "ONP", "IND"), 2L),
    base_pred = c(25, 35, 32, 8, 0, 22, 34, 10, 34, 0),
    seat_prev_pcv = c(30, 38, 22, 2, 8, 28, 42, 6, 12, 12),
    level_prev = rep(c(37, 35, 11, 1, 5), 2L),
    level_pred = rep(c(20, 36, 15, 20, 5), 2L)
  )
  orig_order <- paste(dt$seat, dt$party)
  dt <- add_seat_context_features(dt, group_col = "pair")
  expect_true(all(SEAT_CTX_COLS %in% names(dt)))
  expect_identical(paste(dt$seat, dt$party), orig_order)
  # Inner seat: ONP base = 8, state ONP pred = 20 => dev = -12; GRN base = 32; ALP swing = -17; IND prev = 8; LNP prev = 38
  expect_equal(dt$seat_onp_base[1:5], rep(8, 5L))
  expect_equal(dt$seat_onp_dev[1:5], rep(-12, 5L))
  expect_equal(dt$state_onp_surge[1:5], rep(19, 5L))
  expect_equal(dt$seat_grn_base[1:5], rep(32, 5L))
  expect_equal(dt$seat_alp_base[1:5], rep(25, 5L))
  expect_equal(dt$state_alp_swing[1:5], rep(-17, 5L))
  expect_equal(dt$state_lnp_swing[1:5], rep(1, 5L))
  expect_equal(dt$seat_ind_prev[1:5], rep(8, 5L))
  expect_equal(dt$seat_lnp_prev[1:5], rep(38, 5L))
  # Outer seat: ONP base = 34, dev = +14, IND prev = 12, LNP prev = 42
  expect_equal(dt$seat_onp_base[6:10], rep(34, 5L))
  expect_equal(dt$seat_onp_dev[6:10], rep(14, 5L))
  expect_equal(dt$seat_ind_prev[6:10], rep(12, 5L))
  expect_equal(dt$seat_lnp_prev[6:10], rep(42, 5L))
  # prop_base_diff: Inner ALP = 30 * (20/37) - 25; ONP has level_prev = 1 -> safe 0 fallback
  expect_equal(dt$prop_base_diff[1], 30 * (20 / 37) - 25, tolerance = 1e-8)
  expect_equal(dt$prop_base_diff[4], 0)
  # Single-election mode (group_col = NULL) matches identical values
  dt2 <- data.table::copy(dt[, .(seat, party, base_pred, seat_prev_pcv, level_prev, level_pred)])
  dt2 <- add_seat_context_features(dt2, group_col = NULL)
  for (cc in SEAT_CTX_COLS) expect_equal(dt2[[cc]], dt[[cc]])
})

test_that("fit_primary_lnp_ridge trains strictly on LNP rows and round-trips through JSON", {
  set.seed(123)
  n <- 160L
  X <- cbind(f1 = rnorm(n), f2 = rnorm(n), f3 = rnorm(n))
  X[c(3, 15), 2] <- NA_real_
  party <- rep(c("LNP", "ALP"), each = n / 2L)
  base_pred <- rep(35, n)
  # True LNP residual depends positively on f1 and negatively on f2; ALP has opposite sign (must be ignored!)
  y <- base_pred + ifelse(party == "LNP", 2.5 * X[, "f1"] - 1.5 * ifelse(is.na(X[, "f2"]), 0, X[, "f2"]), -5 * X[, "f1"]) + rnorm(n, sd = 0.2)
  fit <- fit_primary_lnp_ridge(X, y, base_pred, party, weights = rep(1, n), lambda = 10)
  expect_equal(fit$n_train, n / 2L)
  expect_true(fit$beta[2] > 1.5)
  expect_true(fit$beta[3] < -0.5)
  p1 <- predict_primary_lnp_ridge(fit, X[1:20, ], base_pred[1:20])
  expect_true(all(is.finite(p1)) && all(p1 >= 0))
  # JSON save/load exact parity (including column reordering)
  jf <- tempfile(fileext = ".json")
  on.exit(unlink(jf), add = TRUE)
  save_primary_lnp_ridge(fit, jf)
  fit2 <- load_primary_lnp_ridge(jf)
  p2 <- predict_primary_lnp_ridge(fit2, X[1:20, c("f3", "f1", "f2")], base_pred[1:20])
  expect_equal(p1, p2, tolerance = 1e-8)
})

test_that("add_census_z_features z-scores strictly within pair without reordering", {
  cf <- tempfile(fileext = ".csv")
  on.exit(unlink(cf), add = TRUE)
  utils::write.csv(data.frame(
    pair = c("p1", "p1", "p1", "p2", "p2", "p2"),
    seat = c("Seat A", "Seat B", "Seat C", "Seat A", "Seat B", "Seat C"),
    yr12_pct = c(40, 50, 60, 70, 80, 90),
    over55_pct = c(20, 30, 40, 25, 35, 45),
    born_aus_pct = c(60, 70, 80, 50, 60, 70)
  ), cf, row.names = FALSE)

  dt <- data.table::data.table(
    pair = c("p1", "p1", "p1", "p2", "p2", "p2", "p1"),
    seat = c("Seat C", "Seat A", "Seat B", "Seat A", "Seat B", "Seat C", "Unknown Seat"),
    party = c("ALP", "ALP", "LNP", "ALP", "LNP", "GRN", "IND")
  )
  orig_order <- paste(dt$pair, dt$seat, dt$party)
  dt <- add_census_z_features(dt, group_col = "pair", mode = "top3", census_path = cf)
  expect_true(all(CENSUS_Z_TOP3_COLS %in% names(dt)))
  expect_identical(paste(dt$pair, dt$seat, dt$party), orig_order)
  # Exact z-scores: (-1, 0, +1) for (40, 50, 60) and IDENTICAL for shifted (70, 80, 90) -> zero drift!
  expect_equal(dt$z_yr12[1:3], c(1, -1, 0), tolerance = 1e-8)
  expect_equal(dt$z_yr12[4:6], c(-1, 0, 1), tolerance = 1e-8)
  expect_true(is.na(dt$z_yr12[7]))

  # Single-election serving mode (group_col = NULL, target_pair = "p2")
  dt_live <- data.table::data.table(seat = c("Seat A", "Seat B", "Seat C"), party = c("ALP", "LNP", "GRN"))
  dt_live <- add_census_z_features(dt_live, group_col = NULL, target_pair = "p2", mode = "top3", census_path = cf)
  expect_equal(dt_live$z_yr12, c(-1, 0, 1), tolerance = 1e-8)
})

test_that("save/load_flow_simplex_xgb preserves pl_prior_w and pl_prior feature cleanly", {
  set.seed(11)
  n_ev <- 30L
  ev <- rep(paste0("ev", seq_len(n_ev)), each = 2L)
  X <- cbind(x1 = stats::rnorm(2L * n_ev), pl_prior = rep(c(0.7, 0.3), n_ev))
  eb <- rep(c(0.6, 0.4), n_ev)
  pr <- 0.5 * eb + 0.5 * X[, "pl_prior"]
  y <- rep(c(0.72, 0.28), n_ev)
  m <- fit_flow_simplex_xgb(X, y, pr, ev, seeds = 42L, nrounds = 15L, nthread = 1L, pl_prior_w = 0.50)
  pref <- tempfile("flow_sm_pl_")
  save_flow_simplex_xgb(m, pref)
  m2 <- load_flow_simplex_xgb(pref)
  expect_equal(m2$pl_prior_w, 0.50)
  expect_true("pl_prior" %in% m2$feat_cols)
  expect_equal(predict_flow_simplex_xgb(m, X, pr, ev), predict_flow_simplex_xgb(m2, X, pr, ev), tolerance = 1e-6)
})
