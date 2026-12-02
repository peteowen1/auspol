test_that("a three-candidate count pulls the seat's cells toward its split of the others' votes", {
  cells <- list(
    "ONP|ALP+GRN+LNP" = c(ALP = 20, GRN = 20, LNP = 60),
    "OTH|ALP+GRN+LNP" = c(ALP = 30, GRN = 50, LNP = 20),
    "OTH|ALP+GRN+LNP+ONP" = c(ALP = 25, GRN = 45, LNP = 15, ONP = 15),
    "GRN|ALP+LNP" = c(ALP = 80, LNP = 20))
  ov <- list(Seat = cells, Other = cells)
  shares <- matrix(c(30, 20, 25, 15, 10, 30, 20, 25, 15, 10), 2, byrow = TRUE,
                   dimnames = list(c("Seat", "Other"), c("ALP", "GRN", "LNP", "ONP", "OTH")))
  # model split of the others (ONP 15, OTH 10) through the seat's cascade (2 Dec 2026: no longer the "x|ALP+GRN+LNP"
  # cells alone): OTH goes first through its four-way cell (ALP 2.5, GRN 4.5, LNP 1.5, ONP 1.5), then ONP's 16.5 through
  # its three-way cell (ALP 3.3, GRN 3.3, LNP 9.9): ALP 5.8 / 25 = 0.232, GRN 0.312, LNP 0.456
  three <- list(seats = list(Seat = list(list(party = "Australian Labor Party", flow = 140), list(party = "The Greens", flow = 460),
                                         list(party = "Liberal", flow = 400))))
  out <- night_three_cp_apply(ov, shares, three, kappa = 0)
  d <- attr(out, "three_cp")
  expect_equal(d$model_split[d$party == "ALP"], 0.232, tolerance = 1e-3)
  expect_equal(d$realised_split, d$count_split, tolerance = 1e-3)   # kappa 0: the cascade lands on the count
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

test_that("the VEC's three-candidate count is published as a count, only for seats that have one", {
  three <- list(built_at = "2026-12-02T07:36:27+1100", seats = list(
    Ivanhoe = list(list(candidate = "CARBINES, Anthony", party = "Australian Labor Party", fp = 6633, flow = 898, total = 7531),
                   list(candidate = "LOPEZ RIOS, Oscar", party = "Liberal", fp = 11536, flow = 3166, total = 14702),
                   list(candidate = "CRAWLEY, Nina", party = "The Greens", fp = 5453, flow = 2913, total = 8366)),
    Williamstown = list(list(candidate = "HOCKING, Ben", party = "The Greens", fp = 4451, flow = 4580, total = 9031),
                        list(candidate = "HORNE, Melissa", party = "Australian Labor Party", fp = 5815, flow = 1479, total = 7294),
                        list(candidate = "LINDEMANN, Paul", party = "Liberal", fp = 5943, flow = 4652, total = 10595))))
  lab <- function(p) c(ALP = "Labor", LNP = "Coalition", GRN = "Greens")[[p]]
  v <- night_vec_3cp_json(three, "Ivanhoe", lab, cov = 35306)
  expect_identical(v$kind, "count"); expect_identical(v$built_at, "2026-12-02T07:36:27+1100")
  expect_equal(v$votes, 30599)
  expect_identical(vapply(v$candidates, `[[`, "", "party"), c("LNP", "GRN", "ALP"))   # by total, highest first
  expect_identical(v$candidates[[2]]$label, "Greens"); expect_identical(v$candidates[[2]]$candidate, "CRAWLEY, Nina")
  expect_equal(vapply(v$candidates, `[[`, 0, "share"), c(48.05, 27.34, 24.61))
  expect_identical(v$third_out, "ALP"); expect_equal(v$margin_second_third, 2.73)
  expect_equal(v$counted_pct_of_seat, 86.7)
  w <- night_vec_3cp_json(three, "Williamstown", NULL)
  expect_identical(w$third_out, "ALP"); expect_null(w$counted_pct_of_seat); expect_null(w$candidates[[1]]$label)
  expect_null(night_vec_3cp_json(three, "Kew", lab))                  # no count: no field
  expect_null(night_vec_3cp_json(NULL, "Ivanhoe", lab))
})

# Ivanhoe, 2 Dec 2026, in miniature. The others reach the last three through a four-way cell that leaks to One Nation,
# whose pile then goes mostly Liberal, and the simulation smooths every transfer 0.15 toward an even split. The count
# (20,000 of the others' votes) has the Greens taking 45% of them and Labor 10%: Greens 19 + 0.45 x 20 = 28 against
# Labor 23 + 0.10 x 20 = 25, three points clear. Without the pull the cascade has Labor ahead.
t3_toy <- function() {
  cells <- list(
    "OTH|ALP+GRN+LNP+ONP" = c(ALP = 15, GRN = 40, LNP = 15, ONP = 30),
    "ONP|ALP+GRN+LNP" = c(ALP = 10, GRN = 12, LNP = 78),
    "OTH|ALP+GRN+LNP" = c(ALP = 15, GRN = 55, LNP = 30),
    "ONP|ALP+GRN+LNP+OTH" = c(ALP = 10, GRN = 10, LNP = 70, OTH = 10),
    "ALP|GRN+LNP" = c(GRN = 80, LNP = 20), "GRN|ALP+LNP" = c(ALP = 85, LNP = 15), "LNP|ALP+GRN" = c(ALP = 50, GRN = 50))
  shares <- matrix(c(23, 19, 38, 11, 9), 1, dimnames = list("Seat", c("ALP", "GRN", "LNP", "ONP", "OTH")))
  three <- list(seats = list(Seat = list(list(party = "Australian Labor Party", flow = 2000), list(party = "The Greens", flow = 9000),
                                         list(party = "Liberal", flow = 9000))))
  tx <- data.frame(election = "e", seat = "X", round = 1L, from = rep(c("ALP", "GRN", "LNP", "ONP", "OTH"), each = 2),
                   to = c("GRN", "LNP", "ALP", "LNP", "ALP", "GRN", "LNP", "ALP", "GRN", "LNP"), votes = 10, to_n = 1L)
  list(ov = list(Seat = cells), shares = shares, three = three, fm = build_flow_matrix(tx, min_n = 1L))
}
t3_pairs <- function(ov, x) {
  sim <- simulate_seat_contests(x$shares, x$fm, party_sd = c(ALP = 1, GRN = 1, LNP = 1, ONP = 1, OTH = 1), seat_sd = 0.5,
                                n_sims = 2000L, seed = 7L, smooth = 0.15, conditional_override = ov)
  pr <- paste(pmin(sim$tcp_winner[, 1], sim$tcp_runnerup[, 1]), pmax(sim$tcp_winner[, 1], sim$tcp_runnerup[, 1]), sep = "|")
  table(factor(pr, c("ALP|LNP", "GRN|LNP", "ALP|GRN"))) / length(pr)
}

test_that("the pull is sized on the cascade the simulation runs, so the count's third-placed party drops out", {
  x <- t3_toy()
  before <- t3_pairs(x$ov, x)
  expect_gt(before[["ALP|LNP"]], 0.5)                  # the model alone keeps Labor in
  out <- night_three_cp_apply(x$ov, x$shares, x$three, kappa = 50, fm = x$fm, smooth = 0.15)
  d <- attr(out, "three_cp")
  # the cascade, smoothed as the simulation smooths, now gives the count's split of the others (shrunk by 50 of 20,000)
  expect_equal(d$realised_split, d$used_split, tolerance = 2e-3)
  expect_equal(d$used_split[d$party == "GRN"], 0.45, tolerance = 2e-3)
  # how one of the three's OWN votes split at the end is not what the count measures: those cells are left alone
  for (k in c("ALP|GRN+LNP", "GRN|ALP+LNP", "LNP|ALP+GRN")) expect_identical(out$Seat[[k]], x$ov$Seat[[k]])
  after <- t3_pairs(out, x)
  # Greens 28 v Labor 25 at the last three with first-preference sd 1 each: the Greens make the final two in about 96% of
  # draws (the pull sized on the "x|ALP+GRN+LNP" cells alone, as before 2 Dec 2026, gave 58% on this seat)
  expect_gt(after[["GRN|LNP"]], 0.9)
  expect_lt(after[["ALP|LNP"]], 0.1)
})
