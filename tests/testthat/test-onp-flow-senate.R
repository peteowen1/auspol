# AUSPOL_ONP_FLOW_SENATE (R/onp_flow_senate.R, R/onp_flow_cal.R): Senate-ballot anchor for the Coalition v One Nation split.

sen_fixture <- function(dir, year, state, rows) {
  f <- file.path(dir, sprintf("senate-four-order-%d-%s.csv", year, state))
  data.table::fwrite(data.table::data.table(state = state, first_group = "A", first_name = rows$name, kind = "ATL",
                                            order = rows$order, n = rows$n), f)
  f
}

test_that("Senate rate: Coalition above One Nation among ballots ranking either, latest federal election BEFORE the target", {
  d <- withr::local_tempdir()
  sen_fixture(d, 2022, "VIC", list(name = c("Australian Labor Party", "Australian Labor Party", "Australian Labor Party", "Liberal"),
                                   order = c("ALP>COAL>ONP", "ALP>ONP>COAL", "ALP", "COAL>ONP"), n = c(75, 25, 100, 50)))
  r <- senate_onp_rates("vic2022", dir = d)          # fed2022 (May) precedes vic2022 (Nov)
  expect_equal(r$r_sen[r$from == "ALP" & r$x == "LNP"], (75 + 0.5) / (100 + 1))   # +0.5/+1 pseudo-count
  expect_equal(r$ballots[r$from == "ALP" & r$x == "LNP"], 100)   # the 100 ranking neither are not counted
  expect_false("LNP" %in% r$from)                                  # Coalition's own voters are not a class to split
  expect_equal(unique(r$senate), "fed2022")
  expect_equal(nrow(senate_onp_rates("fed2016", dir = d)), 0L)     # no ballot-level Senate file before 2 July 2016
  expect_error(senate_onp_rates("vic2018", dir = d), "senate-four-order-2016-VIC")   # needs fed2016's file, absent here
})

test_that("AUSPOL_ONP_FLOW_CAL_NEFF=1 counts elections at their recency weight in the shrink weight", {
  # two elections measuring (ALP, LNP): one at the target's date (weight 1), one 4 years earlier (weight 0.25 at hl 2)
  hist <- data.table::data.table(election = c("sa2026", "sa2026", "sa2022", "sa2022"), event_id = c("a", "a", "b", "b"),
                                 from = "ALP", surv = "LNP+ONP", to = c("LNP", "ONP", "LNP", "ONP"), votes = c(80, 20, 60, 40))
  d <- election_dates()
  r <- onp_pair_rates(hist, d[["sa2026"]], 2, d)
  expect_equal(r$n_elec[r$from == "ALP" & r$x == "LNP"], 2L)
  age <- as.numeric(d[["sa2026"]] - d[["sa2022"]]) / 365.25
  expect_equal(r$n_eff[r$from == "ALP" & r$x == "LNP"], 1 + 0.5^(age / 2))
})

test_that("a state with no One Nation group on its Senate ballot is left out (not read as Coalition above One Nation)", {
  d <- withr::local_tempdir()
  for (st in c("NSW", "NT", "QLD", "SA", "TAS", "VIC", "WA"))
    sen_fixture(d, 2022, st, list(name = rep("Australian Labor Party", 2), order = c("ALP>COAL>ONP", "ALP>ONP>COAL"), n = c(60, 40)))
  # ACT: One Nation not on the ballot, so no paper can rank it; every Labor paper ranking the Coalition would count as
  # "Coalition above One Nation" if the state were kept
  sen_fixture(d, 2022, "ACT", list(name = "Australian Labor Party", order = "ALP>COAL", n = 1000))
  r <- senate_onp_rates("fed2025", dir = d)
  expect_equal(r$r_sen[r$from == "ALP" & r$x == "LNP"], 0.6, tolerance = 1e-3)
  expect_false(grepl("ACT", r$state[1]))
  # a state target with no One Nation group at all: no anchor (falls back), never 100%
  d2 <- withr::local_tempdir()
  sen_fixture(d2, 2022, "NT", list(name = "Australian Labor Party", order = "ALP>COAL", n = 1000))
  expect_equal(nrow(senate_onp_rates("nt2024", dir = d2)), 0L)
})

test_that("anchor: cells start from the Senate rate, move toward history by E/(E+k), totals kept; off is unchanged", {
  ov <- list(list("ALP|LNP+ONP" = c(LNP = 0.55, ONP = 0.45), "GRN|ALP+LNP+ONP" = c(ALP = 0.6, LNP = 0.2, ONP = 0.2)))
  rates <- data.table::data.table(from = c("ALP", "GRN"), x = "LNP", r_hist = c(0.6, 0.5), n_elec = c(5L, 0L),
                                  n_excl = 1L, r_min = 0, r_max = 1)
  anchor <- data.table::data.table(from = c("ALP", "GRN"), x = "LNP", r_sen = c(0.75, 0.9))
  out <- onp_flow_cal_apply(ov, rates, 20, "test", anchor = anchor)
  v <- out[[1]][["ALP|LNP+ONP"]]
  expect_equal(v[["LNP"]] / (v[["LNP"]] + v[["ONP"]]), 0.75 + 5 / 25 * (0.6 - 0.75))
  expect_equal(sum(v), 1)
  g <- out[[1]][["GRN|ALP+LNP+ONP"]]
  # three left: the Coalition:One Nation ratio is the Senate rate (no history elections), moved INSIDE the Coalition +
  # One Nation share only. Labor's share is untouched: a Senate ranking of the Coalition against One Nation says nothing
  # about Labor. (The first version rescaled all three together and took Labor from 0.60 to 0.23; amendment 5.)
  expect_equal(g[["ALP"]], 0.6)
  expect_equal(g[["LNP"]] + g[["ONP"]], 0.4)
  expect_equal(g[["LNP"]] / (g[["LNP"]] + g[["ONP"]]), 0.9)
  # no anchor argument: the shipped calibration exactly
  expect_identical(onp_flow_cal_apply(ov, rates, 20, "test"), onp_flow_cal_apply(ov, rates, 20, "test", anchor = NULL))
})
