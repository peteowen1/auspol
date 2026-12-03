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
