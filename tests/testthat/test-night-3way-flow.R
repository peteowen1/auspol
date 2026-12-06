# The three-way split of each class's votes, learned from three-candidate counts by voting centre (R/night_class_flow.R).

.w3_fixture <- function(seats = c("Ivanhoe", "Williamstown"), n = 15L, seed = 3L) {
  set.seed(seed)
  pn <- c(ALP = "Australian Labor Party", GRN = "The Greens", LNP = "Liberal", ONP = "One Nation", OTH = "Victorian Socialists")
  sp <- list(ONP = c(ALP = 0.07, GRN = 0.03, LNP = 0.90), OTH = c(ALP = 0.15, GRN = 0.70, LNP = 0.15))
  books <- list(); live <- list()
  for (s in seats) for (i in seq_len(n)) {
    u <- sprintf("%s C%02d", s, i); v <- c(ALP = rpois(1, 300), GRN = rpois(1, 250), LNP = rpois(1, 350), ONP = rpois(1, 60 + 120 * runif(1)), OTH = rpois(1, 50 + 150 * runif(1)))
    fl <- round(v[["ONP"]] * sp$ONP + v[["OTH"]] * sp$OTH); fl[["LNP"]] <- v[["ONP"]] + v[["OTH"]] - fl[["ALP"]] - fl[["GRN"]]
    books[[length(books) + 1L]] <- data.table::data.table(seat = s, unit = u, cand = paste(s, names(fl)), party = unname(pn[names(fl)]), fp = unname(v[names(fl)]), flow = unname(fl))
    live[[length(live) + 1L]] <- data.table::data.table(district = s, booth = u, booth_type = "ordinary", party = unname(pn), votes = unname(v))
  }
  b <- data.table::rbindlist(books)
  list(books = split(b, b$seat), live = data.table::rbindlist(live))
}

test_that("night_3way_flow_est recovers each class's three-way split and leaves the caller's random numbers alone", {
  f <- .w3_fixture()
  e <- night_3way_flow_est(f$books, f$live)
  expect_setequal(e$from, c("ONP", "OTH")); expect_true(all(e$units == 30L)); expect_true(all(e$seats == 2L))
  g <- function(fr, to) e$share[e$from == fr & e$to == to]
  expect_lt(abs(g("ONP", "LNP") - 0.90), 0.03); expect_lt(abs(g("OTH", "GRN") - 0.70), 0.03); expect_lt(abs(g("OTH", "ALP") - 0.15), 0.03)
  expect_true(all(is.finite(e$se) & e$se >= 0))
  expect_identical(night_3way_flow_est(f$books, f$live), e)                                  # fixed seed: the same every cycle
  set.seed(1); r1 <- runif(1); set.seed(1); invisible(night_3way_flow_est(f$books, f$live)); expect_equal(runif(1), r1)
  expect_equal(nrow(night_3way_flow_est(f$books, f$live, min_units = 99L)), 0L)              # too few centres
  expect_equal(nrow(night_3way_flow_est(list(), f$live)), 0L)
  stale <- f$books; stale[[1]] <- data.table::copy(stale[[1]]); stale[[1]][, flow := flow * 2]   # a count on other figures than the first preferences is left out
  expect_true(all(night_3way_flow_est(stale, f$live)$units == 15L))
  two <- f$books; two[[1]] <- two[[1]][party != "The Greens"]                                  # not the three: that workbook is skipped
  expect_true(all(night_3way_flow_est(two, f$live, min_units = 10L)$seats == 1L))
})

test_that("night_3way_flow_apply moves the split by precision, keeps totals, and scales a survivor that feeds one of the three", {
  est <- data.table::data.table(from = rep(c("ONP", "OTH"), each = 3), to = rep(c("ALP", "GRN", "LNP"), 2), share = c(0.07, -0.03, 0.95, 0.14, 0.72, 0.14), se = 0.03, votes = 8000, units = 41L, seats = 2L)
  cells <- list("ONP|ALP+GRN+LNP" = c(ALP = 20, GRN = 20, LNP = 60), "OTH|ALP+GRN+LNP+ONP" = c(ALP = 30, GRN = 30, LNP = 20, ONP = 20),
                "OTH|ALP+LNP" = c(ALP = 50, LNP = 50), "IND|ALP+GRN+LNP" = c(ALP = 30, GRN = 30, LNP = 40), "ALP|GRN+LNP" = c(GRN = 75, LNP = 25))
  o <- night_3way_flow_apply(cells, est)
  w <- 0.15^2 / (0.15^2 + 0.06^2); p <- pmax(0.005, c(0.07, -0.03, 0.95)); p <- p / sum(p)
  expect_equal(unname(o[[1]]), unname(w * p * 100 + (1 - w) * c(20, 20, 60)))               # exact three: a precision-weighted blend
  expect_equal(sum(o[[2]]), 100); expect_gt(o[[2]][["GRN"]], 30); expect_lt(o[[2]][["ONP"]], 20)   # One Nation's share falls with the Liberal's
  ult <- o[[2]][c("ALP", "GRN", "LNP")] + o[[2]][["ONP"]] * p                                # where the cell's votes end up, One Nation's passed on
  old_ult <- c(30, 30, 20) + 20 * p
  expect_lt(abs(ult[["GRN"]] - 72), abs(old_ult[2] - 72)); expect_lt(abs(ult[["LNP"]] - 14), abs(old_ult[3] - 14))
  for (k in c("OTH|ALP+LNP", "IND|ALP+GRN+LNP", "ALP|GRN+LNP")) expect_identical(o[[k]], cells[[k]], info = k)   # not all three / no estimate / one of the three going out
  expect_identical(night_3way_flow_apply(cells, est[0]), cells); expect_identical(night_3way_flow_apply(cells, NULL), cells)
  wide <- data.table::copy(est); wide[, se := 5]                                              # an estimate with no precision moves nothing to speak of
  expect_lt(max(abs(night_3way_flow_apply(cells, wide)[[1]] - cells[[1]])), 0.05)
  z <- list("ONP|ALP+GRN+LNP" = c(ALP = 0, GRN = 0, LNP = 0), "OTH|ALP+GRN+LNP" = c(ALP = NA_real_, GRN = 10, LNP = 90))
  expect_identical(night_3way_flow_apply(z, est), z)
})

test_that(".night_last_three passes the lowest candidate's votes on by the seat's cells and stops at n", {
  fp <- c(ALP = 30, GRN = 20, LNP = 25, ONP = 15, OTH = 10)
  cells <- list("OTH|ALP+GRN+LNP+ONP" = c(ALP = 10, GRN = 80, LNP = 5, ONP = 5), "ONP|ALP+GRN+LNP" = c(ALP = 10, GRN = 0, LNP = 90))
  l4 <- .night_last_three(fp, cells, n = 4L); expect_equal(l4[["GRN"]], 28); expect_equal(sum(l4), 100)
  l3 <- .night_last_three(fp, cells); expect_setequal(names(l3), c("ALP", "GRN", "LNP")); expect_equal(l3[["LNP"]], 25.5 + 15.5 * 0.9)
  expect_equal(sum(.night_last_three(fp, list())), 100)                                       # no cell: split in proportion
  expect_null(.night_last_three(c(ALP = 60, LNP = 40), cells))
})
