# Candidate-level seat simulation. Synthetic seats only: the property being
# tested is that the machinery resolves contests correctly, not that any
# particular election comes out a particular way.

fake_matrix <- function() {
  build_flow_matrix(data.table::data.table(
    election = "x", seat = rep(c("a","b","c"), each = 2), round = 1L,
    from = "GRN", to = rep(c("ALP","LNP"), 3),
    votes = c(900,100, 850,150, 800,200)), min_n = 2L)
}

test_that("a party can win without ever leading on first preferences", {
  # LNP leads the primaries; Greens preferences carry Labor past it. This is
  # the thing simulate_seats() cannot express at all.
  sh <- matrix(c(38, 40, 22), nrow = 1,
               dimnames = list("seat1", c("ALP","LNP","GRN")))
  r <- simulate_seat_contests(sh, fake_matrix(),
                              party_sd = c(ALP=0, LNP=0, GRN=0),
                              seat_sd = 0, n_sims = 50, seed = 1)
  expect_equal(r$win_prob$party[which.max(r$win_prob$prob)], "ALP")
  expect_equal(unname(r$totals[1, "ALP"]), 1L)
})

test_that("exhaust drops votes instead of redistributing them, and can flip the winner", {
  # Same seat as above (GRN sends 90% to ALP, carrying it past LNP's primary
  # lead) but with most of GRN's preferences exhausting under optional
  # preferential voting: only a shrinking fraction of GRN's 22 points ever
  # reaches ALP, so ALP's win margin shrinks and eventually LNP overtakes it.
  sh <- matrix(c(38, 40, 22), nrow = 1,
               dimnames = list("seat1", c("ALP","LNP","GRN")))
  args <- list(shares = sh, matrix = fake_matrix(),
               party_sd = c(ALP=0, LNP=0, GRN=0), seat_sd = 0,
               n_sims = 1, seed = 1)
  r0  <- do.call(simulate_seat_contests, args)
  r80 <- do.call(simulate_seat_contests, c(args, list(exhaust = c(GRN = 80))))
  r95 <- do.call(simulate_seat_contests, c(args, list(exhaust = c(GRN = 95))))
  expect_equal(unname(r0$tcp_winner[1, 1]), "ALP")
  expect_equal(unname(r80$tcp_winner[1, 1]), "ALP")
  expect_equal(unname(r95$tcp_winner[1, 1]), "LNP")
})

test_that("exhaust refuses a name that matches no party instead of silently doing nothing", {
  # `exhaust[parties]` drops an unmatched name, so a typo or a stale class
  # code used to leave every party at the default while `has_exhaust` -- which
  # reads the RAW argument -- still saw a nonzero number, forced the R engine,
  # and reported the feature active. The run then produced output identical to
  # exhaust = 0 with nothing to say so. Found by the review gate 2026-09-14.
  sh <- matrix(c(38, 40, 22), nrow = 1,
               dimnames = list("seat1", c("ALP","LNP","GRN")))
  expect_error(
    simulate_seat_contests(sh, fake_matrix(), party_sd = c(ALP=0,LNP=0,GRN=0),
                           seat_sd = 0, n_sims = 1, exhaust = c(FOO = 50)),
    "names no party")
  # a name that DOES match still works, and so does a partial vector
  expect_silent(simulate_seat_contests(sh, fake_matrix(), party_sd = c(ALP=0,LNP=0,GRN=0),
                                       seat_sd = 0, n_sims = 1, exhaust = c(GRN = 39.7)))
})

test_that("an explicit NA exhaust rate is refused rather than read as zero", {
  # NA for a named party meant "unknown", but fell through to the default and
  # became 0 -- indistinguishable from "this party's ballots never exhaust".
  sh <- matrix(c(38, 40, 22), nrow = 1,
               dimnames = list("seat1", c("ALP","LNP","GRN")))
  expect_error(
    simulate_seat_contests(sh, fake_matrix(), party_sd = c(ALP=0,LNP=0,GRN=0),
                           seat_sd = 0, n_sims = 1, exhaust = c(GRN = 39.7, ALP = NA)),
    "is NA for")
})

test_that("exhaust = 0 (the default) reproduces the previous behaviour exactly", {
  sh <- matrix(c(38, 40, 22), nrow = 1,
               dimnames = list("seat1", c("ALP","LNP","GRN")))
  args <- list(shares = sh, matrix = fake_matrix(),
               party_sd = c(ALP=1, LNP=1, GRN=1), seat_sd = 1,
               n_sims = 200, seed = 7)
  omitted <- do.call(simulate_seat_contests, args)
  explicit0 <- do.call(simulate_seat_contests, c(args, list(exhaust = 0)))
  expect_identical(omitted, explicit0)
})

# The C++ engine applies exhaustion since 7 Nov 2026 (it used to refuse it, which forced the
# ~7x slower R loop on every NSW run). Identity with the R loop is the contract.
test_that("engine = \"cpp\" applies exhaust byte-identically to the R loop", {
  sh <- matrix(c(38, 34, 16, 12, 30, 41, 22, 7), nrow = 2, byrow = TRUE,
               dimnames = list(c("s1", "s2"), c("ALP", "LNP", "GRN", "ONP")))
  args <- list(shares = sh, matrix = fake_matrix(),
               party_sd = c(ALP = 2, LNP = 2, GRN = 2, ONP = 2), seat_sd = 2,
               n_sims = 400, seed = 11, exhaust = c(GRN = 39.7, ONP = 60.4, ALP = 0, LNP = 0))
  r_eng <- do.call(simulate_seat_contests, c(args, list(engine = "r")))
  c_eng <- do.call(simulate_seat_contests, c(args, list(engine = "cpp")))
  expect_identical(c_eng$win_prob, r_eng$win_prob)
  expect_identical(c_eng$tcp_share, r_eng$tcp_share)
  expect_identical(c_eng$tcp_winner, r_eng$tcp_winner)
  expect_identical(c_eng$engine, "cpp")
  expect_identical(c_eng$totals, r_eng$totals)
})

test_that("engine = \"cpp\" exhaust actually changes the count (not silently ignored)", {
  sh <- matrix(c(38, 34, 16, 12), nrow = 1,
               dimnames = list("s1", c("ALP", "LNP", "GRN", "ONP")))
  args <- list(shares = sh, matrix = fake_matrix(),
               party_sd = c(ALP = 0, LNP = 0, GRN = 0, ONP = 0), seat_sd = 0,
               n_sims = 5, seed = 3, engine = "cpp")
  off <- do.call(simulate_seat_contests, args)
  on  <- do.call(simulate_seat_contests, c(args, list(exhaust = c(GRN = 50, ONP = 50, ALP = 0, LNP = 0))))
  expect_identical(on$engine, "cpp")
  expect_false(identical(off$tcp_share, on$tcp_share))
})

test_that("a minor party CAN win a seat outright", {
  sh <- matrix(c(20, 25, 55), nrow = 1,
               dimnames = list("green_seat", c("ALP","LNP","GRN")))
  r <- simulate_seat_contests(sh, fake_matrix(),
                              party_sd = c(ALP=0, LNP=0, GRN=0),
                              seat_sd = 0, n_sims = 20, seed = 2)
  expect_equal(r$win_prob$party[which.max(r$win_prob$prob)], "GRN")
})

test_that("every simulation awards exactly one winner per seat", {
  sh <- matrix(c(35,33,32, 40,35,25), nrow = 2, byrow = TRUE,
               dimnames = list(c("s1","s2"), c("ALP","LNP","GRN")))
  r <- simulate_seat_contests(sh, fake_matrix(),
                              party_sd = c(ALP=2, LNP=2, GRN=2),
                              seat_sd = 3, n_sims = 100, seed = 3)
  expect_true(all(rowSums(r$totals) == nrow(sh)))
  # and each seat's probabilities sum to 1
  agg <- tapply(r$win_prob$prob, r$win_prob$seat, sum)
  expect_true(all(abs(agg - 1) < 1e-9))
})

test_that("statewide uncertainty moves every seat together", {
  # With no seat-level noise, a shared statewide draw must produce PERFECTLY
  # correlated outcomes: either party wins both identical seats or neither.
  sh <- matrix(rep(c(40, 38, 22), 2), nrow = 2, byrow = TRUE,
               dimnames = list(c("s1","s2"), c("ALP","LNP","GRN")))
  r <- simulate_seat_contests(sh, fake_matrix(),
                              party_sd = c(ALP=6, LNP=6, GRN=1),
                              seat_sd = 0, n_sims = 200, seed = 4)
  expect_true(all(r$totals[, "ALP"] %in% c(0L, 2L)))
})

test_that("more uncertainty makes a safe seat less certain", {
  sh <- matrix(c(52, 30, 18), nrow = 1,
               dimnames = list("safe", c("ALP","LNP","GRN")))
  tight <- simulate_seat_contests(sh, fake_matrix(),
                                  party_sd = c(ALP=1,LNP=1,GRN=1),
                                  seat_sd = 1, n_sims = 400, seed = 5)
  loose <- simulate_seat_contests(sh, fake_matrix(),
                                  party_sd = c(ALP=9,LNP=9,GRN=3),
                                  seat_sd = 9, n_sims = 400, seed = 5)
  p <- function(r) r$prob[r$seat == "safe" & r$party == "ALP"]
  expect_gt(p(tight$win_prob), p(loose$win_prob))
})

test_that("the fallback rate is reported, not hidden", {
  sh <- matrix(c(35, 33, 20, 12), nrow = 1,
               dimnames = list("s", c("ALP","LNP","GRN","ONP")))
  r <- simulate_seat_contests(sh, fake_matrix(),   # matrix knows nothing of ONP
                              party_sd = c(ALP=0,LNP=0,GRN=0,ONP=0),
                              seat_sd = 0, n_sims = 10, seed = 6)
  expect_gt(r$fallback_rate, 0)
  expect_lte(r$fallback_rate, 1)
})

test_that("seat TCP is retained: winner, runner-up and share", {
  sh <- matrix(c(40, 38, 22), nrow = 1,
               dimnames = list("s", c("ALP","LNP","GRN")))
  r <- simulate_seat_contests(sh, fake_matrix(), c(ALP=2,LNP=2,GRN=2),
                              seat_sd = 2, n_sims = 100, seed = 11)
  expect_false(anyNA(r$tcp_winner))
  expect_false(anyNA(r$tcp_runnerup))
  # the winner's share of the two-candidate-preferred total is, by
  # definition of "winner", never below half
  expect_true(all(r$tcp_share >= 0.5 & r$tcp_share <= 1))
  expect_true(all(r$tcp_winner[, "s"] != r$tcp_runnerup[, "s"]))
})

test_that("an uncontested seat has no TCP pair to report", {
  sh <- matrix(c(100, 0, 0), nrow = 1,
               dimnames = list("safe", c("ALP","LNP","GRN")))
  r <- simulate_seat_contests(sh, fake_matrix(), c(ALP=0,LNP=0,GRN=0),
                              seat_sd = 0, n_sims = 20, seed = 12)
  expect_true(all(is.na(r$tcp_winner)))
  expect_true(all(is.na(r$tcp_runnerup)))
  expect_true(all(is.na(r$tcp_share)))
})

test_that("tcp_winner reflects the vote count, not the shrink coin toss", {
  # ALP leads the count in every draw (60 vs 40, no noise), so tcp_winner
  # must be ALP throughout -- but shrink = 0.99 coin-tosses the party
  # CREDITED as winner in wins/totals almost every draw, so that should land
  # close to 50/50. If a future edit reordered the shrink toss ahead of the
  # TCP write, tcp_winner would track the coin toss instead and this fails.
  sh <- matrix(c(60, 40), nrow = 1, dimnames = list("s", c("ALP","LNP")))
  r <- simulate_seat_contests(sh, fake_matrix(), party_sd = c(ALP=0, LNP=0),
                              seat_sd = 0, n_sims = 200, seed = 20, shrink = 0.99)
  expect_true(all(r$tcp_winner[, "s"] == "ALP"))
  expect_gt(sum(r$totals[, "LNP"]), 60)
})

test_that("it is reproducible and refuses unnamed input", {
  sh <- matrix(c(40,38,22), nrow = 1,
               dimnames = list("s", c("ALP","LNP","GRN")))
  a <- simulate_seat_contests(sh, fake_matrix(), c(ALP=2,LNP=2,GRN=2),
                              n_sims = 50, seed = 9)
  b <- simulate_seat_contests(sh, fake_matrix(), c(ALP=2,LNP=2,GRN=2),
                              n_sims = 50, seed = 9)
  expect_equal(a$totals, b$totals)
  bad <- matrix(c(40,38,22), nrow = 1)
  expect_error(simulate_seat_contests(bad, fake_matrix(), c(a=1)), "party names")
})

test_that("a flow cell for a party absent from these seats is skipped, not fatal", {
  # Historical transfer data contains exclusions of parties that do not
  # contest every seat being projected. Looking that party up with [[ threw
  # "subscript out of bounds" and killed the entire run rather than skipping
  # one unusable cell. Caught in review.
  m <- build_flow_matrix(data.table::data.table(
    election = "x", seat = rep(c("a","b","c"), each = 2), round = 1L,
    from = "FF",                       # a party none of the seats below field
    to = rep(c("ALP","LNP"), 3),
    votes = c(900,100, 850,150, 800,200)), min_n = 2L)
  sh <- matrix(c(38, 40, 22), nrow = 1,
               dimnames = list("seat1", c("ALP","LNP","GRN")))
  expect_no_error(
    r <- simulate_seat_contests(sh, m, party_sd = c(ALP=0, LNP=0, GRN=0),
                                seat_sd = 0, n_sims = 5, seed = 1))
  expect_equal(sum(r$totals), 5L)
})

test_that("supplied statewide draws drive the result instead of party_sd", {
  # Drawing each party independently inside the simulator and renormalising
  # destroys the Labor-versus-Coalition covariance: measured against the real
  # projection it reproduced only 60% of the two-party spread and centred 1.2
  # points too favourable to Labor, making the seat range about 40% too tight.
  # A caller with a calibrated statewide distribution must be able to hand it
  # over whole.
  #
  # Draws are applied as a DEVIATION from their own centre, because `shares`
  # already carries each seat's central projection. So the test moves the state
  # in opposite directions across two halves of the run and checks the seats
  # follow.
  sh <- matrix(rep(c(40, 38, 22), 2), nrow = 2, byrow = TRUE,
               dimnames = list(c("s1","s2"), c("ALP","LNP","GRN")))
  n <- 50
  half <- c(rep(10, n/2), rep(-10, n/2))       # ALP up, then ALP down
  d <- cbind(ALP = 40 + half, LNP = 38 - half, GRN = rep(22, n))

  r <- simulate_seat_contests(sh, fake_matrix(),
                              party_sd = c(ALP = 9, LNP = 9, GRN = 9),
                              seat_sd = 0, n_sims = n, seed = 3,
                              statewide_draws = d)
  alp <- r$totals[, "ALP"]
  expect_true(all(alp[1:(n/2)] == 2L))          # Labor ahead: wins both
  expect_true(all(alp[(n/2 + 1):n] == 0L))      # Labor behind: wins neither
  # party_sd is 9 points and would swamp this if it were still being applied
  expect_equal(sum(r$totals), 2L * n)
})

test_that("malformed statewide draws are refused", {
  sh <- matrix(c(40, 38, 22), nrow = 1,
               dimnames = list("s", c("ALP","LNP","GRN")))
  expect_error(
    simulate_seat_contests(sh, fake_matrix(), c(ALP=1,LNP=1,GRN=1), n_sims = 10,
                           statewide_draws = cbind(ALP=1:5, LNP=1:5, GRN=1:5)),
    "n_sims rows")
  expect_error(
    simulate_seat_contests(sh, fake_matrix(), c(ALP=1,LNP=1,GRN=1), n_sims = 5,
                           statewide_draws = cbind(ALP=1:5, LNP=1:5)),
    "missing column")
})

# ---- the flow-lookup fix: dense integer-indexed list vs the environment ----
# fallback for large K. Pre-registered in docs/NEXT-STEPS.md's simulator
# backlog note; done 2026-09-04. Every real dataset this repo has ever seen
# uses the dense path (K <= 8), so the sparse fallback for K > ~14 had no
# test coverage until now.

test_that("the sparse (large-K) flow-lookup fallback runs and gives valid output", {
  # 17 parties: (17+1) * 2^17 = 2,359,296 slots, well past CELLS_DENSE_CAP
  # (2^18), so this exercises the environment fallback rather than the dense
  # preallocated list every other test in this file uses.
  P <- paste0("P", 1:17)
  sh <- matrix(rep(100 / 17, 17), nrow = 1, dimnames = list("s", P))
  # A flow matrix with SOME conditional cells, not just the pooled fallback,
  # so both put() and the got_cell/pool[[from]] branches actually run.
  tx <- data.table::data.table(
    election = "x", seat = "s", round = 1L,
    from = c("P17", "P16", "P17"), to = c("P1", "P1", "P2"),
    votes = c(50, 40, 30))
  fm <- build_flow_matrix(tx, min_n = 1L)
  r <- simulate_seat_contests(sh, fm, party_sd = stats::setNames(rep(1, 17), P),
                              seat_sd = 2, n_sims = 30, seed = 5)
  # win_prob lists only parties that won at least once, so its row count is
  # bounded by nrow(shares) * K, not equal to it -- the real invariant is
  # that every draw produced exactly one winner per seat.
  expect_true(nrow(r$win_prob) >= 1 && nrow(r$win_prob) <= 17)
  expect_equal(sum(r$win_prob$prob), 1, tolerance = 1e-9)
  expect_true(all(r$win_prob$prob >= 0 & r$win_prob$prob <= 1))
  expect_equal(sum(r$totals), 30L)  # one winner, every one of the 30 sims
})

test_that("the sparse lookup path resolves the SAME contest a small K does", {
  # Mirrors the first test in this file (LNP leads primaries, GRN preferences
  # carry Labor past it) but at K=17: the real contest lives in the first
  # three parties, the other 14 are padded at exactly 0 share with zero
  # variance everywhere (seat_sd = 0, party_sd = 0), so they are excluded
  # from `alive` before the elimination loop ever starts and the dynamics are
  # identical to the K=3 case -- except the lookup KEY SPACE is sized off the
  # full K = 17, which is what forces the sparse fallback
  # ((17+1) * 2^17 = 2,359,296 slots, past CELLS_DENSE_CAP). If get0() on the
  # environment ever returned the wrong conditional row, or fell through to
  # the pooled rate when a real cell exists, this deterministic contest would
  # not resolve to ALP.
  P <- c("ALP", "LNP", "GRN", paste0("PAD", 1:14))
  sh <- matrix(c(38, 40, 22, rep(0, 14)), nrow = 1, dimnames = list("seat1", P))
  tx <- data.table::data.table(
    election = "x", seat = rep(c("a","b","c"), each = 2), round = 1L,
    from = "GRN", to = rep(c("ALP","LNP"), 3),
    votes = c(900,100, 850,150, 800,200))
  fm <- build_flow_matrix(tx, min_n = 2L)
  r <- simulate_seat_contests(sh, fm, party_sd = stats::setNames(rep(0, 17), P),
                              seat_sd = 0, n_sims = 20, seed = 1)
  expect_equal(r$win_prob$party[which.max(r$win_prob$prob)], "ALP")
  expect_equal(r$win_prob$prob[r$win_prob$party == "ALP"], 1)
  # Fully deterministic (all sd = 0), so every one of the 20 simulations
  # resolves the same way -- ALP wins the seat in all of them, not just the
  # one `totals` row this checks.
  expect_equal(unname(r$totals[1, "ALP"]), 1L)
  expect_true(all(r$totals[, "ALP"] == 1L))
})

test_that("a NAMED length-1 shrink or surge_h names one seat and does not broadcast", {
  # The length-1 check used to run before the names check, so c(s1 = 0.1)
  # silently applied 0.1 to every seat instead of hitting the missing-seat
  # error the roxygen promises.
  sh <- matrix(c(38, 40, 22, 45, 35, 20), nrow = 2, byrow = TRUE,
               dimnames = list(c("s1", "s2"), c("ALP","LNP","GRN")))
  args <- list(sh, fake_matrix(), party_sd = c(ALP=0, LNP=0, GRN=0),
               seat_sd = 0, n_sims = 10, seed = 1)
  expect_error(do.call(simulate_seat_contests, c(args, list(shrink = c(s1 = 0.1)))),
               "no entry for 1 seat")
  expect_error(do.call(simulate_seat_contests, c(args, list(surge_h = c(s1 = 0.1)))),
               "no entry for 1 seat")
  # An unnamed scalar still broadcasts, and a complete named vector is fine.
  expect_silent(do.call(simulate_seat_contests, c(args, list(shrink = 0.1))))
  expect_silent(do.call(simulate_seat_contests, c(args, list(shrink = c(s2 = 0.1, s1 = 0.2)))))
})

test_that("surge_party directs the surge to the named class, below the floor, and counts a missing one", {
  # Two seats. In s1 the independent is at 1% (under the 2% floor) and the
  # Greens at 15%: the default rule pays the Greens; the recipient rule pays
  # the independent. In s2 the named class does not exist in the columns.
  sh <- matrix(c(45, 39, 15, 1,  50, 40, 10, 0), nrow = 2, byrow = TRUE,
               dimnames = list(c("s1", "s2"), c("ALP", "LNP", "GRN", "IND")))
  fm <- build_flow_matrix(data.table::data.table(
    election = "x", seat = rep(c("a", "b"), each = 2), round = 1L,
    from = "GRN", to = rep(c("ALP", "LNP"), 2), votes = c(900, 100, 850, 150)), min_n = 2L)
  base <- list(sh, fm, party_sd = c(ALP = 0, LNP = 0, GRN = 0, IND = 0), seat_sd = 0,
               n_sims = 400, seed = 7, surge_h = c(1, 1), surge_mu = 40, surge_sd = 0.01)
  old <- do.call(simulate_seat_contests, base)
  new <- do.call(simulate_seat_contests, c(base, list(surge_party = c(s1 = "IND", s2 = "OTH"))))
  p_old <- setNames(old$win_prob$prob, paste(old$win_prob$seat, old$win_prob$party))
  p_new <- setNames(new$win_prob$prob, paste(new$win_prob$seat, new$win_prob$party))
  expect_true(is.na(p_old["s1 IND"]) || p_old["s1 IND"] < 0.05)   # default rule never surges a 1% IND
  # unname(): on a named logical, waldo calls diffobj even when the values match, and this laptop's Application
  # Control blocks diffobj.dll (13 Nov 2026), so the passing expectation errored locally.
  expect_true(unname(p_new["s1 IND"]) > 0.5)                      # the named recipient does, floor or not
  expect_equal(new$surge_recipient_fallback, 1L)                  # s2 named a class that is not there
  expect_true(new$engine %in% c("r", "cpp")); expect_equal(new$surge_recipient_fallback_draws, 0L)
  # A named class at ZERO share in the seat falls back per draw, and is counted per seat-draw.
  sh0 <- sh; sh0["s1", "IND"] <- 0
  z <- do.call(simulate_seat_contests, c(list(sh0, fm, party_sd = c(ALP = 0, LNP = 0, GRN = 0, IND = 0), seat_sd = 0,
               n_sims = 50, seed = 7, surge_h = c(1, 1), surge_mu = 40, surge_sd = 0.01), list(surge_party = c(s1 = "IND", s2 = "OTH"))))
  expect_equal(z$surge_recipient_fallback_draws, 50L)
  # surge_from_zero: the named class takes it even from nothing, and the two
  # engines stay identical on that path.
  a0 <- list(sh0, fm, party_sd = c(ALP = 0, LNP = 0, GRN = 0, IND = 0), seat_sd = 0,
             n_sims = 50, seed = 7, surge_h = c(1, 1), surge_mu = 40, surge_sd = 0.01,
             surge_party = c(s1 = "IND", s2 = "OTH"), surge_from_zero = TRUE)
  z0r <- do.call(simulate_seat_contests, c(a0, list(engine = "r")))
  z0c <- do.call(simulate_seat_contests, c(a0, list(engine = "cpp")))
  z0r$engine <- NULL; z0c$engine <- NULL
  expect_identical(z0c, z0r)
  expect_equal(z0r$surge_recipient_fallback_draws, 0L)
  expect_true(z0r$win_prob$prob[z0r$win_prob$seat == "s1" & z0r$win_prob$party == "IND"] > 0.5)
  expect_error(do.call(simulate_seat_contests, c(base, list(surge_party = c(s1 = "IND")))), "no entry for")
})

test_that("the compiled core is byte-identical to the R engine with every mechanism on", {
  # Three seats, four classes, a flow matrix with a superset cell, a
  # correlated statewide draw, level-dependent variance, a per-seat surge with
  # a named recipient, per-seat shrink and per-source flow uncertainty: every
  # random draw the R loop makes, in the same order, or this fails.
  sh <- matrix(c(38, 40, 20, 2,  45, 35, 15, 5,  30, 30, 25, 15), nrow = 3, byrow = TRUE,
               dimnames = list(c("s1", "s2", "s3"), c("ALP", "LNP", "GRN", "IND")))
  fm <- build_flow_matrix(data.table::data.table(
    election = "x", seat = rep(c("a", "b", "c", "d"), each = 3), round = 1L,
    from = c("GRN", "GRN", "GRN", "IND", "IND", "IND", "GRN", "GRN", "GRN", "IND", "IND", "IND"),
    to = c("ALP", "LNP", "IND", "ALP", "LNP", "GRN", "ALP", "LNP", "IND", "ALP", "LNP", "GRN"),
    votes = c(700, 200, 100, 300, 500, 200, 650, 250, 100, 350, 450, 200)), min_n = 2L)
  cor <- matrix(c(1, -0.6, 0.2, 0.1,  -0.6, 1, -0.3, 0.1,  0.2, -0.3, 1, 0,  0.1, 0.1, 0, 1), 4, 4,
                dimnames = list(c("ALP", "LNP", "GRN", "IND"), c("ALP", "LNP", "GRN", "IND")))
  args <- list(sh, fm, party_sd = c(ALP = 2, LNP = 2, GRN = 1.5, IND = 1), seat_sd = 3,
               level_sd = c(1.1, 8.67), n_sims = 300, seed = 11, party_cor = cor,
               shrink = c(s1 = 0.05, s2 = 0.01, s3 = 0.2), surge_h = c(0.3, 0.1, 0.5),
               surge_mu = 30, surge_sd = 8, surge_party = c(s1 = "IND", s2 = NA, s3 = "GRN"),
               flow_sd = 2, fallback_smooth = 0.3, smooth = 0.1)
  # The returned list names the engine that ran; everything else must match.
  strip <- function(x) { expect_true(x$engine %in% c("r", "cpp")); x$engine <- NULL; x }
  r <- do.call(simulate_seat_contests, c(args, list(engine = "r")))
  cc <- do.call(simulate_seat_contests, c(args, list(engine = "cpp")))
  expect_identical(strip(cc), strip(r))
  # And with statewide draws supplied instead of party_sd/party_cor.
  set.seed(3); sw <- matrix(rnorm(300 * 4, 0, 2), 300, 4, dimnames = list(NULL, c("ALP", "LNP", "GRN", "IND")))
  args2 <- args; args2$party_cor <- NULL; args2$statewide_draws <- sw
  expect_identical(strip(do.call(simulate_seat_contests, c(args2, list(engine = "cpp")))),
                   strip(do.call(simulate_seat_contests, c(args2, list(engine = "r")))))
  # And the plain independent-shift path.
  args3 <- args; args3$party_cor <- NULL
  expect_identical(strip(do.call(simulate_seat_contests, c(args3, list(engine = "cpp")))),
                   strip(do.call(simulate_seat_contests, c(args3, list(engine = "r")))))
  # A seat whose every share is zero: under noise, some draws leave NOBODY
  # alive. The R loop credits no one for that seat-draw; the compiled core
  # read alive[0] of an empty vector until review caught it (2026-09-07).
  sh0 <- rbind(sh, s0 = c(0, 0, 0, 0))
  args4 <- args3; args4[[1]] <- sh0
  args4$shrink <- c(args3$shrink, s0 = 0.1); args4$surge_h <- c(args3$surge_h, 0.2)
  args4$surge_party <- c(args3$surge_party, s0 = "IND")
  r4 <- do.call(simulate_seat_contests, c(args4, list(engine = "r")))
  c4 <- do.call(simulate_seat_contests, c(args4, list(engine = "cpp")))
  expect_identical(strip(c4), strip(r4))
  expect_true(sum(r4$win_prob$prob[r4$win_prob$seat == "s0"]) < 1)   # some draws credited nobody
})

# ---------------------------------------------------------------------------
# conditional_override: a PER-SEAT flow table, consulted before the shared one.
# The shared matrix$conditional is keyed only by (excluded party, survivor set)
# and has no seat dimension at all, so a flow model whose prediction depends on
# a seat's own primary shares cannot reach the simulation without this.
# Ported into src/seat_sim_core.cpp on 2026-09-10 as a sparse (seat, key, row)
# triple; before that it forced engine = "r" and gave up ~80x.

test_that("conditional_override moves the answer by exactly the amount it claims", {
  # Fully deterministic: every sd is 0 and smooth is 0, so each number below is
  # hand-computable and a wrong one names its own cause.
  P  <- c("ALP", "LNP", "GRN", "OTH")
  sh <- matrix(c(38, 40, 14, 8), nrow = 1, dimnames = list("s1", P))
  # Shared table sends OTH 80/10/10 to ALP -- deliberately NOT uniform, so an
  # override row that collapses to uniform is distinguishable from falling
  # through to this table.
  fm <- build_flow_matrix(data.table::data.table(
    election = "x", seat = rep(c("a", "b"), each = 5), round = 1L,
    from  = c("OTH","OTH","OTH","GRN","GRN", "OTH","OTH","OTH","GRN","GRN"),
    to    = c("ALP","LNP","GRN","ALP","LNP", "ALP","LNP","GRN","ALP","LNP"),
    votes = c(800,100,100,100,100, 800,100,100,100,100)), min_n = 1L)
  go <- function(ov, eng = "cpp") {
    unname(simulate_seat_contests(
      sh, fm, party_sd = stats::setNames(rep(0, 4), P), seat_sd = 0,
      n_sims = 3, smooth = 0, seed = 1,
      conditional_override = ov, engine = eng)$tcp_share[1, 1])
  }
  # tcp_share is the WINNER's share of the final two, not ALP's.
  # No override: OTH's 8 goes 80/10/10 (ALP 44.4, LNP 40.8, GRN 14.8), GRN then
  # splits 50/50 -> ALP 51.8 v LNP 48.2.
  expect_equal(go(NULL), 0.518)
  # All of OTH then all of GRN to ALP: 38 + 8 = 46, + 14 = 60 v 40.
  expect_equal(go(list(list("OTH|ALP+GRN+LNP" = c(ALP = 100),
                            "GRN|ALP+LNP"     = c(ALP = 100)))), 0.600)
  # A row naming no SURVIVING party sums to zero, so the transfer goes uniform
  # across the three survivors (ALP 40.67, LNP 42.67, GRN 16.67 -> LNP 51.0).
  # It must NOT fall through to the shared 80/10/10 table: an override row is a
  # claim about this contest, and a claim of "nothing" is still a claim, so it
  # takes `smooth` and not max(smooth, fallback_smooth).
  #
  # BOTH ENGINES. This asserted cpp only until 2026-09-11; the zero-weight path
  # is a two-branch agreement (R sets got_cell before its tot <= 0 check, the
  # core does the same), so a one-engine assertion would let a change break the
  # agreement in the other and still pass.
  for (eng in c("r", "cpp")) {
    expect_equal(go(list(list("OTH|ALP+GRN+LNP" = c(OTH = 100))), eng), 0.510)
  }
})

test_that("conditional_override ignores exactly the keys the R engine cannot reach", {
  P  <- c("ALP", "LNP", "GRN", "OTH")
  sh <- matrix(c(38, 40, 14, 8), nrow = 1, dimnames = list("s1", P))
  fm <- build_flow_matrix(data.table::data.table(
    election = "x", seat = rep(c("a", "b"), each = 5), round = 1L,
    from  = c("OTH","OTH","OTH","GRN","GRN", "OTH","OTH","OTH","GRN","GRN"),
    to    = c("ALP","LNP","GRN","ALP","LNP", "ALP","LNP","GRN","ALP","LNP"),
    votes = c(800,100,100,100,100, 800,100,100,100,100)), min_n = 1L)
  go <- function(ov, eng = "cpp") {
    unname(simulate_seat_contests(
      sh, fm, party_sd = stats::setNames(rep(0, 4), P), seat_sd = 0,
      n_sims = 3, smooth = 0, seed = 1,
      conditional_override = ov, engine = eng)$tcp_share[1, 1])
  }
  base <- 0.518
  # The R loop looks the override up by a string it builds itself with sort(),
  # so survivors in any other order can never match there. The compiled core
  # works from an integer MASK, where survivor order is meaningless -- without
  # an explicit canonical-form check it would honour a key R ignores, and the
  # two engines would disagree on exactly the input a typo produces.
  for (eng in c("r", "cpp")) {
    expect_equal(go(list(list("OTH|LNP+GRN+ALP" = c(LNP = 100))), eng), base)
    expect_equal(go(list(list("OTH|ALP+GRN+ZZZ" = c(LNP = 100),
                              "ZZZ|ALP+GRN+LNP" = c(LNP = 100))), eng), base)
    # `[[` on a list takes the FIRST exact match, so a repeated key is dead in
    # the R engine. Keeping the LAST would send OTH's 8 to LNP -> 0.520.
    expect_equal(go(list(list("OTH|ALP+GRN+LNP" = c(ALP = 100),
                              "OTH|ALP+GRN+LNP" = c(LNP = 100),
                              "GRN|ALP+LNP"     = c(ALP = 100))), eng), 0.600)
    # A DUPLICATED SURVIVOR TOKEN inside one key. This is the nastiest of the
    # unreachable-key shapes and it defeats the canonical round-trip check on
    # its own: sort() leaves the repeat adjacent to itself, so the key
    # reconstructs byte-identically and passes. The damage is in the mask,
    # which combines bits with sum(), so a repeated bit CARRIES instead of
    # setting: here ALP+ALP+ALP gives 1+1+1 = 3, which is exactly the mask of
    # the REAL survivor set {ALP,LNP}. Without the anyDuplicated() guard in
    # R/seat_sim.R this key hijacks the genuine "GRN|ALP+LNP" round in the
    # compiled engine only (sending GRN's 14.8 to LNP -> 0.556), while R
    # ignores it -- the exact silent divergence the round-trip check exists to
    # prevent. Both engines must return the untouched base.
    expect_equal(go(list(list("GRN|ALP+ALP+ALP" = c(LNP = 100))), eng), base)
  }
})

# conditional_override_sd: one fitted flow sd per override row, added
# 2026-09-16. The file header claims every mechanism is asserted across both
# engines; that was untrue for this one until the review gate pointed it out,
# and the very first case below fails on the ordering it shipped with.

test_that("conditional_override_sd applies in both engines, and only where the override row exists", {
  P  <- c("ALP", "LNP", "GRN", "OTH")
  sh <- matrix(c(38, 40, 14, 8), nrow = 1, dimnames = list("s1", P))
  fm <- build_flow_matrix(data.table::data.table(
    election = "x", seat = rep(c("a", "b"), each = 5), round = 1L,
    from  = c("OTH","OTH","OTH","GRN","GRN", "OTH","OTH","OTH","GRN","GRN"),
    to    = c("ALP","LNP","GRN","ALP","LNP", "ALP","LNP","GRN","ALP","LNP"),
    votes = c(800,100,100,100,100, 800,100,100,100,100)), min_n = 1L)
  # flow_sd > 0 so a per-cell sd has something to REPLACE. With flow_sd = 0
  # every case below collapses to the same answer and the test proves nothing.
  go <- function(ov, sd, eng) {
    simulate_seat_contests(
      sh, fm, party_sd = stats::setNames(rep(0, 4), P), seat_sd = 0,
      n_sims = 200, smooth = 0, seed = 1, flow_sd = 3,
      conditional_override = ov, conditional_override_sd = sd,
      engine = eng)$tcp_share[1, ]
  }
  ov <- list(list("OTH|ALP+GRN+LNP" = c(ALP = 80, LNP = 20)))

  # POSITIVE CONTROL first. An sd on the override's OWN key must change the
  # spread of the answer in both engines -- otherwise every "no difference"
  # assertion below passes vacuously because the sd never reached the draw.
  hit <- list(list("OTH|ALP+GRN+LNP" = 40))
  for (eng in c("r", "cpp")) {
    expect_false(isTRUE(all.equal(go(ov, NULL, eng), go(ov, hit, eng))))
  }
  expect_identical(go(ov, hit, "r"), go(ov, hit, "cpp"))

  # THE REGRESSION. An sd supplied for a key with NO matching override row.
  # "GRN|ALP+LNP" is a real round in this contest (GRN is excluded second), so
  # R builds that exact key and finds the sd -- but there is no override row
  # under it, so the compiled core never sees the sd at all: it reads ov_sd
  # only at `it->second`, the row index of an override it actually matched
  # (seat_sim_core.cpp:157-161). Until 2026-09-16 the R engine looked the sd up
  # BEFORE checking the override row existed, so it applied sd 40 to a flow the
  # core drew at flow_sd 3, and the two engines returned different numbers for
  # well-formed input to an exported function.
  miss <- list(list("GRN|ALP+LNP" = 40))
  expect_identical(go(ov, miss, "r"), go(ov, miss, "cpp"))
  # ...and that answer is the no-sd one, in both engines. Identical-but-wrong
  # is the failure this repo keeps hitting, so assert the VALUE too.
  for (eng in c("r", "cpp")) {
    expect_identical(go(ov, miss, eng), go(ov, NULL, eng))
  }
})

test_that("conditional_override is byte-identical across engines and touches only its own seats", {
  P <- c("ALP", "LNP", "GRN", "ONP", "IND", "OTH"); K <- length(P)
  NS <- 8L; seats <- paste0("seat", seq_len(NS))
  sh <- matrix(NA_real_, NS, K, dimnames = list(seats, P))
  for (i in seq_len(NS)) {
    x <- c(34 + i, 36 - i * 0.7, 11 + i * 0.3, 8, 6, 5)
    sh[i, ] <- 100 * x / sum(x)
  }
  mk <- function(st, fr, to, v) data.table::data.table(
    election = "e1", seat = st, round = 1L, from = fr, to = to, votes = v)
  fm <- build_flow_matrix(data.table::rbindlist(lapply(c("a", "b"), function(s)
    data.table::rbindlist(list(
      mk(s, "OTH", c("ALP","LNP","GRN","ONP","IND"), c(300,250,200,150,100)),
      mk(s, "IND", c("ALP","LNP","GRN","ONP"), c(400,350,150,100)),
      mk(s, "ONP", c("ALP","LNP","GRN"), c(120,600,80)),
      mk(s, "GRN", c("ALP","LNP"), c(800,200)))))), min_n = 2L)
  ov <- vector("list", NS)
  ov[[2]] <- list("GRN|ALP+LNP" = c(ALP = 20, LNP = 80),
                  "ONP|ALP+GRN+LNP" = c(ALP = 55, LNP = 45))   # IND unnamed -> 0
  ov[[5]] <- list("OTH|ALP+GRN+IND+LNP+ONP" = c(ALP = 10, LNP = 10, GRN = 40,
                                                ONP = 20, IND = 20),
                  "GRN|ALP+LNP" = c(ALP = 95, LNP = 5))
  args <- list(sh, fm, party_sd = stats::setNames(c(2, 2, 1.5, 1.8, 2.2, 1.2), P),
               seat_sd = 2.5, level_sd = c(1.2, 0.35), n_sims = 300, seed = 42,
               shrink = 0.02, fallback_smooth = 0.30, flow_sd = 4,
               surge_h = 0.06, surge_parties = c("ONP", "IND"))
  # `engine` records which engine ran, so it is the one field that must differ.
  strip <- function(x) x[setdiff(names(x), "engine")]
  fit <- function(ov, eng) do.call(simulate_seat_contests,
                                   c(args, list(conditional_override = ov, engine = eng)))
  c_ov <- fit(ov, "cpp"); r_ov <- fit(ov, "r")
  c_no <- fit(NULL, "cpp"); r_no <- fit(NULL, "r")
  expect_identical(strip(c_ov), strip(r_ov))
  expect_identical(strip(c_no), strip(r_no))
  # A list of all-NULL entries must be exactly as inert as NULL itself.
  expect_identical(strip(fit(vector("list", NS), "cpp")), strip(c_no))
  # Without this the identity above is vacuous -- it would also hold if the
  # override were silently ignored by BOTH engines.
  expect_false(identical(c_ov$tcp_share, c_no$tcp_share))
  # And the effect must be confined to the two seats that were given one.
  moved <- colMeans(abs(c_ov$tcp_share - c_no$tcp_share), na.rm = TRUE) > 1e-12
  expect_identical(unname(which(moved)), c(2L, 5L))
})

test_that("an override row is smoothed as a MEASUREMENT, not as a pooled fallback", {
  # The one claim in the port that no other test pins to a number. `smooth` and
  # `fallback_smooth` differ here (0.10 v 0.50), so the two readings of an
  # override hit give visibly different answers: an override is a claim about
  # THIS contest, which is what a real conditional cell is and what a pooled
  # rate is not, so it must take `smooth` and never max(smooth, fallback_smooth).
  P  <- c("ALP", "LNP", "GRN", "OTH")
  sh <- matrix(c(38, 40, 14, 8), nrow = 1, dimnames = list("s1", P))
  fm <- build_flow_matrix(data.table::data.table(
    election = "x", seat = rep(c("a", "b"), each = 2), round = 1L,
    from = "GRN", to = c("ALP", "LNP", "ALP", "LNP"),
    votes = c(100, 100, 100, 100)), min_n = 1L)
  go <- function(eng) unname(simulate_seat_contests(
    sh, fm, party_sd = stats::setNames(rep(0, 4), P), seat_sd = 0,
    n_sims = 3, smooth = 0.10, fallback_smooth = 0.50, seed = 1, engine = eng,
    conditional_override = list(list("OTH|ALP+GRN+LNP" = c(ALP = 100))))$tcp_share[1, 1])
  # Round 1: OTH's 8 at sm = 0.10 -> p = (0.93333, 0.03333, 0.03333), giving
  # ALP 45.4667, LNP 40.2667, GRN 14.2667. Round 2: GRN out, shared 50/50 cell
  # -> ALP 52.6 v LNP 47.4. At sm = 0.50 the same seat lands on 0.510 instead.
  expect_equal(go("cpp"), 0.526)
  expect_equal(go("r"), 0.526)
})

test_that("keep_fp records each draw's primaries without changing any other output, identically in both engines", {
  sh <- matrix(c(40, 30, 20, 35, 40, 25, 25, 30, 55), nrow = 3,
               dimnames = list(c("A", "B", "C"), c("ALP", "LNP", "GRN")))
  run <- function(eng, kf) simulate_seat_contests(sh, fake_matrix(), party_sd = c(ALP = 3, LNP = 3, GRN = 2),
                                                  n_sims = 300, seed = 11, engine = eng, keep_fp = kf)
  off <- run("cpp", FALSE); on <- run("cpp", TRUE); r <- run("r", TRUE)
  for (x in c("win_prob", "totals", "tcp_share", "tcp_winner")) {
    expect_identical(on[[x]], off[[x]])   # recording draws no random number
    expect_identical(r[[x]], on[[x]])
  }
  expect_null(off$fp_draws)
  expect_identical(dim(on$fp_draws), c(300L, 3L, 3L))
  expect_identical(unname(on$fp_draws), unname(r$fp_draws))
  expect_equal(range(apply(on$fp_draws, c(1, 2), sum)), c(100, 100))
})

test_that("keep_stages records the sets of four and three still in without changing any other output", {
  # review 30 Nov: the "reads only" contract of keep_stages was asserted nowhere
  sh <- matrix(c(38, 40, 20, 2,  45, 35, 15, 5,  30, 30, 25, 15), nrow = 3, byrow = TRUE,
               dimnames = list(c("s1", "s2", "s3"), c("ALP", "LNP", "GRN", "IND")))
  run <- function(ks) simulate_seat_contests(sh, fake_matrix(), party_sd = c(ALP = 2, LNP = 2, GRN = 1.5, IND = 1),
                                             seat_sd = 3, n_sims = 300, seed = 11, engine = "cpp", keep_stages = ks)
  off <- run(FALSE); on <- run(TRUE)
  for (x in c("win_prob", "totals", "tcp_share", "tcp_winner", "tcp_runnerup")) expect_identical(on[[x]], off[[x]])
  expect_null(off$stages)
  for (s in rownames(sh)) {
    four <- on$stages$four[[s]]; three <- on$stages$three[[s]]
    expect_false(is.null(four)); expect_true(all(four$p > 0 & four$p <= 1))
    expect_true(all(lengths(strsplit(four$set, "+", fixed = TRUE)) == 4L))
    expect_false(is.null(three))
    expect_true(all(lengths(strsplit(three$set, "+", fixed = TRUE)) == 3L))
    expect_lte(sum(three$p), 1 + 1e-9)
    # each row's shares are of the three still in, so they sum to 1
    expect_equal(unname(rowSums(as.matrix(three[, c("ALP", "LNP", "GRN", "IND")]))), rep(1, nrow(three)), tolerance = 1e-9)
  }
})

test_that("standing_floor, override_smooth, and flow_cor_rho are byte-identical across R and C++ engines", {
  P <- c("ALP", "LNP", "GRN", "ONP", "IND")
  sh <- matrix(c(
    45, 35, 12,  8,  0,
    38, 40, 14,  0,  8,
    30, 32, 20, 10,  8
  ), nrow = 3, byrow = TRUE, dimnames = list(c("s1", "s2", "s3"), P))
  fm <- build_flow_matrix(data.table::data.table(
    election = "x", seat = rep(c("a", "b"), each = 2), round = 1L,
    from = "GRN", to = c("ALP", "LNP", "ALP", "LNP"),
    votes = c(850, 150, 800, 200)), min_n = 1L)
  ov <- list(
    list("ONP|ALP+GRN+LNP" = c(ALP = 30, LNP = 65, GRN = 5)),
    list("IND|ALP+GRN+LNP" = c(ALP = 60, LNP = 30, GRN = 10)),
    NULL
  )
  args <- list(
    shares = sh, matrix = fm,
    party_sd = stats::setNames(c(2, 2, 1.5, 1.5, 1.5), P),
    seat_sd = 2.5, n_sims = 400, smooth = 0.15, seed = 42,
    flow_sd = 6, zero_absent = TRUE,
    conditional_override = ov,
    standing_floor = 0.02, override_smooth = 0, flow_cor_rho = 0.35
  )
  r_eng <- do.call(simulate_seat_contests, c(args, list(engine = "r")))
  c_eng <- do.call(simulate_seat_contests, c(args, list(engine = "cpp")))
  for (nm in c("win_prob", "totals", "tcp_winner", "tcp_runnerup", "tcp_share")) {
    expect_identical(c_eng[[nm]], r_eng[[nm]])
  }
  expect_identical(c_eng$engine, "cpp")
  # Absent parties (IND in s1, ONP in s2) must still get exactly 0 wins under standing_floor
  expect_false(any(c_eng$win_prob$seat == "s1" & c_eng$win_prob$party == "IND"))
  expect_false(any(c_eng$win_prob$seat == "s2" & c_eng$win_prob$party == "ONP"))

  # override_smooth = 0 removes SMOOTH=0.15 distortion on override hits deterministically
  sh1 <- matrix(c(38, 40, 14, 8), nrow = 1, dimnames = list("s1", c("ALP", "LNP", "GRN", "OTH")))
  fm1 <- build_flow_matrix(data.table::data.table(
    election = "x", seat = rep(c("a", "b"), each = 2), round = 1L,
    from = "GRN", to = c("ALP", "LNP", "ALP", "LNP"),
    votes = c(100, 100, 100, 100)), min_n = 1L)
  ov1 <- list(list("OTH|ALP+GRN+LNP" = c(ALP = 100)))
  go_ov <- function(eng, osm) unname(simulate_seat_contests(
    sh1, fm1, party_sd = stats::setNames(rep(0, 4), colnames(sh1)), seat_sd = 0,
    n_sims = 2, smooth = 0.10, seed = 1, engine = eng,
    conditional_override = ov1, override_smooth = osm)$tcp_share[1, 1])
  # At override_smooth = 0: OTH's 8 goes 100% to ALP -> ALP 46, LNP 40, GRN 14 -> GRN 50/50 -> ALP 53.0%
  expect_equal(go_ov("cpp", 0), 0.53)
  expect_equal(go_ov("r", 0), 0.53)
  expect_equal(go_ov("cpp", NULL), 0.526)
})

test_that("sim_copula and seat_party_cor are byte-identical across R and C++ engines and preserve exact error_q tails + correlations", {
  P <- c("ALP", "LNP", "GRN", "IND")
  sh <- matrix(c(
    42, 38, 12,  8,
    40, 40, 12,  8,
    36, 44, 12,  8,
    35, 35, 15, 15
  ), nrow = 4, byrow = TRUE, dimnames = list(c("s1", "s2", "s3", "s4"), P))
  fm <- build_flow_matrix(data.table::data.table(
    election = "x", seat = rep(c("a", "b"), each = 2), round = 1L,
    from = "GRN", to = c("ALP", "LNP", "ALP", "LNP"),
    votes = c(850, 150, 800, 200)), min_n = 1L)
  # Heavy-tailed empirical error quantiles (Student-t df=3, RMS-normalised to 1)
  pr <- seq(0.005, 0.995, length.out = 201L)
  q_ht <- stats::qt(pr, df = 3); q_ht <- q_ht / sqrt(mean(q_ht^2))
  eq <- matrix(rep(q_ht, each = length(P)), nrow = length(P), ncol = 201L, dimnames = list(P, NULL))
  # Multi-factor seat cluster (region + type)
  sc_mat <- cbind(c(1L, 1L, 2L, 2L), c(1L, 2L, 1L, 2L))
  rho_list <- list(c(ALP = 0.25, LNP = 0.25, GRN = 0.20, IND = 0.10),
                   c(ALP = 0.15, LNP = 0.15, GRN = 0.10, IND = 0.05))
  spc <- matrix(c(
     1.00, -0.45, -0.15, -0.30,
    -0.45,  1.00, -0.10, -0.30,
    -0.15, -0.10,  1.00, -0.20,
    -0.30, -0.30, -0.20,  1.00
  ), nrow = 4, byrow = TRUE, dimnames = list(P, P))
  # 1. Exact R-vs-C++ byte identity with sim_copula + seat_party_cor + multi-factor cluster + error_q
  args <- list(
    shares = sh, matrix = fm,
    party_sd = stats::setNames(c(2, 2, 1.5, 1.5), P),
    level_sd = c(1.10, 8.67), n_sims = 600, smooth = 0.15, seed = 99,
    error_q = eq, seat_cluster = sc_mat, cluster_rho = rho_list,
    standing_floor = 0.002, zero_absent = TRUE, keep_fp = TRUE,
    sim_copula = TRUE, seat_party_cor = spc
  )
  r_eng <- do.call(simulate_seat_contests, c(args, list(engine = "r")))
  c_eng <- do.call(simulate_seat_contests, c(args, list(engine = "cpp")))
  for (nm in c("win_prob", "totals", "tcp_winner", "tcp_runnerup", "tcp_share", "fp_draws")) {
    expect_identical(c_eng[[nm]], r_eng[[nm]])
  }
  expect_identical(c_eng$engine, "cpp")

  # 2. Verify statistical properties with zero statewide shift: within-seat ALP-LNP anti-correlation
  #    and between-seat cluster correlation are both preserved!
  sim_stat <- simulate_seat_contests(
    shares = sh, matrix = fm, party_sd = stats::setNames(rep(0, 4), P),
    level_sd = c(1.10, 8.67), n_sims = 4000, seed = 123,
    error_q = eq, seat_cluster = c(1L, 1L, 2L, 2L),
    cluster_rho = c(ALP = 0.40, LNP = 0.40, GRN = 0.30, IND = 0.20),
    keep_fp = TRUE, sim_copula = TRUE, seat_party_cor = spc, engine = "cpp"
  )
  # s1 & s2 share cluster 1 -> positive ALP correlation across seats
  c_same <- stats::cor(sim_stat$fp_draws[, 1, 1], sim_stat$fp_draws[, 2, 1])
  c_diff <- stats::cor(sim_stat$fp_draws[, 1, 1], sim_stat$fp_draws[, 3, 1])
  expect_gt(c_same, 0.25)
  expect_lt(abs(c_diff), 0.08)
  # Within seat s1, ALP and LNP must be strongly negatively correlated
  c_within <- stats::cor(sim_stat$fp_draws[, 1, 1], sim_stat$fp_draws[, 1, 2])
  expect_lt(c_within, -0.50)

  # 3. Strictly time-forward guard on seat_party_cor_for() & party_sd_cal_for()
  tmp_csv <- tempfile(fileext = ".csv")
  on.exit(unlink(tmp_csv), add = TRUE)
  set.seed(7)
  mk_pair <- function(pr_nm, alp_lnp_sign = -1, sd_mult = 1) {
    n <- 40L
    z1 <- stats::rnorm(n, 0, 3 * sd_mult)
    z2 <- alp_lnp_sign * 0.6 * z1 + stats::rnorm(n, 0, 2.5 * sd_mult)
    data.table::rbindlist(list(
      data.table::data.table(pair = pr_nm, seat = paste0("st", seq_len(n)), party = "ALP", xgb_pred = 40, actual_share = 40 + z1),
      data.table::data.table(pair = pr_nm, seat = paste0("st", seq_len(n)), party = "LNP", xgb_pred = 40, actual_share = 40 + z2)
    ))
  }
  # 4 earlier pairs with negative ALP-LNP cor; target fed2025 + future sa2026 poisoned with huge +cor & 10x SD
  dt_syn <- data.table::rbindlist(list(
    mk_pair("fed2010", -1, 1), mk_pair("fed2013", -1, 1),
    mk_pair("fed2016", -1, 1), mk_pair("fed2019", -1, 1),
    mk_pair("fed2025", +1, 10), mk_pair("sa2026", +1, 10)
  ))
  data.table::fwrite(dt_syn, tmp_csv)
  C_tf <- seat_party_cor_for("fed2025", c("ALP", "LNP"), pred_path = tmp_csv)
  expect_true(is.matrix(C_tf))
  expect_equal(attr(C_tf, "n_elections"), 4L)
  expect_lt(C_tf["ALP", "LNP"], -0.20)   # must NOT be poisoned by fed2025/sa2026
  sd_tf <- party_sd_cal_for("fed2025", c("ALP", "LNP"), mode = "damp", pred_path = tmp_csv)
  expect_equal(attr(sd_tf, "n_elections"), 4L)
  expect_lt(sd_tf[["ALP"]], 1.05)        # must NOT be inflated by 10x future noise
  # apply_party_sd_cal scales level_sd matrix accurately
  ov_scaled <- apply_party_sd_cal(NULL, sh, c(1.10, 8.67), NULL, c(ALP = 0.90, LNP = 0.95, GRN = 0.80, IND = 1.15))
  expect_equal(dim(ov_scaled), dim(sh))
  base_alp1 <- 1.10 + 8.67 * sqrt(0.42 * 0.58)
  expect_equal(unname(ov_scaled["s1", "ALP"]), base_alp1 * 0.90, tolerance = 1e-10)
})
