# R/flow_ranking.R: one ranking model for preference flows (docs/plans/prereg-flow-ranking-model-2026-12-01.md)

fr_fit_stub <- function(pi, worths) {
  # a fit object with ONE excluded class (GRN) and hand-set groups; worths: groups x classes on the exp scale
  K <- length(.FR_CLASSES)
  th <- matrix(-30, nrow(worths), K, dimnames = list(NULL, .FR_CLASSES))
  th[, colnames(worths)] <- log(worths)
  list(by_from = list(GRN = list(mu = stats::setNames(numeric(K), .FR_CLASSES), delta = th, pi = pi,
                                 gamma = stats::setNames(numeric(K), .FR_CLASSES))), classes = .FR_CLASSES)
}

fr_tx <- function(election, seat, from, shares, votes = 10000, round = 1L) {
  data.frame(election = election, seat = seat, round = round, from = from, to = names(shares),
             votes = votes * as.numeric(shares), stringsAsFactors = FALSE)
}

# the two-group truth used below: Greens voters, 60% "left" and 40% "protest"
FR_TRUE <- list(pi = c(0.6, 0.4), th = rbind(c(ALP = 2, LNP = 0, ONP = -2), c(ALP = -1, LNP = 0.5, ONP = 1.5)))
fr_true_split <- function(S) {
  p <- vapply(1:2, function(g) { e <- exp(FR_TRUE$th[g, S]); e / sum(e) }, numeric(length(S)))
  stats::setNames(as.numeric(p %*% FR_TRUE$pi), S)
}
fr_true_tx <- function(cells, elections = c("xx2010", "xx2012", "xx2014", "yy2013")) {
  out <- list()
  for (e in elections) for (ci in seq_along(cells)) for (s in 1:5)
    out[[length(out) + 1L]] <- fr_tx(e, paste0("seat", ci, "_", s), "GRN", fr_true_split(cells[[ci]]), round = ci)
  do.call(rbind, out)
}
fr_true_senate <- function(election = "fed2013", n = 1e6) {
  perms <- list(c("ALP", "LNP", "ONP"), c("ALP", "ONP", "LNP"), c("LNP", "ALP", "ONP"), c("LNP", "ONP", "ALP"),
                c("ONP", "ALP", "LNP"), c("ONP", "LNP", "ALP"))
  pr <- vapply(perms, function(o) sum(FR_TRUE$pi * vapply(1:2, function(g) {
    w <- exp(FR_TRUE$th[g, ]); (w[[o[1]]] / sum(w)) * (w[[o[2]]] / (w[[o[2]]] + w[[o[3]]]))
  }, 0)), 0)
  data.frame(election = election, state = "XX", from = "GRN", ord = vapply(perms, paste, "", collapse = ">"), n = n * pr,
             day = .fc_dates(election), stringsAsFactors = FALSE)
}

test_that("a hand-worked two-group example: the split between A and B depends on whether C is alive", {
  # group 1 (half the voters): worths ALP 1, LNP 1, ONP 8; group 2: ALP 4, LNP 1, ONP 1
  fit <- fr_fit_stub(c(0.5, 0.5), rbind(c(ALP = 1, LNP = 1, ONP = 8), c(ALP = 4, LNP = 1, ONP = 1)))
  two <- flow_ranking_predict(fit, "GRN", c("ALP", "LNP"))
  # by hand: group 1 splits 1/2 : 1/2, group 2 splits 4/5 : 1/5 -> ALP 0.5 * 0.5 + 0.5 * 0.8 = 0.65
  expect_equal(two, c(ALP = 0.65, LNP = 0.35), tolerance = 1e-9)
  three <- flow_ranking_predict(fit, "GRN", c("ALP", "LNP", "ONP"))
  # group 1: 1/10, 1/10, 8/10; group 2: 4/6, 1/6, 1/6
  expect_equal(three, c(ALP = 0.5 * (0.1 + 4 / 6), LNP = 0.5 * (0.1 + 1 / 6), ONP = 0.5 * (0.8 + 1 / 6)), tolerance = 1e-9)
  # drop-and-rescale of the three-way cell says ALP 0.742 of ALP + LNP; the model says 0.65 once ONP is gone
  expect_equal(unname(three["ALP"] / (three["ALP"] + three["LNP"])), 0.38333333 / 0.51666667, tolerance = 1e-6)
  expect_gt(abs(three[["ALP"]] / (three[["ALP"]] + three[["LNP"]]) - two[["ALP"]]), 0.09)
})

test_that("one group is drop-and-rescale: a subset's split is the larger cell renormalised", {
  fit <- fr_fit_stub(1, rbind(c(ALP = 3, LNP = 2, ONP = 5)))
  three <- flow_ranking_predict(fit, "GRN", c("ALP", "LNP", "ONP"))
  two <- flow_ranking_predict(fit, "GRN", c("ALP", "LNP"))
  expect_equal(two, three[c("ALP", "LNP")] / sum(three[c("ALP", "LNP")]), tolerance = 1e-9)
})

test_that("the gradient matches finite differences, House and Senate together, two groups", {
  cells <- list(c("ALP", "LNP"), c("ALP", "LNP", "ONP"), c("LNP", "ONP"))
  ev <- flow_ranking_events(fr_true_tx(cells))
  sx <- fr_true_senate()
  ords <- sort(unique(sx$ord)); steps <- .fr_steps(ords, "GRN")
  K <- length(.FR_CLASSES)
  d <- list(A = ev$V / rowSums(ev$V), M = (ev$V > 0) * 1, w = sqrt(rowSums(ev$V)), steps = steps,
            v = sx$n[match(ords, sx$ord)] / 1000, sen_idx = match(c("ALP", "LNP", "ONP"), .FR_CLASSES),
            m0 = numeric(K), G = 2L, pri = .FR_PRIOR)
  set.seed(1)
  par <- stats::rnorm(K + 2 * K + 1 + 3, sd = 0.4)
  o <- .fr_objective(par, d)
  num <- vapply(seq_along(par), function(j) {
    h <- 1e-5; a <- par; b <- par; a[j] <- a[j] + h; b[j] <- b[j] - h
    (.fr_objective(a, d)$value - .fr_objective(b, d)$value) / (2 * h)
  }, 0)
  expect_equal(o$gradient, num, tolerance = 1e-5)
})

test_that("two groups recover a cell never observed; one group cannot (the selection effect)", {
  # House: Greens excluded with {ALP, LNP} and with {ALP, LNP, ONP} alive. NEVER with {LNP, ONP}. Senate: full orders.
  tx <- fr_true_tx(list(c("ALP", "LNP"), c("ALP", "LNP", "ONP")))
  ev <- flow_ranking_events(tx)
  truth <- fr_true_split(c("LNP", "ONP"))[["LNP"]]          # 0.636
  f2 <- flow_ranking_fit(ev, fr_true_senate(), "xx2016", G = 2, lambda = 1)
  f1 <- flow_ranking_fit(ev, fr_true_senate(), "xx2016", G = 1, lambda = 1)
  p2 <- flow_ranking_predict(f2, "GRN", c("LNP", "ONP"))[["LNP"]]
  p1 <- flow_ranking_predict(f1, "GRN", c("LNP", "ONP"))[["LNP"]]
  expect_equal(p2, truth, tolerance = 0.03)
  expect_gt(abs(p1 - truth), 0.10)                            # rescaling is wrong here by construction
  # and the cells it did see are reproduced
  expect_equal(flow_ranking_predict(f2, "GRN", c("ALP", "LNP", "ONP")), fr_true_split(c("ALP", "LNP", "ONP")), tolerance = 0.02)
  # every class has a prediction for every cell, seen or not
  p <- flow_ranking_predict(f2, "ALP", c("GRN", "LNP", "ONP"))
  expect_equal(sum(p), 1); expect_true(all(p > 0))
})

test_that("refits are identical (fixed start, no random numbers)", {
  ev <- flow_ranking_events(fr_true_tx(list(c("ALP", "LNP"), c("ALP", "LNP", "ONP"))))
  a <- flow_ranking_fit(ev, fr_true_senate(), "xx2016", G = 2, lambda = 1)
  b <- flow_ranking_fit(ev, fr_true_senate(), "xx2016", G = 2, lambda = 1)
  expect_identical(a$by_from, b$by_from)
})

test_that("time-forward: a row from the target or later stops the fit, and the cut keeps it out", {
  cells <- list(c("ALP", "LNP"), c("ALP", "LNP", "ONP"))
  clean <- fr_true_tx(cells)
  poison_later <- do.call(rbind, lapply(1:20, function(s) fr_tx("xx2016", paste0("p", s), "GRN", c(ALP = 0.01, LNP = 0.99))))
  ev_all <- flow_ranking_events(rbind(clean, poison_later))
  sen_all <- rbind(fr_true_senate(), transform(fr_true_senate("fed2019"), n = rev(n)))
  day <- .fc_dates("xx2016")
  # handed directly, the target's own events and a later Senate file are errors
  expect_error(flow_ranking_fit(ev_all, fr_true_senate(), "xx2016"), "FRK9!.*on or after the target")
  expect_error(flow_ranking_fit(flow_ranking_events(clean), sen_all, "xx2016"), "FRK9!.*Senate ballots dated on or after")
  # through the cut, the poisoned rows change nothing
  cut <- flow_ranking_before(ev_all, sen_all, day)
  expect_false(any(cut$ev$key$election == "xx2016")); expect_false(any(cut$senate$election == "fed2019"))
  f_cut <- flow_ranking_fit(cut$ev, cut$senate, "xx2016")
  f_clean <- flow_ranking_fit(flow_ranking_events(clean), fr_true_senate(), "xx2016")
  expect_identical(f_cut$by_from, f_clean$by_from)
  # THE CHECK CAN FAIL: the same poison dated BEFORE the target does move the prediction
  poison_before <- transform(poison_later, election = "xx2015")
  f_leak <- flow_ranking_fit(flow_ranking_events(rbind(clean, poison_before)), fr_true_senate(), "xx2016")
  expect_gt(abs(flow_ranking_predict(f_leak, "GRN", c("ALP", "LNP"))[["ALP"]] -
                flow_ranking_predict(f_clean, "GRN", c("ALP", "LNP"))[["ALP"]]), 0.05)
})

test_that("events: exhausted votes dropped, NAT read as LNP, one-destination exclusions dropped, unknown classes stop", {
  tx <- rbind(fr_tx("xx2010", "a", "GRN", c(ALP = 0.5, LNP = 0.2, NAT = 0.2, EXH = 0.1)),
              fr_tx("xx2010", "b", "GRN", c(ALP = 1)))
  ev <- flow_ranking_events(tx)
  expect_equal(nrow(ev$V), 1L)
  expect_equal(unname(ev$V[1, c("ALP", "LNP")]), c(5000, 4000))
  expect_equal(sum(ev$V), 9000)
  expect_error(flow_ranking_events(fr_tx("xx2010", "a", "GRN", c(ALP = 0.5, ZZZ = 0.5))), "unknown class")
})

test_that("thin evidence falls back to one group: with a handful of small exclusions the groups barely separate", {
  tx <- rbind(fr_tx("xx2010", "a", "GRN", c(ALP = 0.7, LNP = 0.3), votes = 50),
              fr_tx("xx2010", "b", "GRN", c(ALP = 0.5, LNP = 0.2, ONP = 0.3), votes = 50))
  f <- flow_ranking_fit(flow_ranking_events(tx), NULL, "xx2016", G = 2, lambda = 0)
  three <- flow_ranking_predict(f, "GRN", c("ALP", "LNP", "ONP")); two <- flow_ranking_predict(f, "GRN", c("ALP", "LNP"))
  expect_lt(abs(three[["ALP"]] / (three[["ALP"]] + three[["LNP"]]) - two[["ALP"]]), 0.05)
})

test_that("the real Senate files parse and the real corpus fits, time-forward", {
  skip_if_not(file.exists(file.path(pkg_root(), "external", "reference", "upper-house", "derived", "senate-four-order-2025-VIC.csv")),
              "Senate four-order files not present")
  skip_if_not(all(file.exists(election_data_path(.FC_FILES))), "transfer files not present")
  sen <- flow_ranking_senate()
  expect_setequal(unique(sen$election), c("fed2016", "fed2019", "fed2022", "fed2025"))
  expect_true(all(sen$from %in% .FR_CLASSES))
  expect_false(any(mapply(function(f, o) f %in% strsplit(o, ">", fixed = TRUE)[[1]], sen$from, sen$ord)))   # own party removed
  ev <- flow_ranking_events_all()
  expect_gt(nrow(ev$V), 9000)
  cut <- flow_ranking_before(ev, sen, .fc_dates("vic2018"))
  expect_setequal(unique(cut$senate$election), "fed2016")
  f <- flow_ranking_fit(cut$ev, cut$senate, "vic2018", G = 2, lambda = 1)
  expect_true(all(vapply(f$by_from, function(b) all(is.finite(b$mu)) && abs(sum(b$pi) - 1) < 1e-9, TRUE)))
  # Greens between Labor and the Coalition: about four in five to Labor in every count on record
  p <- flow_ranking_predict(f, "GRN", c("ALP", "LNP"))
  expect_gt(p[["ALP"]], 0.7); expect_lt(p[["ALP"]], 0.92)
})

test_that("the switch: off is untouched, fill adds only missing cells, all replaces, and a bad arm stops", {
  fit <- fr_fit_stub(c(0.5, 0.5), rbind(c(ALP = 1, LNP = 1, ONP = 8), c(ALP = 4, LNP = 1, ONP = 1)))
  fit$by_from$ALP <- fit$by_from$LNP <- fit$by_from$ONP <- fit$by_from$GRN
  parties <- c("ALP", "GRN", "LNP", "ONP")
  cells <- flow_ranking_cells(fit, parties)
  # 4 excluded parties x (3 pairs + 1 triple) of the other three
  expect_length(cells, 16L)
  expect_equal(unname(cells[["GRN|ALP+LNP"]]), c(65, 35), tolerance = 1e-9)
  expect_equal(names(cells[["GRN|ALP+LNP+ONP"]]), c("ALP", "LNP", "ONP"))
  expect_true(all(vapply(cells, function(v) abs(sum(v) - 100) < 1e-9, TRUE)))
  fm <- list(conditional = list("GRN|ALP+LNP" = c(ALP = 80, LNP = 20)), pooled = list(), multiplicity = FALSE)
  testthat::local_mocked_bindings(flow_ranking_for = function(...) fit)
  withr::local_envvar(AUSPOL_FLOW_RANKING = "0")
  expect_identical(flow_ranking_matrix(fm, "xx2016", parties), fm)
  expect_identical(flow_ranking_args("xx2016", list(1, matrix = fm)), list(1, matrix = fm))
  withr::local_envvar(AUSPOL_FLOW_RANKING = "fill")
  expect_output(m <- flow_ranking_matrix(fm, "xx2016", parties), "FRK2 xx2016 AUSPOL_FLOW_RANKING=fill: 16 modelled cells over 4 parties; 15 added")
  expect_equal(m$conditional[["GRN|ALP+LNP"]], c(ALP = 80, LNP = 20))            # the table's own cell is kept
  expect_equal(unname(m$conditional[["GRN|ALP+LNP+ONP"]]), unname(cells[["GRN|ALP+LNP+ONP"]]))
  withr::local_envvar(AUSPOL_FLOW_RANKING = "all", AUSPOL_XGB_FLOWS = "1")
  expect_error(flow_ranking_matrix(fm, "xx2016", parties), "needs AUSPOL_XGB_FLOWS=0")
  withr::local_envvar(AUSPOL_XGB_FLOWS = "0")
  expect_output(m <- flow_ranking_matrix(fm, "xx2016", parties), "1 already there and REPLACED")
  expect_equal(unname(m$conditional[["GRN|ALP+LNP"]]), c(65, 35), tolerance = 1e-9)
  withr::local_envvar(AUSPOL_FLOW_RANKING = "sometimes")
  expect_error(flow_ranking_mode(), "must be")
})

test_that("NAT takes the LNP worth as its own alternative; an unknown class stops", {
  fit <- fr_fit_stub(1, rbind(c(ALP = 2, LNP = 1, ONP = 1)))
  p <- flow_ranking_predict(fit, "GRN", c("ALP", "LNP", "NAT"))
  expect_equal(p, c(ALP = 0.5, LNP = 0.25, NAT = 0.25), tolerance = 1e-9)
  expect_error(flow_ranking_predict(fit, "GRN", c("ALP", "ZZZ")), "no ranking model for class")
})

test_that("all mode: a per-seat copy of the old shared table does not hide the model; a card-changed cell is kept", {
  old <- list("GRN|ALP+LNP" = c(ALP = 80, LNP = 20), "LNP|ALP+GRN" = c(ALP = 60, GRN = 40))
  new <- list("GRN|ALP+LNP" = c(ALP = 65, LNP = 35), "LNP|ALP+GRN" = c(ALP = 55, GRN = 45), "GRN|ALP+ONP" = c(ALP = 90, ONP = 10))
  # seat a: the how-to-vote step copied the whole old table and changed the Liberal row; seat b has no override
  ov <- list(a = list("GRN|ALP+LNP" = c(ALP = 80, LNP = 20), "LNP|ALP+GRN" = c(ALP = 35, GRN = 65)), b = NULL)
  withr::local_envvar(AUSPOL_FLOW_RANKING = "fill")
  expect_identical(flow_ranking_unshadow(ov, old, new, "xx2016"), ov)          # only "all" acts
  withr::local_envvar(AUSPOL_FLOW_RANKING = "all")
  expect_output(out <- flow_ranking_unshadow(ov, old, new, "xx2016"), "FRK3 xx2016 .*1 copies of old shared-table cells replaced by the model's in 1 seat")
  expect_equal(out$a[["GRN|ALP+LNP"]], c(ALP = 65, LNP = 35))                  # the stale copy now carries the model
  expect_equal(out$a[["LNP|ALP+GRN"]], c(ALP = 35, GRN = 65))                  # the card's cell is untouched
  expect_null(out$b)
  expect_null(flow_ranking_unshadow(NULL, old, new, "xx2016"))
})

# ---- amendment 1: the Senate sets the One Nation level; One Nation recency ------------------------------------------

fr_level_senate <- function(election = "fed2013", state = "XX") {
  data.frame(election = election, state = state, from = "GRN", ord = c("ALP>LNP>ONP", "ONP>LNP", "ALP"), n = c(60, 30, 10),
             day = .fc_dates(election), stringsAsFactors = FALSE)
}

test_that("Senate level rows: a hand count, the latest election only, the target's state only, no One Nation group no row", {
  lv <- flow_ranking_senate_level(fr_level_senate(), "xx")
  # Coalition v One Nation: 90 papers rank either (60 + 30), 60 put the Coalition above -> (60 + 0.5) / (90 + 1)
  expect_equal(lv$a[lv$p == "LNP"], 60.5 / 91); expect_equal(lv$n[lv$p == "LNP"], 90)
  # Labor v One Nation: all 100 rank either; Labor above on 60 + 10 (One Nation unranked counts as below)
  expect_equal(lv$a[lv$p == "ALP"], 70.5 / 101); expect_equal(lv$n[lv$p == "ALP"], 100)
  expect_false("GRN" %in% lv$p)                                   # never the class's own party
  two <- rbind(fr_level_senate("fed2010"), transform(fr_level_senate("fed2013"), n = c(10, 80, 10)))
  expect_equal(flow_ranking_senate_level(two, "xx")$a[1], 10.5 / 91)          # fed2013, the later one
  expect_equal(nrow(flow_ranking_senate_level(fr_level_senate(state = "YY"), "xx")), 0L)   # another state's papers
  expect_equal(nrow(flow_ranking_senate_level(fr_level_senate(), "fed")), 3L - 1L)         # federal target: every state
  no_onp <- transform(fr_level_senate(), ord = c("ALP>LNP", "LNP", "ALP"))
  expect_equal(nrow(flow_ranking_senate_level(no_onp, "xx")), 0L)             # no paper ranks One Nation: left out
  expect_equal(nrow(flow_ranking_senate_level(NULL, "xx")), 0L)
})

test_that("with no House evidence on the pair the Senate sets the level; House exclusions then pull it away", {
  # House: Greens excluded with only Labor and the Coalition alive, never One Nation
  ev0 <- flow_ranking_events(fr_true_tx(list(c("ALP", "LNP"))))
  sen <- transform(fr_level_senate(), n = n * 1000)   # 90,000 papers: the prior no longer shows
  f0 <- flow_ranking_fit(ev0, sen, "xx2016", G = 2, lambda = 0, sen_level = 0)
  f4 <- flow_ranking_fit(ev0, sen, "xx2016", G = 2, lambda = 0, sen_level = 4)
  p4 <- flow_ranking_predict(f4, "GRN", c("LNP", "ONP"))[["LNP"]]
  expect_equal(p4, 2 / 3, tolerance = 0.02)                                # the Senate share
  expect_gt(abs(flow_ranking_predict(f0, "GRN", c("LNP", "ONP"))[["LNP"]] - 2 / 3), 0.05)   # without it, not
  expect_equal(unname(f4$by_from$GRN$sen_level[["LNP"]]), 60000.5 / 90001)
  expect_null(f4$by_from$ONP$sen_level)                                        # One Nation's own voters: no level row
  # many House exclusions saying 20% move the cell most of the way to 20%
  house <- do.call(rbind, lapply(1:60, function(s) fr_tx("xx2014", paste0("h", s), "GRN", c(LNP = 0.2, ONP = 0.8), votes = 20000)))
  f_h <- flow_ranking_fit(flow_ranking_events(rbind(fr_true_tx(list(c("ALP", "LNP"))), house)), sen, "xx2016", G = 2, lambda = 0, sen_level = 4)
  ph <- flow_ranking_predict(f_h, "GRN", c("LNP", "ONP"))[["LNP"]]
  expect_lt(ph, 0.30); expect_gt(ph, 0.20)
  # time-forward: a Senate file dated after the target cannot set the level
  expect_error(flow_ranking_fit(ev0, fr_level_senate("fed2019"), "xx2016", lambda = 0, sen_level = 4), "FRK9!.*Senate ballots dated on or after")
})

test_that("One Nation recency: a 2-year half-life leans on the recent One Nation exclusions, and leaves other cells alone", {
  old <- do.call(rbind, lapply(1:20, function(s) fr_tx("xx2006", paste0("o", s), "GRN", c(LNP = 0.3, ONP = 0.7))))
  new <- do.call(rbind, lapply(1:20, function(s) fr_tx("xx2015", paste0("n", s), "GRN", c(LNP = 0.7, ONP = 0.3))))
  other <- fr_true_tx(list(c("ALP", "LNP")))
  ev <- flow_ranking_events(rbind(old, new, other))
  f4 <- flow_ranking_fit(ev, NULL, "xx2016", G = 1, lambda = 0)
  f2 <- flow_ranking_fit(ev, NULL, "xx2016", G = 1, lambda = 0, hl_onp = 2)
  p4 <- flow_ranking_predict(f4, "GRN", c("LNP", "ONP"))[["LNP"]]; p2 <- flow_ranking_predict(f2, "GRN", c("LNP", "ONP"))[["LNP"]]
  expect_gt(p2, p4 + 0.02)                                                     # closer to the recent 70%
  expect_lt(p2, 0.70)
  expect_equal(flow_ranking_predict(f2, "GRN", c("ALP", "LNP")), flow_ranking_predict(f4, "GRN", c("ALP", "LNP")), tolerance = 0.01)
})

test_that("the setting switch names a registered setting or stops", {
  withr::local_envvar(AUSPOL_FLOW_RANKING_SET = "d5")
  s <- flow_ranking_setting()
  expect_equal(s$sen_level, 4); expect_equal(s$hl_onp, 2); expect_equal(s$G, 3L); expect_equal(s$name, "d5")
  withr::local_envvar(AUSPOL_FLOW_RANKING_SET = "c11")
  expect_equal(flow_ranking_setting()$sen_level, 0)
  withr::local_envvar(AUSPOL_FLOW_RANKING_SET = "best")
  expect_error(flow_ranking_setting(), "must be one of")
})

# ---- amendment 2: One Nation voters' own Labor / Greens v Coalition level from their Senate papers -------------------

fr_own_senate <- function(election = "fed2013", state = "XX") {
  # One Nation first-preference papers (own party already removed from the order), plus one Greens row so the state
  # has a paper ranking One Nation
  data.frame(election = election, state = state, from = c("ONP", "ONP", "ONP", "ONP", "GRN"),
             ord = c("LNP>ALP>GRN", "ALP>LNP", "LNP", "GRN", "ALP>ONP"), n = c(50000, 20000, 20000, 10000, 1000),
             day = .fc_dates(election), stringsAsFactors = FALSE)
}

test_that("One Nation voters' own level rows: a hand count, against the Coalition, ranked beats unranked", {
  lv <- flow_ranking_senate_level(fr_own_senate(), "xx")
  own <- lv[lv$from == "ONP", ]
  expect_setequal(own$p, c("ALP", "GRN")); expect_true(all(own$q == "LNP"))
  # Labor v Coalition: 90,000 papers rank either (the 10,000 Greens-only papers do not); Labor above on 20,000
  expect_equal(own$a[own$p == "ALP"], 20000.5 / 90001); expect_equal(own$n[own$p == "ALP"], 90000)
  # Greens v Coalition: all 100,000 rank either (Greens on rows 1 and 4, the Coalition on rows 1 to 3); Greens above
  # only on the 10,000 Greens-only papers
  expect_equal(own$a[own$p == "GRN"], 10000.5 / 100001); expect_equal(own$n[own$p == "GRN"], 100000)
  expect_true(all(lv$q[lv$from == "GRN"] == "ONP"))               # the other classes' rows are still against One Nation
})

test_that("the own rows set One Nation's Labor v Coalition split only when asked, and move no other class", {
  # House: One Nation never excluded; Greens excluded with Labor and the Coalition alive
  ev0 <- flow_ranking_events(fr_true_tx(list(c("ALP", "LNP"))))
  sen <- fr_own_senate()
  f0 <- flow_ranking_fit(ev0, sen, "xx2016", G = 2, lambda = 0, sen_level = 4, sen_own = 0)
  f1 <- flow_ranking_fit(ev0, sen, "xx2016", G = 2, lambda = 0, sen_level = 4, sen_own = 4)
  expect_null(f0$by_from$ONP$sen_level)
  expect_equal(unname(f1$by_from$ONP$sen_level[["ALP"]]), 20000.5 / 90001)
  expect_equal(flow_ranking_predict(f1, "ONP", c("ALP", "LNP"))[["ALP"]], 2 / 9, tolerance = 0.02)
  expect_gt(abs(flow_ranking_predict(f0, "ONP", c("ALP", "LNP"))[["ALP"]] - 2 / 9), 0.05)
  expect_identical(f1$by_from$GRN, f0$by_from$GRN)                # nothing else moves
  expect_identical(f1$by_from$ALP, f0$by_from$ALP)
  # House exclusions of One Nation saying 60% pull the cell away from the Senate's 22%
  house <- do.call(rbind, lapply(1:60, function(s) fr_tx("xx2014", paste0("h", s), "ONP", c(ALP = 0.6, LNP = 0.4), votes = 20000)))
  f_h <- flow_ranking_fit(flow_ranking_events(rbind(fr_true_tx(list(c("ALP", "LNP"))), house)), sen, "xx2016", G = 2, lambda = 0,
                          sen_level = 4, sen_own = 4)
  ph <- flow_ranking_predict(f_h, "ONP", c("ALP", "LNP"))[["ALP"]]
  expect_gt(ph, 0.40); expect_lt(ph, 0.60)
  # time-forward: a later Senate file cannot set it
  expect_error(flow_ranking_fit(ev0, fr_own_senate("fed2019"), "xx2016", lambda = 0, sen_own = 4), "FRK9!.*Senate ballots dated on or after")
  withr::local_envvar(AUSPOL_FLOW_RANKING_SET = "e1")
  expect_equal(flow_ranking_setting()$sen_own, 4); expect_equal(flow_ranking_setting()$sen_level, 4)
})
