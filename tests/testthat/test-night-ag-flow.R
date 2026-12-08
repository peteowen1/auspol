# Labor's share over the Greens of each class's votes, learned from the Labor v Greens booths (R/night_class_flow.R).

.ag_fixture <- function(seats = c("Northcote", "Brunswick", "Richmond"), n = 20L, oth_to_alp = 0.1, onp_to_alp = 0.3, seed = 7L) {
  set.seed(seed)
  pn <- c(ALP = "Australian Labor Party", GRN = "The Greens", LNP = "Liberal", ONP = "One Nation", OTH = "Victorian Socialists")
  fp <- list(); tc <- list(); units <- list()
  for (s in seats) {
    bo <- sprintf("%s B%02d", s, seq_len(n)); units[[s]] <- bo
    for (b in bo) {
      v <- c(ALP = rpois(1, 200), GRN = rpois(1, 300), LNP = rpois(1, 120), ONP = rpois(1, 40 + 40 * runif(1)), OTH = rpois(1, 60 + 60 * runif(1)))
      alp <- v[["ALP"]] + 0.7 * v[["LNP"]] + onp_to_alp * v[["ONP"]] + oth_to_alp * v[["OTH"]] + rnorm(1, 0, 3); tot <- sum(v)
      fp[[b]] <- data.frame(district = s, booth = b, booth_type = "ordinary", party = unname(pn), votes = unname(v))
      tc[[b]] <- data.frame(district = s, booth = b, vote_type = "ordinary", party_raw = c("Australian Labor Party", "The Greens"), votes = c(alp, tot - alp))
    }
  }
  list(tcp = do.call(rbind, tc), fp = do.call(rbind, fp), units = units)
}

test_that("night_ag_flow_est recovers the others' and One Nation's share to Labor over the Greens, with a seat-bootstrap se", {
  f <- .ag_fixture()
  e <- night_ag_flow_est(f$tcp, f$fp, f$units)
  expect_true(all(e$pair == "ALP|GRN")); expect_setequal(e$from, c("LNP", "ONP", "OTH")); expect_true(all(e$seats == 3L)); expect_true(all(e$units == 60L))
  expect_lt(abs(e$share_a[e$from == "OTH"] - 0.1), 0.05)    # absolute bounds (expect_equal's tolerance is relative)
  expect_lt(abs(e$share_a[e$from == "ONP"] - 0.3), 0.08)
  expect_lt(abs(e$share_a[e$from == "LNP"] - 0.7), 0.08)
  expect_true(all(is.finite(e$se) & e$se > 0))
  expect_identical(night_ag_flow_est(f$tcp, f$fp, f$units), e)                       # fixed seed: same answer every cycle
  expect_equal(nrow(night_ag_flow_est(f$tcp, f$fp, f$units["Northcote"])), 0L)          # one seat cannot give a seat-level se
  expect_equal(nrow(night_ag_flow_est(f$tcp[0, ], f$fp, f$units)), 0L)
  set.seed(1); r1 <- runif(1); set.seed(1); invisible(night_ag_flow_est(f$tcp, f$fp, f$units)); expect_equal(runif(1), r1)   # leaves the caller's RNG alone
})

test_that("night_ag_flow_apply moves only the Labor:Greens split, keeps their total and every other survivor", {
  est <- data.table::data.table(pair = "ALP|GRN", a = "ALP", b = "GRN", from = c("OTH", "ONP"), share_a = c(0.1, 0.3), se = 0.05, units = 120L, votes = c(36000, 17000), seats = 6L)
  cells <- list("OTH|ALP+GRN+LNP+ONP" = c(ALP = 21.7, GRN = 34.3, LNP = 28.2, ONP = 15.8), "OTH|ALP+GRN" = c(ALP = 30, GRN = 70),
                "ONP|ALP+GRN+LNP" = c(ALP = 17.4, GRN = 17.8, LNP = 64.8), "IND|ALP+GRN+LNP" = c(ALP = 29, GRN = 40, LNP = 31),
                "OTH|ALP+LNP" = c(ALP = 40, LNP = 60), "GRN|ALP+LNP" = c(ALP = 80, LNP = 20))
  out <- night_ag_flow_apply(cells, est)
  a <- out[["OTH|ALP+GRN+LNP+ONP"]]
  expect_lt(a[["ALP"]], 21.7); expect_equal(a[["ALP"]] + a[["GRN"]], 56); expect_equal(a[c("LNP", "ONP")], cells[[1]][c("LNP", "ONP")])
  w <- 36000 / 56000; p <- plogis(w * qlogis(0.1) + (1 - w) * qlogis(21.7 / 56)); expect_equal(a[["ALP"]], 56 * p)
  expect_lt(out[["ONP|ALP+GRN+LNP"]][["ALP"]], 17.4); expect_equal(sum(out[["ONP|ALP+GRN+LNP"]]), 100)
  for (k in c("IND|ALP+GRN+LNP", "OTH|ALP+LNP", "GRN|ALP+LNP")) expect_identical(out[[k]], cells[[k]], info = k)   # no estimate / no Greens survivor / not a class it moves
  expect_identical(night_ag_flow_apply(cells, est, classes = "OTH")[["ONP|ALP+GRN+LNP"]], cells[["ONP|ALP+GRN+LNP"]])
  expect_identical(night_ag_flow_apply(cells, est[0, ]), cells); expect_identical(night_ag_flow_apply(cells, NULL), cells)
  z <- list("OTH|ALP+GRN" = c(ALP = 0, GRN = 0), "OTH|ALP+GRN+LNP" = c(ALP = NA_real_, GRN = 10, LNP = 90))
  expect_identical(night_ag_flow_apply(z, est), z)   # a 0, 0 split or an NA is left alone, never NaN
})

test_that("night_ag_flow_est takes another pair, and night_pair_flow_apply moves that class's split by precision", {
  f <- .ag_fixture()
  e <- night_ag_flow_est(f$tcp, f$fp, f$units, a = "GRN", b = "ALP")      # the same booths read from the Greens' side
  expect_true(all(e$pair == "GRN|ALP")); expect_setequal(e$from, c("LNP", "ONP", "OTH"))
  expect_lt(abs(e$share_a[e$from == "OTH"] - 0.9), 0.05); expect_lt(abs(e$share_a[e$from == "LNP"] - 0.3), 0.08)
  est <- data.table::data.table(pair = "GRN|LNP", a = "GRN", b = "LNP", from = c("ALP", "ONP"), share_a = c(0.745, 0.07), se = c(0.086, 0.076), units = 211L, votes = c(59606, 56158), seats = 10L)
  cells <- list("ALP|GRN+LNP" = c(GRN = 80, LNP = 20), "ALP|GRN+LNP+ONP" = c(GRN = 60, LNP = 20, ONP = 20), "ONP|GRN+LNP" = c(GRN = 30, LNP = 70), "ALP|LNP+ONP" = c(LNP = 50, ONP = 50))
  o <- night_pair_flow_apply(cells, est)
  w <- 0.15^2 / (0.15^2 + 0.086^2)
  expect_equal(o[[1]][["GRN"]], 100 * (w * 0.745 + (1 - w) * 0.8)); expect_equal(sum(o[[1]]), 100)
  expect_equal(o[[2]][["ONP"]], 20); expect_equal(o[[2]][["GRN"]] + o[[2]][["LNP"]], 80); expect_lt(o[[2]][["GRN"]], 60)
  expect_identical(o[[3]], cells[[3]]); expect_identical(o[[4]], cells[[4]])              # not Labor's cell / the pair not both surviving
  expect_lt(night_pair_flow_apply(cells, est, classes = c("ALP", "ONP"))[[3]][["GRN"]], 30)
  expect_identical(night_pair_flow_apply(cells, est[0]), cells); expect_identical(night_pair_flow_apply(cells, NULL), cells)
  z <- list("ALP|GRN+LNP" = c(GRN = 0, LNP = 0)); expect_identical(night_pair_flow_apply(z, est), z)
})
