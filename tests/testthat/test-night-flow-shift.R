# night_flow_shift_est() / night_flow_shift_apply(): the preference shift per pair (R/night_flow_shift.R).

test_that("the estimate recovers a known shift from seats generated with it", {
  shares <- matrix(c(40, 20, 15, 15, 10,
                     35, 25, 10, 20, 10,
                     45, 15, 20, 10, 10), nrow = 3, byrow = TRUE,
                   dimnames = list(c("S1", "S2", "S3"), c("LNP", "ONP", "ALP", "GRN", "OTH")))
  h <- c(ALP = 0.60, GRN = 0.55, OTH = 0.40)
  base <- function(s, o, A, B) { v <- h[[o]]; if (A == "LNP") v else 1 - v }
  truth <- 1.3
  obs <- data.table::rbindlist(lapply(rownames(shares), function(s) {
    oth <- c("ALP", "GRN", "OTH"); w <- shares[s, oth] / sum(shares[s, oth])
    data.table::data.table(seat = s, a = "LNP", b = "ONP", flow = sum(w * stats::plogis(stats::qlogis(h[oth]) + truth)),
                           flow_se = 0.01, fp_a = shares[s, "LNP"], fp_b = shares[s, "ONP"])
  }))
  e <- night_flow_shift_est(obs, shares, base, prior = list(`LNP|ONP` = list(centre = -0.2, scale = 0.33)))
  expect_equal(nrow(e), 1L)
  expect_equal(e$pair, "LNP|ONP")
  expect_lt(abs(e$shift - truth), 0.15)            # three clean seats overrule a prior pointing the wrong way
  expect_true(e$lo90 < truth && truth < e$hi90)
})

test_that("a pair counted the other way round gives the same shift", {
  shares <- matrix(c(40, 20, 40), nrow = 1, dimnames = list("S1", c("LNP", "ONP", "ALP")))
  base <- function(s, o, A, B) if (A == "LNP") 0.6 else 0.4
  f <- stats::plogis(stats::qlogis(0.6) + 1)
  o1 <- data.table::data.table(seat = "S1", a = "LNP", b = "ONP", flow = f, flow_se = 0.01, fp_a = 40, fp_b = 20)
  o2 <- data.table::data.table(seat = "S1", a = "ONP", b = "LNP", flow = 1 - f, flow_se = 0.01, fp_a = 20, fp_b = 40)
  expect_equal(night_flow_shift_est(o1, shares, base)$shift, night_flow_shift_est(o2, shares, base)$shift)
})

test_that("applying moves only the pair's split, in every cell where both survive, and keeps totals", {
  cells <- list(`ALP|LNP+ONP` = c(LNP = 50, ONP = 50), `GRN|ALP+LNP+ONP` = c(ALP = 40, LNP = 30, ONP = 30),
                `GRN|ALP+LNP` = c(ALP = 70, LNP = 30))
  est <- data.table::data.table(pair = "LNP|ONP", a = "LNP", b = "ONP", seats = 3L, shift = stats::qlogis(0.8))
  out <- night_flow_shift_apply(cells, est)
  expect_equal(attr(out, "moved"), 2L)
  expect_equal(unname(out[["ALP|LNP+ONP"]][["LNP"]]), 80)
  expect_equal(unname(out[["GRN|ALP+LNP+ONP"]][["ALP"]]), 40)                 # a third survivor keeps its share
  expect_equal(unname(out[["GRN|ALP+LNP+ONP"]][["LNP"]]), 48)
  expect_equal(sum(out[["GRN|ALP+LNP+ONP"]]), 100)
  expect_identical(out[["GRN|ALP+LNP"]], cells[["GRN|ALP+LNP"]])              # One Nation not surviving: untouched
})

test_that("no counted seats, or no shifts, leave everything as it was", {
  expect_equal(nrow(night_flow_shift_est(NULL, matrix(0), function(...) NA)), 0L)
  cells <- list(`ALP|LNP+ONP` = c(LNP = 50, ONP = 50))
  expect_identical(night_flow_shift_apply(cells, data.table::data.table()), cells)
})
