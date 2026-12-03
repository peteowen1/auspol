# Preference flows learned from this election's counted booths (R/night_class_flow.R).

.cf_fixture <- function(n = 60L, g_to_alp = 0.9, onp_to_alp = 0.2, seed = 11L) {
  set.seed(seed)
  pn <- c(ALP = "Australian Labor Party", LNP = "Liberal", GRN = "The Greens", ONP = "One Nation", OTH = "Independent")
  bo <- sprintf("B%02d", seq_len(n)); fp <- list(); tc <- list()
  for (b in bo) {
    v <- c(ALP = rpois(1, 150), LNP = rpois(1, 130), GRN = rpois(1, 50), ONP = rpois(1, 70 + 40 * runif(1)), OTH = rpois(1, 25))
    alp <- v[["ALP"]] + g_to_alp * v[["GRN"]] + onp_to_alp * v[["ONP"]] + 0.5 * v[["OTH"]] + rnorm(1, 0, 4); tot <- sum(v)
    fp[[b]] <- data.frame(district = "Testville", booth = b, booth_type = "ordinary", party = unname(pn), votes = unname(v))
    tc[[b]] <- data.frame(district = "Testville", booth = b, vote_type = "ordinary", party_raw = c("Australian Labor Party", "Liberal"), votes = c(alp, tot - alp))
  }
  list(tcp = do.call(rbind, tc), fp = do.call(rbind, fp), units = list(Testville = bo))
}

test_that("night_class_flow_est recovers the Greens' and the third major party's flow from Labor v Coalition booths", {
  f <- .cf_fixture()
  e <- night_class_flow_est(f$tcp, f$fp, f$units)
  expect_equal(nrow(e), 2L); expect_true(all(e$pair == "ALP|LNP")); expect_setequal(e$from, c("GRN", "ONP")); expect_true(all(e$units == 60L))
  expect_equal(e$share_a[e$from == "GRN"], 0.9, tolerance = 0.05)
  expect_equal(e$share_a[e$from == "ONP"], 0.2, tolerance = 0.06)
  expect_gt(e$votes[e$from == "GRN"], 1000)
  expect_equal(nrow(night_class_flow_est(f$tcp, f$fp, f$units, min_units = 100L)), 0L)   # too few booths: left out, not guessed
  expect_equal(nrow(night_class_flow_est(f$tcp[0, ], f$fp, f$units)), 0L)
})

test_that("night_class_flow_apply moves the Greens' and the major parties' cells, keeps each total, and is a no-op with no estimate", {
  est <- data.table::data.table(pair = "ALP|LNP", a = "ALP", b = "LNP", from = c("GRN", "ONP"), share_a = c(0.9, 0.2), se = 0.01, units = 100L, votes = 250000)
  cells <- list("GRN|ALP+LNP+ONP" = c(ALP = 68, LNP = 24.6, ONP = 7.4), "GRN|ALP+LNP" = c(ALP = 78.2, LNP = 21.8),
                "ONP|ALP+LNP" = c(ALP = 32.2, LNP = 67.8), "GRN|ALP+LNP+ONP+OTH" = c(ALP = 55, LNP = 20, ONP = 8, OTH = 17),
                "LNP|ALP+ONP" = c(ALP = 31.8, ONP = 68.2), "OTH|ALP+LNP" = c(ALP = 40, LNP = 60), "ALP|GRN+LNP" = c(GRN = 10, LNP = 90))
  out <- night_class_flow_apply(cells, est)
  expect_gt(out[["GRN|ALP+LNP"]][["ALP"]], 85)                            # 250,000 votes against kappa 20,000: about 0.93 weight on 0.90
  expect_equal(sum(out[["GRN|ALP+LNP"]]), 100)
  expect_gt(out[["GRN|ALP+LNP+ONP"]][["ALP"]], 68); expect_equal(sum(out[["GRN|ALP+LNP+ONP"]]), 100)
  expect_true(all(out[["GRN|ALP+LNP+ONP"]] > 0))
  expect_lt(out[["ONP|ALP+LNP"]][["ALP"]], 32.2); expect_equal(sum(out[["ONP|ALP+LNP"]]), 100)    # One Nation's votes to Labor over the Coalition: 0.2 counted
  for (k in c("GRN|ALP+LNP+ONP+OTH", "LNP|ALP+ONP", "OTH|ALP+LNP", "ALP|GRN+LNP")) expect_identical(out[[k]], cells[[k]], info = k)   # no estimate for the pair / a survivor outside the three / an excluded class not covered
  g_only <- night_class_flow_apply(cells, est, classes = "GRN")                   # the live default: the Greens' cells only
  expect_identical(g_only[["ONP|ALP+LNP"]], cells[["ONP|ALP+LNP"]]); expect_equal(g_only[["GRN|ALP+LNP"]], out[["GRN|ALP+LNP"]])
  expect_identical(night_class_flow_apply(cells, est[0, ]), cells)
  expect_identical(night_class_flow_apply(cells, NULL), cells)
  expect_equal(night_class_flow_apply(cells, est, kappa = 1e12)[["GRN|ALP+LNP"]], cells[["GRN|ALP+LNP"]], tolerance = 1e-4)   # a huge kappa leaves the cell where it was
  thin <- est; thin$votes <- 5000                                          # thin evidence moves the cell only part of the way
  mid <- night_class_flow_apply(cells, thin)[["GRN|ALP+LNP"]][["ALP"]]
  expect_gt(mid, 78.2); expect_lt(mid, out[["GRN|ALP+LNP"]][["ALP"]])
})

test_that("a three-survivor cell takes the least-squares weights over the three pair logits (an inconsistent triple)", {
  e3 <- data.table::data.table(pair = c("ALP|LNP", "ALP|ONP", "LNP|ONP"), a = c("ALP", "ALP", "LNP"), b = c("LNP", "ONP", "ONP"), from = "GRN",
                               share_a = c(0.86, 0.99, 0.85), se = 0.01, units = 100L, votes = 1e12)   # prior weight ~0: the pair shares are the estimates themselves
  r3 <- night_class_flow_apply(list("GRN|ALP+LNP+ONP" = c(ALP = 68, LNP = 24.6, ONP = 7.4)), e3)[[1]]
  l <- stats::qlogis(c(0.86, 0.99, 0.85)); x <- (2 * l[2] + l[1] + l[3]) / 3; y <- (2 * l[3] + l[2] - l[1]) / 3
  w <- exp(c(x, y, 0)); expect_equal(unname(r3), unname(100 * w / sum(w)), tolerance = 1e-6)
  # a cell missing a survivor is left alone, not half-moved
  expect_identical(night_class_flow_apply(list("GRN|ALP+LNP+ONP" = c(ALP = 68, LNP = 32)), e3)[[1]], c(ALP = 68, LNP = 32))
})

test_that("a cell with a zero-weight pair or an NA is left as it was, never turned into NaN", {
  e3 <- data.table::data.table(pair = c("ALP|LNP", "ALP|ONP", "LNP|ONP"), a = c("ALP", "ALP", "LNP"), b = c("LNP", "ONP", "ONP"), from = "GRN",
                               share_a = c(0.86, 0.99, 0.85), se = 0.01, units = 100L, votes = 250000)
  cells <- list("GRN|ALP+LNP+ONP" = c(ALP = 100, LNP = 0, ONP = 0), "GRN|ALP+LNP" = c(ALP = NA_real_, LNP = 50), "GRN|ALP+ONP" = c(ALP = 70, ONP = 30))
  out <- night_class_flow_apply(cells, e3)
  expect_identical(out[["GRN|ALP+LNP+ONP"]], cells[["GRN|ALP+LNP+ONP"]]); expect_identical(out[["GRN|ALP+LNP"]], cells[["GRN|ALP+LNP"]])
  expect_true(all(is.finite(unlist(out[["GRN|ALP+ONP"]])))); expect_gt(out[["GRN|ALP+ONP"]][["ALP"]], 70)   # the good cell beside them still moves
})
