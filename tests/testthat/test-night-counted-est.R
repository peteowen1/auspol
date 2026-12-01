test_that("the counted-vote estimate runs the exclusion cascade through the seat's own cells", {
  ov <- list("GRN|ALP+LNP+ONP" = c(ALP = 70, LNP = 20, ONP = 10),
             "ONP|ALP+LNP" = c(ALP = 25, LNP = 75))
  fm <- list(conditional = list(), superset = list())
  e <- night_counted_est(c(ALP = 3500, LNP = 3000, ONP = 2500, GRN = 1000), ov, fm)
  # GRN out: ALP 3500 + 700, LNP 3000 + 200, ONP 2500 + 100; then ONP (2600) out: ALP 4200 + 650, LNP 3200 + 1950
  expect_equal(e$third_out, "ONP")
  expect_equal(vapply(e$three, `[[`, "", "party"), c("ALP", "LNP", "ONP"))
  two <- stats::setNames(vapply(e$two, `[[`, 0, "votes"), vapply(e$two, `[[`, "", "party"))
  expect_equal(two[["LNP"]], 5150); expect_equal(two[["ALP"]], 4850)
  expect_equal(e$votes_covered, 10000); expect_equal(e$cells_missing, 0L)
  # the shared table is the fallback when the seat has no cell
  e2 <- night_counted_est(c(ALP = 3500, LNP = 3000, ONP = 2500, GRN = 1000), list(), list(conditional = ov, superset = list()))
  expect_identical(e2$two, e$two)
  # no cell anywhere: split in proportion to the survivors, and counted as missing (never silent)
  e3 <- night_counted_est(c(ALP = 3, LNP = 2, ONP = 1), list(), fm)
  expect_equal(e3$cells_missing, 1L)
  expect_null(night_counted_est(c(ALP = 10), ov, fm))
})
