test_that("a three-candidate count pulls the seat's cells toward its split of the others' votes", {
  cells <- list(
    "ONP|ALP+GRN+LNP" = c(ALP = 20, GRN = 20, LNP = 60),
    "OTH|ALP+GRN+LNP" = c(ALP = 30, GRN = 50, LNP = 20),
    "OTH|ALP+GRN+LNP+ONP" = c(ALP = 25, GRN = 45, LNP = 15, ONP = 15),
    "GRN|ALP+LNP" = c(ALP = 80, LNP = 20))
  ov <- list(Seat = cells, Other = cells)
  shares <- matrix(c(30, 20, 25, 15, 10, 30, 20, 25, 15, 10), 2, byrow = TRUE,
                   dimnames = list(c("Seat", "Other"), c("ALP", "GRN", "LNP", "ONP", "OTH")))
  # model split of the others (ONP 15, OTH 10): ALP (0.2*15 + 0.3*10)/25 = 0.24, GRN 0.32, LNP 0.44
  three <- list(seats = list(Seat = list(list(party = "Australian Labor Party", flow = 140), list(party = "The Greens", flow = 460),
                                         list(party = "Liberal", flow = 400))))
  out <- night_three_cp_apply(ov, shares, three, kappa = 0)
  d <- attr(out, "three_cp")
  expect_equal(d$model_split[d$party == "ALP"], 0.24, tolerance = 1e-3)
  expect_equal(d$count_split[d$party == "GRN"], 0.46)
  # Labor loses share in every cell where it survives with another of the three; the non-three entry (ONP) keeps its share
  expect_lt(out$Seat[["ONP|ALP+GRN+LNP"]][["ALP"]], 20)
  expect_gt(out$Seat[["OTH|ALP+GRN+LNP"]][["GRN"]], 50)
  expect_equal(out$Seat[["OTH|ALP+GRN+LNP+ONP"]][["ONP"]], 15)
  expect_equal(sum(out$Seat[["OTH|ALP+GRN+LNP"]]), 100)
  expect_identical(out$Other, cells)   # a seat without a count is untouched
  # with a strong prior the cells barely move
  out2 <- night_three_cp_apply(ov, shares, three, kappa = 1e7)
  expect_equal(out2$Seat[["ONP|ALP+GRN+LNP"]][["ALP"]], 20, tolerance = 0.01)
})
