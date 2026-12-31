# Tests for shared Sportsbet/TAB/Betfair readers in scripts/benchmark_books.R.

test_that("bk_read_sportsbet skips newer non-seat events (e.g. Sworn in Government) and picks seat markets", {
  skip_if_not_installed("oddsdata")
  skip_if_not_installed("jsonlite")
  root <- pkg_root()
  bb <- file.path(root, "scripts", "benchmark_books.R")
  skip_if_not(file.exists(bb), "scripts/benchmark_books.R absent in installed check dir")
  env <- new.env(parent = baseenv())
  sys.source(bb, envir = env)

  td <- tempfile("sb_test"); dir.create(td, recursive = TRUE)
  on.exit(unlink(td, recursive = TRUE), add = TRUE)

  mk_mkt <- function(id, name) {
    list(
      id = id, name = name, statusCode = "A",
      selections = list(
        list(id = id * 10L + 1L, name = "Labor", price = list(winPrice = 1.80)),
        list(id = id * 10L + 2L, name = "Liberal", price = list(winPrice = 2.10))
      )
    )
  }
  # Older file: 12 seat markets (the real Seat Betting event)
  seats_json <- jsonlite::toJSON(
    lapply(1:12, function(i) mk_mkt(i, paste0("Seat", i))),
    auto_unbox = TRUE
  )
  f_seats <- file.path(td, "event-100001-markets-100000.json")
  writeLines(seats_json, f_seats)

  # Newer file (sorts later alphabetically): 1 non-seat market ("Sworn in Government")
  non_seat_json <- jsonlite::toJSON(
    list(mk_mkt(999L, "Sworn in Government")),
    auto_unbox = TRUE
  )
  f_gov <- file.path(td, "event-999999-markets-120000.json")
  writeLines(non_seat_json, f_gov)

  rd <- function(f) paste(readLines(f, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  res <- env$bk_read_sportsbet(td, rd, min_markets = 10L)
  expect_false(is.null(res))
  expect_identical(basename(res$file), basename(f_seats))
  expect_equal(data.table::uniqueN(res$data$seat), 12L)
  expect_false("Sworn in Government" %in% res$data$seat)

  # Only non-seat file present -> NULL, never silently parses Sworn in Government as a seat
  unlink(f_seats)
  expect_null(env$bk_read_sportsbet(td, rd, min_markets = 10L))
})
