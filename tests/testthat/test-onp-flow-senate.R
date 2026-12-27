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

# AUSPOL_ONP_FLOW_SENATE_COND (R/onp_flow_senate.R senate_cond_rates; prereg-onp-flow-vic-conditioned-2026-12-01.md)
test_that("conditioned Senate rate: only papers whose top of the same survivors is the Coalition or One Nation", {
  d <- withr::local_tempdir()
  sen_fixture(d, 2022, "VIC", list(name = rep("The Greens", 5),
                                   order = c("GRN>ALP>COAL>ONP", "GRN>COAL>ALP>ONP", "GRN>ONP>ALP>COAL", "GRN>ALP>ONP>COAL", "GRN"),
                                   n = c(500, 100, 50, 300, 50)))
  r <- senate_cond_rates("vic2022", dir = d)
  g <- function(ex) r$r_sen[r$from == "GRN" & r$x == "LNP" & r$extra == ex]
  # pairwise: every paper ranking either; Coalition above One Nation 600 of 950
  expect_equal(g(""), (600 + 0.5) / (950 + 1))
  expect_equal(g(""), senate_onp_rates("vic2022", dir = d)$r_sen[1])   # identical to the shipped anchor
  # Labor also alive: only the papers ranking the Coalition or One Nation above Labor count (100 Coalition, 50 One Nation)
  expect_equal(g("ALP"), (100 + 0.5) / (150 + 1))
  expect_false(any(r$from == "GRN" & grepl("GRN", r$extra)))          # a class is never conditioned on itself
  expect_equal(senate_cond_extra(c("ALP", "LNP", "ONP"), "LNP"), list(extra = "ALP", level = "full"))
  expect_equal(senate_cond_extra(c("ALP", "IND", "LNP", "ONP"), "LNP"), list(extra = "ALP", level = "partial"))
  expect_equal(senate_cond_extra(c("IND", "LNP", "ONP"), "LNP"), list(extra = "", level = "none"))
  expect_equal(senate_cond_extra(c("LNP", "NAT", "ONP"), "LNP"), list(extra = "", level = "pair"))
  # applied: a three-left cell takes the conditioned rate inside the Coalition + One Nation share; final two unchanged
  ov <- list(list("GRN|ALP+LNP+ONP" = c(ALP = 0.6, LNP = 0.2, ONP = 0.2), "GRN|LNP+ONP" = c(LNP = 0.5, ONP = 0.5)))
  rates0 <- data.table::data.table(from = character(), x = character(), r_hist = numeric(), n_elec = integer())
  anchor <- senate_onp_rates("vic2022", dir = d)
  out <- onp_flow_cal_apply(ov, rates0, 20, "test", anchor = anchor, anchor_cond = r)
  m <- out[[1]][["GRN|ALP+LNP+ONP"]]; f2 <- out[[1]][["GRN|LNP+ONP"]]
  expect_equal(m[["LNP"]] / (m[["LNP"]] + m[["ONP"]]), g("ALP"))
  expect_equal(m[["ALP"]], 0.6)
  expect_equal(f2[["LNP"]], g(""))
  # off (anchor_cond NULL): the multi cell keeps the pairwise rate
  out0 <- onp_flow_cal_apply(ov, rates0, 20, "test", anchor = anchor)
  m0 <- out0[[1]][["GRN|ALP+LNP+ONP"]]
  expect_equal(m0[["LNP"]] / (m0[["LNP"]] + m0[["ONP"]]), g(""))
  # a BROKEN conditioning (extra ignored) must be caught by this test: the two rates differ here
  expect_false(isTRUE(all.equal(g("ALP"), g(""))))
})

test_that("conditioned Senate rate: \"0\" is byte-identical, needs the anchor, bad values stop", {
  sen_dir <- tryCatch(file.path(pkg_root(), "external", "reference", "upper-house", "derived"), error = function(e) "")
  skip_if_not(nzchar(sen_dir) && file.exists(file.path(sen_dir, "senate-four-order-2025-VIC.csv")), "Senate four-order files not available")
  ov <- list(list("ALP|LNP+ONP" = c(LNP = 0.55, ONP = 0.45), "GRN|ALP+LNP+ONP" = c(ALP = 0.6, LNP = 0.2, ONP = 0.2)))
  hist <- rbind(gap_hist("fed2022", "ALP", "LNP+ONP", 0.6), gap_hist("sa2026", "ALP", "LNP+ONP", 0.7))
  utils::capture.output(o0 <- withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE = "1", AUSPOL_ONP_FLOW_SENATE_COND = "0"), onp_flow_cal(ov, hist, "vic2026")))
  lg <- utils::capture.output(o1 <- withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE = "1", AUSPOL_ONP_FLOW_SENATE_COND = "1"), onp_flow_cal(ov, hist, "vic2026")))
  # unset = the shipped default ("1" since 1 Dec 2026, Pete's call)
  utils::capture.output(oNA <- withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE = "1", AUSPOL_ONP_FLOW_SENATE_COND = NA), onp_flow_cal(ov, hist, "vic2026")))
  expect_identical(oNA, o1)
  expect_true(any(grepl("^OSC1 vic2026", lg)))
  expect_identical(o1[[1]][["ALP|LNP+ONP"]], o0[[1]][["ALP|LNP+ONP"]])          # final two: no other survivor, unchanged
  expect_false(isTRUE(all.equal(o1[[1]][["GRN|ALP+LNP+ONP"]], o0[[1]][["GRN|ALP+LNP+ONP"]])))
  expect_error(withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE_COND = "2"), onp_flow_senate_cond_on()), "must be")
  expect_error(withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE = "0", AUSPOL_ONP_FLOW_SENATE_COND = "1"),
                                  onp_flow_cal(ov, hist, "vic2026")), "needs AUSPOL_ONP_FLOW_SENATE=1")
})

# AUSPOL_ONP_FLOW_TCP_HIST (R/onp_flow_cal.R onp_tcp_hist_add; scripts/build_tcp_composite_flows.R)
tcp_rows <- function(el, r = 0.8) data.table::data.table(election = el, seat = "X", round = NA_integer_,
  event_id = paste(el, "X", "tcp", "ALP", sep = "|"), from = "ALP", surv = "LNP+ONP", to = c("LNP", "ONP"),
  votes = c(r, 1 - r) * 1000, y = c(r, 1 - r), basis = "tcp_composite")

test_that("two-candidate composite history: only elections strictly before the target, never one already in hist", {
  f <- withr::local_tempfile(fileext = ".csv")
  data.table::fwrite(rbind(tcp_rows("sa2026", 0.7), tcp_rows("vic2026", 0.81), tcp_rows("nsw2027", 0.99)), f)
  hist <- gap_hist("fed2025", "ALP", "LNP+ONP", 0.6)
  # vic2026 as the target: its own composite (and nsw2027's, later) can never reach the history
  utils::capture.output(h_vic <- onp_tcp_hist_add(hist, "vic2026", file = f))
  expect_setequal(unique(h_vic$election), c("fed2025", "sa2026"))
  # nsw2027: vic2026 joins
  utils::capture.output(h_nsw <- onp_tcp_hist_add(hist, "nsw2027", file = f))
  expect_setequal(unique(h_nsw$election), c("fed2025", "sa2026", "vic2026"))
  # an election whose distribution of preferences is already in hist is not added twice
  utils::capture.output(h2 <- onp_tcp_hist_add(gap_hist("sa2026", "ALP", "LNP+ONP", 0.6), "nsw2027", file = f))
  expect_equal(sum(h2$election == "sa2026"), 2L)
  # THE GUARD FAILS ON BROKEN INPUT: hand it the target's own rows (as if the date filter had been removed)
  expect_error(assert_hist_before(tcp_rows("vic2026"), "vic2026"), "OTC9")
  expect_error(assert_hist_before(tcp_rows("nsw2027"), "vic2026"), "OTC9")
  expect_true(assert_hist_before(tcp_rows("sa2026"), "vic2026"))
  # the rows move the One Nation history rate for nsw2027 and not for vic2026
  d <- election_dates()
  r_vic <- onp_pair_rates(h_vic, d[["vic2026"]], 2, d); r_nsw <- onp_pair_rates(h_nsw, d[["nsw2027"]], 2, d)
  expect_equal(r_vic$n_elec[r_vic$from == "ALP" & r_vic$x == "LNP"], 2L)
  expect_equal(r_nsw$n_elec[r_nsw$from == "ALP" & r_nsw$x == "LNP"], 3L)
  expect_error(withr::with_envvar(c(AUSPOL_ONP_FLOW_TCP_HIST = "yes"), onp_flow_tcp_hist_on()), "must be")
  expect_error(onp_tcp_hist_add(hist, "nsw2027", file = file.path(tempdir(), "no-such-file.csv")), "OTC9")
})

# AUSPOL_ONP_FLOW_SENATE_SHARED (R/onp_flow_shared.R; prereg amendment 1): seats with no cell of their own
test_that("shared-table anchor: a seat with no per-seat cell still gets the anchored split (table, superset, pooled)", {
  d <- withr::local_tempdir()
  sen_fixture(d, 2022, "VIC", list(name = c("The Greens", "The Greens", "Australian Labor Party", "Australian Labor Party"),
                                   order = c("GRN>COAL>ONP", "GRN>ONP>COAL", "ALP>COAL>ONP", "ALP>ONP>COAL"), n = c(8500, 1500, 7000, 3000)))
  parties <- c("ALP", "GRN", "IND", "LNP", "ONP")
  fm <- list(conditional = list("GRN|LNP+ONP" = c(LNP = 0.5, ONP = 0.5)),
             superset = list("IND|LNP+ONP" = c(LNP = 0.4, ONP = 0.6)),
             pooled = list(ALP = c(GRN = 0.3, IND = 0.1, LNP = 0.4, ONP = 0.2), GRN = c(ALP = 0.7, LNP = 0.2, ONP = 0.1),
                           IND = c(ALP = 0.3, GRN = 0.2, LNP = 0.3, ONP = 0.2)))
  hist <- data.table::data.table(election = character(), event_id = character(), from = character(), surv = character(),
                                 to = character(), votes = numeric())
  r_grn <- (8500 + 0.5) / 10001; r_alp <- (7000 + 0.5) / 10001
  out <- withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE = "1", AUSPOL_ONP_FLOW_CAL = "1", AUSPOL_ONP_FLOW_SENATE_COND = "0",
                              AUSPOL_ONP_FLOW_SENATE_ALL = "0", AUSPOL_ONP_FLOW_TCP_HIST = "0"),   # external/ is absent inside R CMD check (CI, PR #298)
    testthat::with_mocked_bindings(onp_anchor_matrix(fm, "vic2022", parties, hist = hist),
                                   senate_onp_rates = function(e, dir = NULL) senate_cond_rates(e, extra_sets = list(character(0)), dir = d)[, extra := NULL]))
  # 1. the shared conditional table: anchored (was 50/50)
  expect_equal(out$conditional[["GRN|LNP+ONP"]][["LNP"]], r_grn)
  # 2. the pooled fallback: ALP|GRN+LNP+ONP is in neither table; written into the superset, Greens share kept, the
  #    Coalition:One Nation split anchored
  v <- out$superset[["ALP|GRN+LNP+ONP"]]
  expect_false(is.null(v))
  expect_equal(v[["GRN"]] / sum(v), 0.3 / 0.9)
  expect_equal(v[["LNP"]] / (v[["LNP"]] + v[["ONP"]]), r_alp)
  expect_equal(out$superset[["ALP|LNP+ONP"]][["LNP"]] / sum(out$superset[["ALP|LNP+ONP"]]), r_alp)
  # 3. no Senate rate for independents' first preferences in this fixture: their superset cell is untouched
  expect_equal(out$superset[["IND|LNP+ONP"]], fm$superset[["IND|LNP+ONP"]])
  # keys without both the Coalition and One Nation are never written
  expect_null(out$superset[["ALP|GRN+LNP"]])
  # BROKEN INPUT: the unanchored matrix fails the same check (so the check can fail)
  expect_false(isTRUE(all.equal(fm$conditional[["GRN|LNP+ONP"]][["LNP"]], r_grn)))
  # off: onp_anchor_args returns the arguments exactly
  a <- list(shares = matrix(1, 1, 5, dimnames = list("s", parties)), matrix = fm)
  expect_identical(withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE_SHARED = "0"), onp_anchor_args("vic2022", a)), a)
  expect_error(withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE_SHARED = "1", AUSPOL_ONP_FLOW_SENATE = "0"), onp_anchor_args("vic2022", a)),
               "needs AUSPOL_ONP_FLOW_SENATE=1")
  expect_error(withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE_SHARED = "x"), onp_flow_senate_shared_on()), "must be")
})

test_that("shared-table anchor: re-anchoring per-seat overrides is idempotent and anchors copied unanchored cells", {
  s <- list(rates = data.table::data.table(from = "ALP", x = "LNP", r_hist = 0.6, n_elec = 5L, n_excl = 1L, r_min = 0, r_max = 1),
            k = 20, anchor = data.table::data.table(from = c("ALP", "GRN"), x = "LNP", r_sen = c(0.75, 0.85)),
            gap = NULL, gap_mode = "0", anchor_cond = NULL)
  ov <- list(list("ALP|LNP+ONP" = c(LNP = 0.5, ONP = 0.5)), list("GRN|LNP+ONP" = c(LNP = 0.5, ONP = 0.5)))
  attr(ov, "sd") <- list(NULL, NULL)
  utils::capture.output(o1 <- onp_anchor_ov(ov, s, "test"))
  utils::capture.output(o2 <- onp_anchor_ov(o1, s, "test"))
  expect_equal(o2, o1)                                                   # idempotent
  expect_equal(o1[[1]][["ALP|LNP+ONP"]][["LNP"]], 0.75 + 5 / 25 * (0.6 - 0.75))
  expect_equal(o1[[2]][["GRN|LNP+ONP"]][["LNP"]], 0.85)                  # a copied, unanchored cell gets anchored
  expect_identical(attr(o1, "sd"), attr(ov, "sd"))                       # attributes kept
  expect_identical(onp_anchor_ov(NULL, s, "test"), NULL)
})

test_that("shared-table anchor: with Liberals and Nationals both alive the Coalition is anchored jointly (idempotent)", {
  s <- list(rates = data.table::data.table(from = character(), x = character(), r_hist = numeric(), n_elec = integer()), k = 20,
            anchor = data.table::data.table(from = "ALP", x = c("LNP", "NAT"), r_sen = 0.75), gap = NULL, gap_mode = "0", anchor_cond = NULL)
  ov <- list(list("ALP|LNP+NAT+ONP" = c(LNP = 0.3, NAT = 0.3, ONP = 0.4)))
  utils::capture.output(o1 <- onp_anchor_ov(ov, s, "t"), o2 <- onp_anchor_ov(o1, s, "t"))
  v <- o1[[1]][["ALP|LNP+NAT+ONP"]]
  expect_equal((v[["LNP"]] + v[["NAT"]]) / sum(v), 0.75)
  expect_equal(v[["LNP"]] / v[["NAT"]], 1)
  expect_equal(o2, o1)
  # the shipped one-pair-at-a-time path (joint_coal = FALSE) is NOT idempotent here: the check above can fail
  r0 <- s$rates
  utils::capture.output(p1 <- onp_flow_cal_apply(ov, r0, 20, "t", anchor = s$anchor), p2 <- onp_flow_cal_apply(p1, r0, 20, "t", anchor = s$anchor))
  expect_false(isTRUE(all.equal(p1, p2)))
})

test_that("senate_cond_rates supports GRN v ONP and senate_onp_own_rates computes ONP voter preference splits", {
  d <- withr::local_tempdir()
  sen_fixture(d, 2022, "NSW", list(
    name = c("Australian Labor Party", "Australian Labor Party", "Pauline Hanson's One Nation", "Pauline Hanson's One Nation"),
    order = c("ALP>GRN>ONP>COAL", "ALP>ONP>GRN>COAL", "ONP>COAL>ALP>GRN", "ONP>ALP>COAL>GRN"),
    n = c(80, 20, 70, 30)
  ))
  r_grn <- senate_cond_rates("nsw2023", a = "GRN", extra_sets = list(character(0)), dir = d)
  expect_equal(r_grn$x[r_grn$from == "ALP"], "GRN")
  expect_equal(r_grn$r_sen[r_grn$from == "ALP"], (80 + 0.5) / (100 + 1))

  own <- senate_onp_own_rates("nsw2023", dir = d)
  expect_equal(own$r_sen[own$a == "COAL" & own$b == "ALP"], (70 + 0.5) / (100 + 1))
  expect_equal(own$ballots[own$a == "COAL" & own$b == "ALP"], 100)

  # onp_flow_cal_apply anchors GRN v ONP cleanly when present in anchor
  ov <- list(list("ALP|GRN+ONP" = c(GRN = 0.50, ONP = 0.50)))
  rates0 <- data.table::data.table(from = character(), x = character(), r_hist = numeric(), n_elec = integer())
  utils::capture.output(out <- onp_flow_cal_apply(ov, rates0, 20, "nsw2023", anchor = r_grn[, .(from, x, r_sen)]))
  expect_equal(out[[1]][["ALP|GRN+ONP"]][["GRN"]], (80 + 0.5) / (100 + 1))
  expect_equal(sum(out[[1]][["ALP|GRN+ONP"]]), 1)

  # AUSPOL_ONP_FLOW_SENATE_ALL=1 multi-party guards:
  # (1) When Coalition is alive alongside ALP+ONP, SENATE_ALL=1 is byte-identical to Coalition-only
  #     (even when ALP has a history calibration row: ALP keeps its normal history pull, LNP:ONP is anchored).
  anc_all <- data.table::data.table(
    from = c("GRN", "GRN", "IND", "IND"),
    x    = c("LNP", "ALP", "ALP", "GRN"),
    r_sen = c(0.80, 0.97, 0.60, 0.70)
  )
  anc_coal <- anc_all[x == "LNP"]
  rates_alp <- data.table::data.table(from = "GRN", x = "ALP", r_hist = 0.90, n_elec = 5L, n_excl = 10L, r_min = 0.8, r_max = 0.95)
  ov3 <- list(list(
    "GRN|ALP+LNP+ONP" = c(ALP = 0.72, LNP = 0.14, ONP = 0.14),
    "IND|ALP+GRN+ONP" = c(ALP = 0.30, GRN = 0.30, ONP = 0.40)
  ))
  utils::capture.output(o_coal <- onp_flow_cal_apply(ov3, rates_alp, 20, "t", anchor = anc_coal, joint_coal = TRUE))
  utils::capture.output(o1 <- onp_flow_cal_apply(ov3, rates_alp, 20, "t", anchor = anc_all, joint_coal = TRUE))
  utils::capture.output(o2 <- onp_flow_cal_apply(o1, rates_alp, 20, "t", anchor = anc_all, joint_coal = TRUE))
  expect_equal(o1[[1]][["GRN|ALP+LNP+ONP"]], o_coal[[1]][["GRN|ALP+LNP+ONP"]])
  # (2) When Coalition is NOT alive (ALP+GRN+ONP), simultaneous odds hits both ratios and is idempotent.
  i3 <- o1[[1]][["IND|ALP+GRN+ONP"]]
  expect_equal(i3[["ALP"]] / (i3[["ALP"]] + i3[["ONP"]]), 0.60, tolerance = 1e-6)
  expect_equal(i3[["GRN"]] / (i3[["GRN"]] + i3[["ONP"]]), 0.70, tolerance = 1e-6)
  expect_equal(sum(i3), 1)
  expect_equal(o2[[1]][["IND|ALP+GRN+ONP"]], i3)

  # Default is now ON (shipped 2026-12-27), and onp_anchor_fill_superset() adds ALP+ONP / GRN+ONP fallback keys
  expect_true(withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE_ALL = NA), onp_flow_senate_all_on()))
  fm_all <- list(conditional = list(), superset = list(),
                 pooled = list(LNP = c(ALP = 0.25, GRN = 0.15, ONP = 0.60), ALP = c(GRN = 0.70, LNP = 0.20, ONP = 0.10)))
  fm_filled <- withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE_ALL = "1"),
                                  onp_anchor_fill_superset(fm_all, c("ALP", "GRN", "LNP", "ONP")))
  expect_false(is.null(fm_filled$superset[["LNP|ALP+ONP"]]))
  expect_false(is.null(fm_filled$superset[["ALP|GRN+ONP"]]))
})

test_that("senate_cond_rates and senate_onp_own_rates drop states where a compared party is unparsed/absent", {
  d <- withr::local_tempdir()
  # Simulate 2022-QLD where GRN is missing from `order` on every row
  sen_fixture(d, 2022, "QLD", list(
    name = c("Australian Labor Party", "Pauline Hanson's One Nation", "Pauline Hanson's One Nation"),
    order = c("ALP>COAL>ONP", "ONP>COAL>ALP", "ONP>ALP>COAL"),
    n = c(100, 70, 30)
  ))
  # GRN v ONP must return 0 rows (NEVER 0.0% GRN over ONP!)
  expect_equal(nrow(senate_cond_rates("qld2024", a = "GRN", dir = d)), 0L)
  # ONP own rates must return COAL vs ALP only, dropping COAL vs GRN and ALP vs GRN (NEVER 100%!)
  own <- senate_onp_own_rates("qld2024", dir = d)
  expect_equal(nrow(own), 1L)
  expect_equal(own$a, "COAL")
  expect_equal(own$b, "ALP")
  expect_equal(own$r_sen, (70 + 0.5) / (100 + 1))
})

test_that("AUSPOL_ONP_FLOW_SENATE_OWN anchors ONP-excluded cells cleanly, preserves other survivors, and is idempotent", {
  expect_false(withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE_OWN = NA), onp_flow_senate_own_on()))
  expect_error(withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE_OWN = "yes"), onp_flow_senate_own_on()), "must be")

  anchor_own <- data.table::data.table(
    from = "ONP", a = c("COAL", "COAL", "ALP"), b = c("ALP", "GRN", "GRN"),
    r_sen = c(0.82, 0.86, 0.72), ballots = c(100000, 100000, 50000), senate = "fed2025", state = "NSW"
  )
  own_rates <- data.table::data.table(
    a = "COAL", b = "ALP", r_hist = 0.62, n_elec = 5L, n_excl = 50L, r_min = 0.55, r_max = 0.72, n_eff = 3.0
  )
  ov <- list(list(
    "ONP|ALP+LNP" = c(ALP = 0.40, LNP = 0.60),
    "ONP|ALP+GRN+LNP" = c(ALP = 0.25, GRN = 0.20, LNP = 0.55),
    "ONP|GRN+LNP" = c(GRN = 0.35, LNP = 0.65),
    "ONP|ALP+GRN" = c(ALP = 0.45, GRN = 0.55),
    "ONP|ALP+LNP+NAT" = c(ALP = 0.30, LNP = 0.42, NAT = 0.28)
  ))
  rates0 <- data.table::data.table(from = character(), x = character(), r_hist = numeric(), n_elec = integer())
  # Off (anchor_own = NULL): byte-identical
  utils::capture.output(o0 <- onp_flow_cal_apply(ov, rates0, 20, "test", anchor_own = NULL))
  expect_identical(o0, ov)

  # On: shrunk toward own_rates for COAL:ALP, pure Senate for COAL:GRN and ALP:GRN
  utils::capture.output(o1 <- onp_flow_cal_apply(ov, rates0, 20, "test", anchor_own = anchor_own, own_rates = own_rates))
  utils::capture.output(o2 <- onp_flow_cal_apply(o1, rates0, 20, "test", anchor_own = anchor_own, own_rates = own_rates))
  expect_equal(o2, o1)  # idempotent!

  exp_ca <- 0.82 + 5 / 25 * (0.62 - 0.82)
  expect_equal(o1[[1]][["ONP|ALP+LNP"]][["LNP"]], exp_ca)
  expect_equal(sum(o1[[1]][["ONP|ALP+LNP"]]), 1)
  # 3-way ALP+GRN+LNP: GRN untouched, COAL:ALP set inside their combined share 0.80
  c3 <- o1[[1]][["ONP|ALP+GRN+LNP"]]
  expect_equal(c3[["GRN"]], 0.20)
  expect_equal(c3[["LNP"]] / (c3[["LNP"]] + c3[["ALP"]]), exp_ca)
  # COAL+GRN (no ALP)
  expect_equal(o1[[1]][["ONP|GRN+LNP"]][["LNP"]], 0.86)
  # ALP+GRN (no COAL)
  expect_equal(o1[[1]][["ONP|ALP+GRN"]][["ALP"]], 0.72)
  # Both LNP & NAT alive: combined Coalition share hits exp_ca, LNP:NAT ratio preserved (42:28 = 1.5)
  cn <- o1[[1]][["ONP|ALP+LNP+NAT"]]
  expect_equal((cn[["LNP"]] + cn[["NAT"]]) / sum(cn), exp_ca)
  expect_equal(cn[["LNP"]] / cn[["NAT"]], 0.42 / 0.28)

  # onp_anchor_fill_superset populates ONP|... fallback keys when OWN=1
  fm_own <- list(conditional = list(), superset = list(),
                 pooled = list(ONP = c(ALP = 0.35, GRN = 0.05, LNP = 0.60)))
  fm_f <- withr::with_envvar(c(AUSPOL_ONP_FLOW_SENATE_OWN = "1"),
                             onp_anchor_fill_superset(fm_own, c("ALP", "GRN", "LNP", "ONP")))
  expect_false(is.null(fm_f$superset[["ONP|ALP+LNP"]]))
  expect_false(is.null(fm_f$superset[["ONP|ALP+GRN"]]))
})
