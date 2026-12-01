pe_sheet <- function(bad = FALSE) {
  m <- matrix(NA_character_, 20, 9)
  m[1, 1] <- "Postal And Early Voting Summary"; m[4, 1] <- "As at 02/12/2026 08:20 am"
  m[6, 1] <- "General Postal Voter (GPV) count: 220,370"
  m[10, c(2, 6, 8)] <- c("Postal Vote Applications", "Postal Votes", "Early Votes")
  m[11, ] <- c("Date", "Processed on the day", "Progressive Total", "Cancelled on the day", "Progressive Total", "Returned", "Progressive Total", "Returned", "Progressive Total")
  m[12, ] <- c("07/11/2026", "150", "150", "2", "2", "0", "0", "0", "0")
  m[13, ] <- c("Albert Park", "91", "91", "0", "0", "0", "0", "0", "0")
  m[14, ] <- c("Ashwood", "59", "59", "2", "2", "0", "0", "0", "0")
  m[15, ] <- c("Total", "150", "150", "2", "2", "0", "0", "0", "0")
  m[16, ] <- c("27/11/2026", "30", "180", "0", "2", "1,200", "1,200", "20000", "20000")
  m[17, ] <- c("Albert Park", "10", "101", "0", "0", "700", "700", if (bad) "1" else "12000", "12000")
  m[18, ] <- c("Ashwood", "20", "79", "0", "2", "500", "500", "8000", "8000")
  m[19, ] <- c("Total", "30", "180", "0", "2", "1200", "1200", "20000", "20000")
  m
}

test_that("the VEC's postal and early voting summary reads into one row per district and day", {
  d <- vec_postal_early_parse(pe_sheet())
  expect_equal(nrow(d), 4L); expect_identical(sort(unique(d$district)), c("Albert Park", "Ashwood"))   # Total rows left out
  expect_identical(attr(d, "as_at"), "As at 02/12/2026 08:20 am")
  last <- d[d$date == max(d$date)]
  expect_equal(last$early_total[last$district == "Albert Park"], 12000)
  expect_equal(last$postal_total[last$district == "Ashwood"], 500)
  expect_equal(last$pva_total - last$pva_cancel_total, c(101, 77))
  expect_s3_class(d$date, "Date")
  # a district column that does not add up to the day's statewide row is reported, not swallowed
  expect_message(vec_postal_early_parse(pe_sheet(bad = TRUE)), "VPE4~")
  expect_error(vec_postal_early_parse(pe_sheet()[, 1:5]), "VPE1")
})

test_that("REAL: the 2 Dec 2026 summary reads with 88 districts", {
  f <- "C:/night28/vec-index/probe/postal-early.xls"
  testthat::skip_if_not(file.exists(f) && requireNamespace("readxl", quietly = TRUE), "summary not on disk")
  d <- vec_postal_early_read(f)
  expect_equal(data.table::uniqueN(d$district), 88L)
  expect_equal(max(d$date), as.Date("2026-12-01"))
})
