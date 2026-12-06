# Each seat's early and postal votes (R/vec_postal_early.R, night_votes_by_type()).

test_that("night_votes_by_type gives counted, previous-election and VEC figures per seat, NULL where one is missing", {
  live <- data.table::data.table(district = c("A", "A", "A", "B", "B"), booth_type = c("early", "postal", "ordinary", "early", "postal"),
                                 party = "x", votes = c(100, 40, 500, 0, 25))
  ref <- data.table::data.table(district = c("A", "A", "B", "B"), booth_type = c("early", "postal", "early", "postal"), votes = c(80, 30, 90, 20), ref_year = 2022L)
  sheet <- data.table::data.table(district = c("A", "B", "A", "B"), date = as.Date(c("2026-11-30", "2026-11-30", "2026-12-02", "2026-12-02")),
                                  early_total = c(1, 1, 150, 120), postal_total = c(1, 1, 60, 33))
  attr(sheet, "as_at") <- "As at 03/12/2026 08:42 am"
  o <- night_votes_by_type(live, ref, sheet)
  expect_identical(names(o), c("A", "B"))
  expect_equal(o$A$early, list(counted = 100, expected_prev = 80, vec_taken = 150))      # the sheet's LAST day, not the first
  expect_equal(o$A$postal, list(counted = 40, expected_prev = 30, vec_returned = 60))
  expect_null(o$B$early$counted)                                                         # nothing counted yet: NULL, not 0
  expect_equal(o$B$postal$counted, 25); expect_identical(o$A$vec_as_at, "As at 03/12/2026 08:42 am")
  o2 <- night_votes_by_type(live, ref, NULL)                                             # no sheet: the VEC figures are left out
  expect_null(o2$A$early$vec_taken); expect_null(o2$A$vec_as_at); expect_equal(o2$A$early$counted, 100)
  expect_null(night_votes_by_type(live[0, ], ref, sheet))
})

test_that("night_unseen_known adds the early, postal and late-type votes the VEC's figures say are still out, never negative", {
  live <- data.table::data.table(district = c("A", "A", "A", "B", "B"), booth_type = c("early", "postal", "absent", "early", "postal"), votes = c(900, 40, 30, 2000, 10))
  ref <- data.table::data.table(district = c("A", "A", "A", "B"), booth = NA_character_, booth_type = c("early", "absent", "provisional", "absent"),
                                candidate = "x", party = "ALP", votes = c(80, 50, 7, 20), ref_year = 2022L)
  sheet <- data.table::data.table(district = c("A", "B"), date = as.Date("2026-12-05"), early_total = c(1000, 1000), postal_total = c(100, 100))
  u <- night_unseen_known(live, ref, sheet, formal = c(early = 0.95, postal = 0.9))
  expect_equal(u[["A"]], (950 - 900) + (90 - 40) + (50 - 30) + 7)    # early + postal + absents left + provisionals (none counted)
  expect_equal(u[["B"]], 0 + (90 - 10) + 20)                          # more early votes counted than issued x formal: 0, not negative
  expect_null(night_unseen_known(live, ref, NULL)); expect_null(night_unseen_known(live[0], ref, sheet))
  expect_false("C" %in% names(night_unseen_known(rbind(live, data.table::data.table(district = "C", booth_type = "early", votes = 5)), ref, sheet)))   # not in the sheet: left out
})
