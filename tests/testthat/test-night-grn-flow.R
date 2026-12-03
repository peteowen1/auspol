# The Greens' flow learned from this election's counted booths (R/night_grn_flow.R).

.grn_fixture <- function(n = 60L, g_to_alp = 0.9, seed = 11L) {
  set.seed(seed)
  pn <- c(ALP = "Australian Labor Party", LNP = "Liberal", GRN = "The Greens", ONP = "One Nation", OTH = "Independent")
  bo <- sprintf("B%02d", seq_len(n)); fp <- list(); tc <- list()
  for (b in bo) {
    v <- c(ALP = rpois(1, 150), LNP = rpois(1, 130), GRN = rpois(1, 50), ONP = rpois(1, 70 + 40 * runif(1)), OTH = rpois(1, 25))
    alp <- v[["ALP"]] + g_to_alp * v[["GRN"]] + 0.2 * v[["ONP"]] + 0.5 * v[["OTH"]] + rnorm(1, 0, 4); tot <- sum(v)
    fp[[b]] <- data.frame(district = "Testville", booth = b, booth_type = "ordinary", party = unname(pn), votes = unname(v))
    tc[[b]] <- data.frame(district = "Testville", booth = b, vote_type = "ordinary", party_raw = c("Australian Labor Party", "Liberal"), votes = c(alp, tot - alp))
  }
  list(tcp = do.call(rbind, tc), fp = do.call(rbind, fp), units = list(Testville = bo))
}

test_that("night_grn_flow_est recovers the Greens' flow from booths where the pair is Labor v Coalition", {
  f <- .grn_fixture()
  e <- night_grn_flow_est(f$tcp, f$fp, f$units)
  expect_equal(nrow(e), 1L); expect_identical(e$pair, "ALP|LNP"); expect_equal(e$units, 60L)
  expect_equal(e$share_a, 0.9, tolerance = 0.05)
  expect_gt(e$greens, 1000)
  expect_equal(nrow(night_grn_flow_est(f$tcp, f$fp, f$units, min_units = 100L)), 0L)   # too few booths: left out, not guessed
  expect_equal(nrow(night_grn_flow_est(f$tcp[0, ], f$fp, f$units)), 0L)
})

test_that("night_grn_flow_apply moves only the Greens' cells over Labor, Coalition and One Nation, keeps each total, and is a no-op with no estimate", {
  est <- data.table::data.table(pair = "ALP|LNP", a = "ALP", b = "LNP", share_a = 0.9, se = 0.01, units = 100L, greens = 250000)
  cells <- list("GRN|ALP+LNP+ONP" = c(ALP = 68, LNP = 24.6, ONP = 7.4), "GRN|ALP+LNP" = c(ALP = 78.2, LNP = 21.8),
                "GRN|ALP+LNP+ONP+OTH" = c(ALP = 55, LNP = 20, ONP = 8, OTH = 17), "LNP|ALP+ONP" = c(ALP = 31.8, ONP = 68.2))
  out <- night_grn_flow_apply(cells, est)
  expect_gt(out[["GRN|ALP+LNP"]][["ALP"]], 85)                           # 250,000 Greens votes against kappa 20,000: about 0.92 weight on 0.90
  expect_equal(sum(out[["GRN|ALP+LNP"]]), 100)
  expect_gt(out[["GRN|ALP+LNP+ONP"]][["ALP"]], 68); expect_equal(sum(out[["GRN|ALP+LNP+ONP"]]), 100)
  expect_true(all(out[["GRN|ALP+LNP+ONP"]] > 0))
  # three-survivor cell: the least-squares weights over the three pair logits, for an INCONSISTENT triple (ALP v LNP .86, ALP v ONP .99, LNP v ONP .85),
  # at prior weight ~0 (huge Greens votes) so the pair shares are the estimates themselves
  e3 <- data.table::data.table(pair = c("ALP|LNP", "ALP|ONP", "LNP|ONP"), a = c("ALP", "ALP", "LNP"), b = c("LNP", "ONP", "ONP"),
                               share_a = c(0.86, 0.99, 0.85), se = 0.01, units = 100L, greens = 1e12)
  r3 <- night_grn_flow_apply(list("GRN|ALP+LNP+ONP" = c(ALP = 68, LNP = 24.6, ONP = 7.4)), e3)[[1]]
  l <- stats::qlogis(c(0.86, 0.99, 0.85)); x <- (2 * l[2] + l[1] + l[3]) / 3; y <- (2 * l[3] + l[2] - l[1]) / 3
  w <- exp(c(x, y, 0)); expect_equal(unname(r3), unname(100 * w / sum(w)), tolerance = 1e-6)
  # a failure in the pair shares of one cell must not leave a cell half-moved: a cell missing a survivor is left alone
  expect_identical(night_grn_flow_apply(list("GRN|ALP+LNP+ONP" = c(ALP = 68, LNP = 32)), e3)[[1]], c(ALP = 68, LNP = 32))
  expect_identical(out[["GRN|ALP+LNP+ONP+OTH"]], cells[["GRN|ALP+LNP+ONP+OTH"]])   # a survivor outside the three: left alone
  expect_identical(out[["LNP|ALP+ONP"]], cells[["LNP|ALP+ONP"]])                   # not the Greens'
  expect_identical(night_grn_flow_apply(cells, est[0, ]), cells)
  expect_identical(night_grn_flow_apply(cells, NULL), cells)
  # prior weight: a huge kappa leaves the cell where it was
  expect_equal(night_grn_flow_apply(cells, est, kappa = 1e12)[["GRN|ALP+LNP"]], cells[["GRN|ALP+LNP"]], tolerance = 1e-4)
  # thin evidence moves the cell only part of the way
  thin <- est; thin$greens <- 5000
  mid <- night_grn_flow_apply(cells, thin)[["GRN|ALP+LNP"]][["ALP"]]
  expect_gt(mid, 78.2); expect_lt(mid, out[["GRN|ALP+LNP"]][["ALP"]])
})
