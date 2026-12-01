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

# AUSPOL_ONP_FLOW_SENATE_GAP (R/onp_flow_senate.R senate_house_gap_*; prereg-onp-senate-house-gap-2026-12-01.md)
gap_hist <- function(el, from, surv, r_house, n = 10000) {
  data.table::data.table(election = el, event_id = paste(el, from, surv), from = from, surv = surv,
                         to = c("LNP", "ONP"), votes = c(r_house, 1 - r_house) * n)
}

test_that("Senate-to-House gap: a planted logit gap is recovered, per cell type, from earlier elections only", {
  d <- withr::local_tempdir()
  sen_fixture(d, 2022, "VIC", list(name = "Australian Labor Party", order = c("ALP>COAL>ONP", "ALP>ONP>COAL"), n = c(7500, 2500)))
  sen_fixture(d, 2025, "SA", list(name = "Australian Labor Party", order = c("ALP>COAL>ONP", "ALP>ONP>COAL"), n = c(6000, 4000)))
  r_vic <- (7500 + 0.5) / 10001; r_sa <- (6000 + 0.5) / 10001
  hist <- rbind(gap_hist("vic2022", "ALP", "LNP+ONP", plogis(qlogis(r_vic) + 0.5)),
                gap_hist("sa2026", "ALP", "LNP+ONP", plogis(qlogis(r_sa) + 0.5)),
                gap_hist("vic2022", "ALP", "IND+LNP+ONP", plogis(qlogis(r_vic) - 1)),
                gap_hist("sa2026", "ALP", "IND+LNP+ONP", plogis(qlogis(r_sa) - 1)))
  obs <- senate_house_gap_obs(hist, dir = d)
  expect_setequal(obs$election, c("vic2022", "sa2026"))
  expect_equal(obs$gap[obs$type == "final2"], c(0.5, 0.5), tolerance = 1e-3)
  fit <- senate_house_gap_fit(obs)
  expect_equal(senate_house_gap_for(fit, "ALP", "final2"), 0.5, tolerance = 1e-3)
  expect_equal(senate_house_gap_for(fit, "ALP", "multi"), -1, tolerance = 1e-3)
  expect_equal(senate_house_gap_for(fit, "GRN", "final2"), 0.5, tolerance = 1e-3)   # no observation: the type mean
  expect_equal(senate_house_gap_for(fit[0], "ALP", "final2"), 0)                    # nothing measured: no shift
  # applied: an anchored final-two cell starts at plogis(qlogis(r_sen) + gap); "final2" leaves the multi cell on r_sen
  ov <- list(list("ALP|LNP+ONP" = c(LNP = 0.5, ONP = 0.5), "ALP|IND+LNP+ONP" = c(IND = 0.5, LNP = 0.25, ONP = 0.25)))
  anchor <- data.table::data.table(from = "ALP", x = "LNP", r_sen = 0.75)
  rates0 <- data.table::data.table(from = character(), x = character(), r_hist = numeric(), n_elec = integer())
  out <- onp_flow_cal_apply(ov, rates0, 20, "test", anchor = anchor, gap = fit, gap_mode = "final2")
  v <- out[[1]][["ALP|LNP+ONP"]]; m <- out[[1]][["ALP|IND+LNP+ONP"]]
  expect_equal(v[["LNP"]] / sum(v), plogis(qlogis(0.75) + senate_house_gap_for(fit, "ALP", "final2")))
  expect_equal(m[["LNP"]] / (m[["LNP"]] + m[["ONP"]]), 0.75)
  expect_equal(m[["IND"]], 0.5)
  out1 <- onp_flow_cal_apply(ov, rates0, 20, "test", anchor = anchor, gap = fit, gap_mode = "1")
  m1 <- out1[[1]][["ALP|IND+LNP+ONP"]]
  expect_equal(m1[["LNP"]] / (m1[["LNP"]] + m1[["ONP"]]), plogis(qlogis(0.75) + senate_house_gap_for(fit, "ALP", "multi")))
})

test_that("Senate-to-House gap: \"0\" is byte-identical, the target's own count can never reach the fit, bad modes stop", {
  # reads the tracked Senate files under external/, which R CMD check's copy of the package does not carry
  sen_dir <- tryCatch(file.path(pkg_root(), "external", "reference", "upper-house", "derived"), error = function(e) "")
  skip_if_not(nzchar(sen_dir) && file.exists(file.path(sen_dir, "senate-four-order-2025-VIC.csv")), "Senate four-order files not available")
  ov <- list(list("ALP|LNP+ONP" = c(LNP = 0.55, ONP = 0.45), "GRN|ALP+LNP+ONP" = c(ALP = 0.6, LNP = 0.2, ONP = 0.2)))
  hist <- rbind(gap_hist("fed2022", "ALP", "LNP+ONP", 0.6), gap_hist("sa2026", "ALP", "LNP+ONP", 0.7))
  base <- withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE = "1", AUSPOL_ONP_FLOW_SENATE_GAP = NA),
                             utils::capture.output(o0 <- onp_flow_cal(ov, hist, "vic2026")))
  withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE = "1", AUSPOL_ONP_FLOW_SENATE_GAP = "0"),
                     utils::capture.output(o00 <- onp_flow_cal(ov, hist, "vic2026")))
  expect_identical(o00, o0)
  lg <- withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE = "1", AUSPOL_ONP_FLOW_SENATE_GAP = "1"),
                           utils::capture.output(o1 <- onp_flow_cal(ov, hist, "vic2026")))
  expect_true(any(grepl("^OSG1 vic2026", lg)))
  expect_false(isTRUE(all.equal(o1, o0)))
  # the target's (or a later) election in hist: refused, never fitted
  bad <- rbind(hist, gap_hist("vic2026", "ALP", "LNP+ONP", 0.8))
  expect_error(withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE = "1", AUSPOL_ONP_FLOW_SENATE_GAP = "1"),
                                  utils::capture.output(onp_flow_cal(ov, bad, "vic2026"))), "OSG9")
  # fitted only from what hist holds: dropping sa2026 changes the fit (it is read), adding nothing else
  o_fed <- senate_house_gap_obs(hist[hist$election == "fed2022"])
  expect_identical(unique(o_fed$election), "fed2022")
  expect_error(withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE_GAP = "2"), onp_flow_senate_gap_mode()), "must be")
  expect_error(withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE = "0", AUSPOL_ONP_FLOW_SENATE_GAP = "1"),
                                  onp_flow_cal(ov, hist, "vic2026")), "needs AUSPOL_ONP_FLOW_SENATE=1")
})
