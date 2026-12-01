# AUSPOL_FLOW_CARRY (R/flow_carry.R): carried preference-pair shifts, time-forward.

fc_synth_tx <- function(shift_by_election, elections = names(shift_by_election), seats = 6L, seed = 1L) {
  # Labor excluded, Coalition v One Nation the last two; share to LNP = plogis(qlogis(0.6) + shift); plus a Greens
  # exclusion between Labor and the Coalition (a second pair, unshifted).
  set.seed(seed)
  rows <- list()
  for (e in elections) {
    p <- stats::plogis(stats::qlogis(0.6) + shift_by_election[[e]])
    for (s in seq_len(seats)) {
      n <- 1000
      rows[[length(rows) + 1L]] <- data.table::data.table(election = e, seat = paste0("S", s), round = 3L, from = "ALP",
                                                          to = c("LNP", "ONP"), votes = c(round(n * p), n - round(n * p)))
      rows[[length(rows) + 1L]] <- data.table::data.table(election = e, seat = paste0("S", s), round = 2L, from = "GRN",
                                                          to = c("ALP", "LNP"), votes = c(500, 300))
    }
  }
  data.table::rbindlist(rows)
}

test_that("history recovers a planted shift, sorted pair sign, time-forward", {
  els <- c("vic2006", "vic2010", "vic2014", "vic2018", "vic2022")
  sh <- stats::setNames(c(0, 0, 0, 0, 0.8), els)
  h <- flow_carry_history(flow_carry_events(fc_synth_tx(sh)), hl = 0)
  lo <- h$S[h$S$pair == "LNP|ONP"]
  expect_equal(lo$shift[lo$election == "vic2022"], 0.8, tolerance = 0.01)   # toward LNP, the first-named
  expect_equal(lo$shift[lo$election == "vic2018"], 0, tolerance = 0.01)
  al <- h$S[h$S$pair == "ALP|LNP"]
  expect_equal(al$shift[al$election == "vic2022"], 0, tolerance = 0.01)   # the other pair does not move
  # the first election has no earlier baseline: not scored
  expect_false("vic2006" %in% h$S$election)
})

test_that("the carry for an election does not depend on it or on anything later (leakage)", {
  els <- c("vic2006", "vic2010", "vic2014", "vic2018", "vic2022", "nsw2011", "nsw2015", "nsw2019")
  a <- stats::setNames(c(0, 0.3, -0.2, 0.4, 0.1, 0.2, -0.1, 0.5), els)
  b <- a; b[c("vic2018", "vic2022")] <- c(-2, 2)        # the target and a later election rewritten
  ha <- flow_carry_history(flow_carry_events(fc_synth_tx(a)), hl = 0)
  hb <- flow_carry_history(flow_carry_events(fc_synth_tx(b)), hl = 0)
  expect_identical(flow_carry_shifts("vic2018", history = ha), flow_carry_shifts("vic2018", history = hb))
  expect_false(identical(flow_carry_shifts("nsw2023", history = ha), flow_carry_shifts("nsw2023", history = hb)))
})

test_that("a planted carry is recovered by the time-forward fit", {
  # shifts follow shift_t = 0.5 * shift_{t-1} + noise within each of two places
  set.seed(7)
  yrs <- seq(2002, 2034, by = 4)
  mk <- function(rg) { s <- numeric(length(yrs)); s[1] <- 0.6
    for (i in 2:length(yrs)) s[i] <- 0.5 * s[i - 1] + stats::rnorm(1, 0, 0.3)
    stats::setNames(s, paste0(rg, yrs)) }
  S <- data.table::rbindlist(lapply(c("vic", "nsw", "wa", "qld"), function(rg) { s <- mk(rg)
    data.table::data.table(election = names(s), pair = "LNP|ONP", shift = unname(s), se = 0.02, votes = 1000,
                           day = as.Date(sprintf("%s-06-01", sub("^[a-z]+", "", names(s)))) + match(rg, c("vic", "nsw", "wa", "qld")),
                           region = rg) }))
  X <- flow_carry_features(S, S)
  fit <- flow_carry_fit(X)
  expect_gt(fit$b[["same"]], 0.2); expect_lt(fit$b[["same"]], 0.8)
  # no earlier rows: no carry
  expect_equal(unname(flow_carry_fit(X[0])$b), c(0, 0))
})

test_that("zero shifts leave a flow table byte-identical; a shift moves only cells with both survivors", {
  cells <- list("ALP|LNP+ONP" = c(LNP = 0.6, ONP = 0.4), "GRN|ALP+LNP" = c(ALP = 0.8, LNP = 0.2),
                "GRN|ALP+LNP+ONP" = c(ALP = 0.5, LNP = 0.3, ONP = 0.2))
  zero <- data.table::data.table(pair = c("LNP|ONP", "ALP|GRN"), a = c("LNP", "ALP"), b = c("ONP", "GRN"), shift = 0, seats = 1L)
  expect_identical(flow_carry_apply(cells, zero), cells)
  ov <- list(cells, NULL); attr(ov, "sd") <- list(c("ALP|LNP+ONP" = 0.1), NULL)
  ov0 <- flow_carry_apply_ov(ov, zero); attr(ov0, "moved") <- NULL
  expect_identical(ov0, ov)
  one <- zero[1]; one$shift <- 1
  out <- flow_carry_apply(cells, one)
  expect_equal(attr(out, "moved"), 2L)
  expect_equal(out[["ALP|LNP+ONP"]][["LNP"]], stats::plogis(stats::qlogis(0.6) + 1))
  expect_identical(out[["GRN|ALP+LNP"]], cells[["GRN|ALP+LNP"]])
  # three survivors: LNP+ONP keep their 0.5 together, Labor untouched
  v <- out[["GRN|ALP+LNP+ONP"]]
  expect_equal(v[["ALP"]], 0.5); expect_equal(v[["LNP"]] + v[["ONP"]], 0.5)
  ov1 <- flow_carry_apply_ov(ov, one)
  expect_identical(attr(ov1, "sd"), attr(ov, "sd")); expect_null(ov1[[2]]); expect_equal(attr(ov1, "moved"), 2L)
})

test_that("off, seat_state_sim's arguments pass through unchanged", {
  withr::local_envvar(AUSPOL_FLOW_CARRY = "0")
  a <- list(1, matrix = list(conditional = list()), n_sims = 5L)
  expect_identical(flow_carry_args("vic2022", a), a)
  withr::local_envvar(AUSPOL_FLOW_CARRY = "3")
  expect_error(flow_carry_args("vic2022", a), "AUSPOL_FLOW_CARRY")
})

test_that("a stated level is reached in the composite of the flows used", {
  shares <- matrix(c(30, 30, 25, 15, 40, 20, 25, 15), nrow = 2, byrow = TRUE,
                   dimnames = list(c("A", "B"), c("ALP", "LNP", "ONP", "GRN")))
  m <- list(conditional = list("ALP|LNP+ONP" = c(LNP = 0.5, ONP = 0.5), "GRN|LNP+ONP" = c(LNP = 0.6, ONP = 0.4)), superset = list())
  r0 <- flow_carry_level_shift("LNP|ONP", shares, NULL, m, NULL)
  expect_equal(r0$d, 0); expect_gt(r0$now, 0.5); expect_lt(r0$now, 0.6)
  r <- flow_carry_level_shift("LNP|ONP", shares, NULL, m, 0.8)
  est <- data.table::data.table(pair = "LNP|ONP", a = "LNP", b = "ONP", shift = r$d, seats = 1L)
  m2 <- list(conditional = flow_carry_apply(m$conditional, est), superset = list())
  expect_equal(flow_carry_level_shift("LNP|ONP", shares, NULL, m2, NULL)$now, 0.8, tolerance = 1e-6)
})
