# AUSPOL_VOTE_TYPE_FEAT: independents' shift from the previous election's postal and absent share (OTH_RIGHT refused)
# (R/vote_type_adjust.R, plans/prereg-vote-type-followup-2026-12-01.md). Synthetic tables only: no output/ files.

.vt_fixture <- function(slope = -0.8, seed = 1L) {
  set.seed(seed)
  pairs <- c("fed2013", "vic2014", "fed2016", "vic2018", "fed2019", "vic2022")
  tab <- data.table::rbindlist(lapply(pairs, function(p) {
    data.table::data.table(pair = p, seat = sprintf("S%02d", 1:60), prev_postal = 8 + 3 * stats::rnorm(60),
                           prev_absent = 6 + 2 * stats::rnorm(60))
  }))
  tr <- data.table::copy(tab)
  tr[, z := (prev_postal - mean(prev_postal)) / stats::sd(prev_postal), by = pair]
  # independents stand in 50 of 60 seats; where none stands both shares are 0
  tr[, stands := as.integer(sub("S", "", seat)) <= 50]
  tr[, `:=`(party = "IND", xgb_pred = ifelse(stands, 10, 0),
            actual_share = ifelse(stands, 10 + slope * z + stats::rnorm(.N, sd = 2), 0))]
  list(tab = tab, training = tr[, c("pair", "seat", "party", "actual_share", "xgb_pred"), with = FALSE])
}

test_that("the slope is recovered from earlier elections only, on rows where the class stood, and shrunk", {
  fx <- .vt_fixture()
  fit <- auspol:::vote_type_slope("vic2022", fx$training, "no-such-file.csv", character(0), fx$tab, "IND",
                                  c("prev_postal", "prev_absent"))
  expect_equal(fit$n_el, 5L)                      # vic2022 itself is not in its own training rows
  expect_equal(fit$n, 250L)                       # 50 standing seats x 5 elections
  expect_lt(abs(fit$b[["prev_postal"]] - (-0.8)), 0.3)
  expect_lt(abs(fit$b_shrunk[["prev_absent"]]), 0.25)   # a column with no signal keeps almost nothing
  expect_true(all(fit$w >= 0 & fit$w <= 1))
  expect_null(auspol:::vote_type_slope("fed2016", fx$training, "no-such-file.csv", character(0), fx$tab, "IND",
                                       "prev_postal"))   # fewer than three earlier elections: no slope
})

test_that("a deliberately broken input changes the answer: no signal keeps almost nothing", {
  fx <- .vt_fixture(slope = 0, seed = 7L)
  fit <- auspol:::vote_type_slope("vic2022", fx$training, "no-such-file.csv", character(0), fx$tab, "IND", "prev_postal")
  expect_lt(abs(fit$b_shrunk[["prev_postal"]]), 0.25)
  fx2 <- .vt_fixture(slope = -0.8)
  fit2 <- auspol:::vote_type_slope("vic2022", fx2$training, "no-such-file.csv", character(0), fx2$tab, "IND", "prev_postal")
  expect_lt(fit2$b_shrunk[["prev_postal"]], -0.4)
})

test_that("off means NULL; a seat where the class does not stand, or with no value, gets exactly zero", {
  fx <- .vt_fixture()
  seats <- c(sprintf("S%02d", 1:60), "Brand New Seat")
  shares <- matrix(c(rep(10, 50), rep(0, 10), 10, rep(40, 61)), ncol = 2, dimnames = list(seats, c("IND", "ALP")))
  withr::local_envvar(AUSPOL_VOTE_TYPE_FEAT = "0")
  expect_null(auspol:::vote_type_adjust(shares, "vic2022", fx$training, "no-such-file.csv", character(0), tab = fx$tab))
  withr::local_envvar(AUSPOL_VOTE_TYPE_FEAT = "1")
  out <- auspol:::vote_type_adjust(shares, "vic2022", fx$training, "no-such-file.csv", character(0), tab = fx$tab)
  expect_named(out, "IND")                        # OTH_RIGHT is not a column of this matrix
  expect_true(all(out$IND[51:60] == 0))           # no independent stands: never created
  expect_equal(out$IND[61], 0)                    # no previous value: no shift
  expect_gt(sum(out$IND[1:50] != 0), 40)
  # the shift follows the seat's postal share: negative slope, so high-postal seats go down
  v <- fx$tab[pair == "vic2022"]$prev_postal[1:50]
  expect_lt(stats::cor(out$IND[1:50], v), -0.8)
})

test_that("shifts sum to zero over the seats where the class stands: no unestimated level shift", {
  # The fit centres within election over the rows where independents stood; the apply step must centre over the same
  # seats. Before 1 Dec 2026 it centred over every seat, so where independents stood in high-postal seats the
  # election got an independents-down level shift nobody fitted (prereg-vote-type-followup ADDENDUM).
  fx <- .vt_fixture()
  v <- fx$tab[pair == "vic2022"]$prev_postal
  seats <- sprintf("S%02d", 1:60)
  stands <- rank(-v) <= 30                        # independents stand in the 30 highest-postal seats
  shares <- matrix(ifelse(stands, 10, 0), ncol = 1, dimnames = list(seats, "IND"))
  withr::local_envvar(AUSPOL_VOTE_TYPE_FEAT = "1")
  out <- auspol:::vote_type_adjust(shares, "vic2022", fx$training, "no-such-file.csv", character(0), tab = fx$tab)
  expect_true(all(out$IND[!stands] == 0))
  expect_gt(sum(abs(out$IND[stands])), 5)         # it did shift the standing seats
  expect_lt(abs(sum(out$IND[stands])), 1e-8)      # and the shifts cancel across them
})

test_that("the placebo permutes the columns within election and announces itself", {
  fx <- .vt_fixture()
  shares <- matrix(10, 60, 1, dimnames = list(sprintf("S%02d", 1:60), "IND"))
  withr::local_envvar(AUSPOL_VOTE_TYPE_FEAT = "1")
  real <- auspol:::vote_type_adjust(shares, "vic2022", fx$training, "no-such-file.csv", character(0), tab = fx$tab)
  withr::local_envvar(AUSPOL_VOTE_TYPE_FEAT = "shuffle")
  log <- utils::capture.output(pl <- auspol:::vote_type_adjust(shares, "vic2022", fx$training, "no-such-file.csv",
                                                                character(0), tab = fx$tab))
  expect_true(any(grepl("SHUFFLED PLACEBO", log)))
  expect_false(isTRUE(all.equal(real$IND, pl$IND)))
  withr::local_envvar(AUSPOL_VOTE_TYPE_FEAT = "yes")
  expect_error(auspol:::vote_type_mode(), "must be")
})
