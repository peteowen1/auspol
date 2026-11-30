test_that("flow_census_orient puts the more-left class first and refuses same-class pairs", {
  o <- flow_census_orient(c("LNP", "ALP", "IND", "ALP", "XYZ"), c("ALP", "GRN", "IND", "ONP", "ALP"))
  expect_equal(o$pairing, c("ALP|LNP", "GRN|ALP", NA, "ALP|ONP", NA))
  expect_equal(o$a_is_left, c(FALSE, FALSE, FALSE, TRUE, FALSE))
})

test_that("flow_census_nearest finds the nearest booth", {
  expect_equal(flow_census_nearest(c(0, 10, 4.9), c(0, 0, 0), c(0, 10), c(0, 0), chunk = 2L), c(1L, 2L, 1L))
})

test_that("flow_census_profile sums numerators and bases over the catchment", {
  cen <- data.table::data.table(n = c(1, 3, 5), b = c(10, 10, 10))
  M <- flow_census_profile(cen, c(1L, 1L, 3L), 3L, list(s = c("n", "b")))
  expect_equal(M[, "s"], c(0.2, NA, 0.5))
  expect_equal(attr(M, "n_sa1"), c(2L, 0L, 1L))
})

# Simulated booths with a KNOWN Census slope: one excluded class (GRN) whose flow to the left candidate rises
# with feature 1 and does not depend on feature 2, two other classes with flat flows, seat quirks on top.
sim_booths <- function(n = 3000L, seed = 1L, beta = c(0.8, 0)) {
  set.seed(seed)
  Z <- matrix(stats::rnorm(n * 2), n, 2, dimnames = list(NULL, c("f1", "f2")))
  seat <- sample(sprintf("s%02d", 1:60), n, TRUE)
  booths <- data.table::data.table(bid = seq_len(n), election = sample(c("e1", "e2"), n, TRUE),
                                   pairing = "ALP|LNP", T = round(stats::runif(n, 300, 2000)))
  data.table::set(booths, j = "se", value = paste(booths$election, seat))
  seat_q <- stats::setNames(stats::rnorm(60, 0, 0.2), sprintf("s%02d", 1:60))
  pg <- stats::runif(n, 0.05, 0.25); po <- stats::runif(n, 0.03, 0.10); pi <- stats::runif(n, 0.02, 0.08)
  left0 <- stats::runif(n, 0.25, 0.45)
  fg <- as.vector(stats::plogis(1.5 + seat_q[seat] + Z %*% beta))
  fo <- stats::plogis(-0.7); fi <- stats::plogis(0.2)
  yy <- left0 + pg * fg + po * fo + pi * fi + stats::rnorm(n, 0, 0.01)
  data.table::set(booths, j = "pL", value = left0)
  data.table::set(booths, j = "y", value = yy)
  long <- data.table::rbindlist(list(
    data.table::data.table(bid = booths$bid, k = "GRN", x = pg),
    data.table::data.table(bid = booths$bid, k = "OTH_RIGHT", x = po),
    data.table::data.table(bid = booths$bid, k = "IND", x = pi)))
  list(booths = booths, long = long, Z = Z, fg = as.vector(fg))
}

test_that("flow_census_fit recovers a known Census slope and finds none where there is none", {
  s <- sim_booths()
  fit <- flow_census_fit(s$booths, s$long, s$Z, lambda = c(a = 10, u = 10, v = 10, beta = 1))
  expect_equal(fit$convergence, 0L)
  expect_equal(unname(fit$beta["GRN", "f1"]), 0.8, tolerance = 0.1)
  expect_lt(abs(fit$beta["GRN", "f2"]), 0.1)
  p <- flow_census_predict(fit, rep("ALP|LNP", 3), c("OTH_RIGHT", "IND", "GRN"), s$Z[1:3, ])
  expect_equal(as.vector(p[1:2]), stats::plogis(c(-0.7, 0.2)), tolerance = 0.05)
  expect_false(any(attr(p, "fallback")))
})

test_that("a broken input (Census rows shuffled across booths) loses the slope", {
  s <- sim_booths(seed = 2L)
  Zs <- s$Z[sample(nrow(s$Z)), ]
  fit <- flow_census_fit(s$booths, s$long, Zs, lambda = c(a = 10, u = 10, v = 10, beta = 1))
  expect_lt(abs(fit$beta["GRN", "f1"]), 0.15)
})

test_that("an unseen pairing falls back to the class mean and says so", {
  s <- sim_booths(n = 800L, seed = 3L)
  fit <- flow_census_fit(s$booths, s$long, census = FALSE)
  p <- flow_census_predict(fit, c("LNP|ONP", "ALP|LNP"), c("GRN", "GRN"))
  expect_equal(attr(p, "fallback"), c(TRUE, FALSE))
  expect_true(all(is.finite(p)))
})
