# Evelyn, 2 Dec 2026, in miniature: Labor goes out with the Greens, the Coalition and One Nation still in, and no table has
# that cell, so the simulator used Labor's statewide pairwise row (Greens 57 / Coalition 24 / One Nation 19). The seat's
# own two-way cells say Greens over Coalition 75 / 25 and Coalition over One Nation 83 / 17.
nfc_toy <- function() {
  cells <- list("ALP|GRN+LNP" = c(GRN = 75, LNP = 25), "ALP|LNP+ONP" = c(LNP = 83, ONP = 17), "ALP|GRN+ONP" = c(GRN = 94, ONP = 6),
                "OTH|ALP+GRN+LNP+ONP" = c(ALP = 25, GRN = 35, LNP = 25, ONP = 15),
                "GRN|LNP+ONP" = c(LNP = 75, ONP = 25), "ONP|GRN+LNP" = c(GRN = 15, LNP = 85), "LNP|GRN+ONP" = c(GRN = 30, ONP = 70))
  shares <- matrix(c(15, 15.5, 43, 22, 4.5), 1, dimnames = list("Seat", c("ALP", "GRN", "LNP", "ONP", "OTH")))
  tx <- data.frame(election = "e", seat = "X", round = 1L, from = rep(c("ALP", "GRN", "LNP", "ONP", "OTH"), each = 2),
                   to = c("GRN", "LNP", "ALP", "LNP", "ALP", "GRN", "LNP", "ALP", "GRN", "LNP"), votes = 10, to_n = 1L)
  fm <- build_flow_matrix(tx, min_n = 1L)
  fm$pairwise <- list(ALP = c(GRN = 77.9, LNP = 32, ONP = 26.1, OTH = 50))
  list(ov = list(Seat = cells), shares = shares, fm = fm)
}

test_that("a missing multi-survivor cell is built from the seat's own two-way cells", {
  x <- nfc_toy()
  expect_null(x$ov$Seat[["ALP|GRN+LNP+ONP"]]); expect_null(x$fm$conditional[["ALP|GRN+LNP+ONP"]])
  out <- night_fill_cells(x$ov, x$shares, x$fm)
  v <- out$Seat[["ALP|GRN+LNP+ONP"]]
  # Luce: Greens 3 : Coalition 1 : One Nation 17/83; the Greens v One Nation cell (94 / 6) agrees, so the fit is close
  expect_equal(sum(v), 100)
  expect_equal(unname(v["GRN"] / v["LNP"]), 3, tolerance = 0.15)
  expect_gt(v[["GRN"]], 68); expect_lt(v[["ONP"]], 7)
  expect_gt(attr(out, "filled")[["Seat"]], 0L)
  # cells already present are untouched
  expect_identical(out$Seat[["ALP|GRN+LNP"]], x$ov$Seat[["ALP|GRN+LNP"]])
  expect_identical(out$Seat[["OTH|ALP+GRN+LNP+ONP"]], x$ov$Seat[["OTH|ALP+GRN+LNP+ONP"]])
  # survivors the two-way cells do not connect: no cell built (One Nation's cells never mention OTH or Labor with OTH)
  expect_null(night_fill_cells(list(Seat = list("ALP|GRN+LNP" = c(GRN = 75, LNP = 25))), x$shares, list())$Seat[["ALP|GRN+LNP+ONP"]])
})

test_that("with the built cell the Greens pass One Nation on Labor's preferences; on the old fallback they did not", {
  x <- nfc_toy()
  pr <- function(ov) {
    sim <- simulate_seat_contests(x$shares, x$fm, party_sd = c(ALP = 1, GRN = 1, LNP = 1, ONP = 1, OTH = 1), seat_sd = 0.5,
                                  n_sims = 2000L, seed = 3L, smooth = 0.15, conditional_override = ov)
    mean(paste(sim$tcp_winner[, 1], sim$tcp_runnerup[, 1]) %in% c("GRN LNP", "LNP GRN"))
  }
  # old: Labor's pairwise row, Greens about 15.5 + 0.53 x 15 = 23.5 against One Nation 22 + 0.21 x 15 = 25.2
  old <- pr(x$ov); expect_lt(old, 0.3)
  # built cell: Greens about 15.5 + 0.66 x 15 = 25.4 against One Nation 22 + 0.09 x 15 = 23.4 (when Labor, not the Greens,
  # goes out first: the two sit within a point, so about a third of draws lose the Greens there)
  new <- pr(night_fill_cells(x$ov, x$shares, x$fm)); expect_gt(new, 0.6); expect_gt(new - old, 0.3)   # 0.29 -> 0.69 on 2 Dec 2026
})

test_that("our estimate on counted votes uses the simulator's fallback row, not a split in proportion to the votes", {
  x <- nfc_toy()
  # Labor 15 out last but three with the Greens 20, Coalition 43, One Nation 22 in: no cell, pairwise row 77.9 / 32 / 26.1
  e <- night_counted_est(c(ALP = 15, GRN = 20, LNP = 43, ONP = 22), list(), list(pairwise = x$fm$pairwise))
  three <- stats::setNames(vapply(e$three, `[[`, 0, "share"), vapply(e$three, `[[`, "", "party"))
  expect_equal(three[["GRN"]], 20 + 15 * 77.9 / 136, tolerance = 0.01)   # was 20 + 15 x 20 / 85 = 23.5
  expect_equal(e$cells_missing, 2L)
})
