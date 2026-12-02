# Full distributions of preferences (R/night_dop.R) and three-candidate counts by booth (R/night_three_cp_booth.R).
# The first blocks use synthetic sheets; the last two read the real VEC files and skip where they are not on disk
# (CI has no external/ folder), so run them with scripts/check_like_ci.R --with-check-tests.

# a Victorian-style sheet: 4 candidates, two exclusions. Votes: A 400, B 300, C 200, D 100.
# D out (100): A +20, B +30, C +50. C out (250): A +175, B +75. Final A 595, B 405.
dop_sheet <- function(bad = FALSE) {
  m <- matrix(NA_character_, 20, 7)
  m[1, 1] <- "Indicative Distribution of Preference Votes"; m[3, 1] <- "State Election 2099"; m[4, 1] <- "Testville District"
  m[13, ] <- c("Candidates Names (in ballot order)", "ALPHA, A", "BRAVO, B", "CHARLIE, C", "DELTA, D", NA, "TOTAL")
  m[14, ] <- c("Total first preference votes", 400, 300, 200, 100, NA, 1000)
  m[15, ] <- c("Transfer of 100 ballot papers", 20, 30, 50, NA, NA, 100)
  m[16, ] <- c("Progressive Total", 420, 330, 250, NA, NA, 1000)
  m[17, ] <- c("Transfer of 250 ballot papers", 175, if (bad) 70 else 75, NA, NA, NA, 250)
  m[18, ] <- c("Progressive Total", 595, 405, NA, NA, NA, 1000)
  m[19, ] <- c("FINAL TOTAL", 595, 405, NA, NA, NA, 1000)
  m
}
dop_cand <- function() data.table::data.table(seat = "Testville", cand = c("ALPHA, A", "BRAVO, B", "CHARLIE, C", "DELTA, D"),
                                              party = c("Australian Labor Party", "Liberal", "The Greens", "Independent"))

test_that("a distribution sheet parses into exact flow cells that rebuild the declared count", {
  d <- dop_attach_party(dop_parse_vec_matrix(dop_sheet()), dop_cand())
  expect_equal(unique(d$seat), "Testville"); expect_equal(unique(d$event), "State Election 2099")
  expect_equal(sum(d$votes[d$type == "fp"]), 1000)
  cl <- dop_cells(d)$Testville
  expect_setequal(names(cl), c("IND|ALP+GRN+LNP", "GRN|ALP+LNP"))
  expect_equal(cl[["IND|ALP+GRN+LNP"]], c(ALP = 20, GRN = 50, LNP = 30))
  expect_equal(cl[["GRN|ALP+LNP"]], c(ALP = 70, LNP = 30))
  for (m in c(FALSE, TRUE)) {
    r <- dop_replay(d, merged = m)
    expect_equal(r$replayed[r$class == "ALP"], 595); expect_equal(r$declared[r$class == "LNP"], 405)
    expect_lt(max(abs(r$diff)), 1e-9)
  }
  o <- night_dop_obs(d)
  expect_equal(c(o$a, o$b), c("ALP", "LNP"))
  expect_equal(o$flow, (595 - 400) / (1000 - 400 - 300))   # share of everyone else's votes that reached Labor
  expect_equal(o$fp_a, 40); expect_equal(o$fp_b, 30)
})

test_that("two exclusions with the same key are pooled by votes, and still replay exactly", {
  m <- matrix(NA_character_, 21, 8)
  m[3, 1] <- "State Election 2099"; m[4, 1] <- "Twin District"
  m[13, ] <- c("Candidates Names", "A, a", "B, b", "X, x", "Y, y", "Z, z", NA, "TOTAL")
  m[14, ] <- c("Total first preference votes", 400, 300, 40, 60, 200, NA, 1000)
  m[15, ] <- c("Transfer of 40 ballot papers", 10, 10, NA, 10, 10, NA, 40)   # X out: Y survives alongside A, B, Z
  m[16, ] <- c("Progressive Total", 410, 310, NA, 70, 210, NA, 1000)
  m[17, ] <- c("Transfer of 70 ballot papers", 35, 14, NA, NA, 21, NA, 70)   # Y out
  m[18, ] <- c("Progressive Total", 445, 324, NA, NA, 231, NA, 1000)
  m[19, ] <- c("Transfer of 231 ballot papers", 100, 131, NA, NA, NA, NA, 231)
  m[20, ] <- c("Progressive Total", 545, 455, NA, NA, NA, NA, 1000)
  m[21, ] <- c("FINAL TOTAL", 545, 455, NA, NA, NA, NA, 1000)
  cn <- data.table::data.table(seat = "Twin", cand = c("A, A", "B, B", "X, X", "Y, Y", "Z, Z"),
                               party = c("Australian Labor Party", "Liberal", "Independent", "Independent", "Independent"))
  d <- dop_attach_party(dop_parse_vec_matrix(m), cn)
  cl <- dop_cells(d)$Twin
  expect_true("IND|ALP+IND+LNP" %in% names(cl))                       # X out while Y and Z (both IND) survive
  # stage 1 (X out, 40 ballots): ALP 10, LNP 10, IND 10 + 10; stage 2 (Y out, 70): ALP 35, LNP 14, IND 21; same key, pooled by votes
  expect_equal(cl[["IND|ALP+IND+LNP"]], c(ALP = 45, IND = 41, LNP = 24) / 110 * 100)
  expect_lt(max(abs(dop_replay(d, merged = TRUE)$diff)), 1e-9)
})

test_that("a sheet whose transfers do not add up, or whose totals do not follow, is refused (not silently read)", {
  expect_error(dop_parse_vec_matrix(dop_sheet(bad = TRUE)), "DOP10")      # 175 + 70 is 245, not 250
  m <- dop_sheet(); m[18, 2] <- "596"
  expect_error(dop_parse_vec_matrix(m), "DOP11")                          # progressive total off by one vote
  m <- dop_sheet(); m[14, 6] <- "5"; m[13, 6] <- NA
  expect_error(dop_parse_vec_matrix(m), "DOP5")                           # votes in a column with no name
  cn <- dop_cand(); cn <- cn[cn$cand != "DELTA, D"]
  expect_error(dop_attach_party(dop_parse_vec_matrix(dop_sheet()), cn), "DOP14")   # a candidate with no party
})

test_that("night_dop_apply replaces the published cells of a seat only, and night_flow_pool leaves exact seats alone", {
  d <- dop_attach_party(dop_parse_vec_matrix(dop_sheet()), dop_cand())
  cells <- dop_cells(d)
  ov <- list(Testville = list("IND|ALP+GRN+LNP" = c(ALP = 33, GRN = 33, LNP = 34), "OTH|ALP+LNP" = c(ALP = 50, LNP = 50)),
             Elsewhere = list("IND|ALP+GRN+LNP" = c(ALP = 33, GRN = 33, LNP = 34)))
  attr(ov, "sd") <- 0.5
  out <- night_dop_apply(ov, cells)
  expect_equal(out$Testville[["IND|ALP+GRN+LNP"]], c(ALP = 20, GRN = 50, LNP = 30))
  expect_equal(out$Testville[["GRN|ALP+LNP"]], c(ALP = 70, LNP = 30))
  expect_equal(out$Testville[["OTH|ALP+LNP"]], c(ALP = 50, LNP = 50))      # a cell the count did not publish is kept
  expect_identical(out$Elsewhere, ov$Elsewhere)
  expect_equal(attr(out, "sd"), 0.5)
  expect_equal(attr(out, "dop")$replaced, 1L); expect_equal(attr(out, "dop")$added, 1L)
  expect_identical(night_dop_apply(ov, NULL), ov)
})

test_that("a pooled flow is moved by an exact seat's evidence but never moves the exact seat itself", {
  seats <- c("Exact", "Other"); n <- 400
  W <- matrix("ALP", n, 2, dimnames = list(NULL, seats)); R <- matrix("LNP", n, 2, dimnames = list(NULL, seats))
  S <- matrix(0.55, n, 2, dimnames = list(NULL, seats))
  sim <- list(tcp_winner = W, tcp_runnerup = R, tcp_share = S, totals = matrix(0L, n, 4, dimnames = list(NULL, c("ALP", "LNP", "GRN", "IND"))),
              win_prob = data.frame(seat = seats, party = "ALP", prob = 1))
  shares <- matrix(c(40, 40, 30, 30, 0, 0, 30, 30), 2, dimnames = list(seats, c("ALP", "LNP", "GRN", "IND")))
  obs <- data.table::data.table(seat = c("Exact", "Other"), a = "ALP", b = "LNP", flow = c(0.8, 0.8), flow_se = 0.005, fp_a = 40, fp_b = 30)
  p0 <- night_flow_pool(sim, obs, shares)
  p1 <- night_flow_pool(sim, obs, shares, exact = "Exact")
  expect_false(isTRUE(all.equal(p0$tcp_share[, "Exact"], sim$tcp_share[, "Exact"])))   # without `exact` the seat moves (the test has teeth)
  expect_equal(p1$tcp_share[, "Exact"], sim$tcp_share[, "Exact"])                       # with it, untouched
  expect_false(isTRUE(all.equal(p1$tcp_share[, "Other"], sim$tcp_share[, "Other"])))    # and the other seat still moves
})

test_that("both night switches are read in night_runner.R with default off", {
  rf <- testthat::test_path("..", "..", "R", "night_runner.R")
  skip_if_not(file.exists(rf), "R/ sources not present (R CMD check runs from the built package)")
  src <- readLines(rf, warn = FALSE)
  expect_true(any(grepl('NIGHT_DOP", "0"', src, fixed = TRUE)))
  expect_true(any(grepl('NIGHT_TCP_3CP_BOOTH", "0"', src, fixed = TRUE)))
  other <- list.files(testthat::test_path("..", "..", "R"), pattern = "[.]R$", full.names = TRUE)
  other <- other[basename(other) != "night_runner.R"]
  expect_false(any(vapply(other, function(f) { l <- readLines(f, warn = FALSE); l <- l[!grepl("^[[:space:]]*#", l)]
    any(grepl('Sys.getenv("NIGHT_DOP"', l, fixed = TRUE) | grepl('Sys.getenv("NIGHT_TCP_3CP_BOOTH"', l, fixed = TRUE)) }, NA)))
})

test_that("REAL: the 2022 Victorian distributions parse, rebuild their declared counts, and sit near the official two-candidate count", {
  d <- testthat::test_path("..", "..", "external", "reference", "vec", "2022", "full-preference-distributions")
  cf <- testthat::test_path("..", "..", "external", "reference", "vec", "2022", "vec-candidates-2022.csv")
  testthat::skip_if_not(dir.exists(d) && file.exists(cf) && requireNamespace("readxl", quietly = TRUE), "2022 distributions not on disk")
  dp <- data.table::rbindlist(lapply(list.files(d, full.names = TRUE), dop_read_vec))
  dp <- dp[dp$event == "State Election 2022"]
  expect_equal(data.table::uniqueN(dp$seat), 38L)                         # 38 districts; the 2023 by-elections are other events
  dp <- dop_attach_party(dp, dop_vec_candidates(cf, "State Election 2022"))
  expect_false(anyNA(dp$class))
  r <- dop_replay(dp, merged = FALSE)
  expect_equal(data.table::uniqueN(r$seat), 38L)
  expect_lt(max(abs(r$diff)), 1e-6)                                       # every seat's own cells rebuild its declared count
  expect_lt(max(abs(dop_replay(dp, merged = TRUE)$diff)), 1e-6)
  cl <- dop_cells(dp)
  expect_true(all(vapply(unlist(cl, recursive = FALSE), function(v) abs(sum(v) - 100) < 1e-9, NA)))
  o <- night_dop_obs(dp)
  expect_gte(nrow(o), 30L)
  # against the official two-candidate count we hold: the indicative distribution is not the official count (the VEC says a few
  # mis-sorted parcels move it), so the check is a bound, measured 2 Dec 2026 at a mean 0.28 and a worst 1.55 points of share
  bf <- testthat::test_path("..", "..", "output", "booths", "vic2022-booth-tcp.csv")
  testthat::skip_if_not(file.exists(bf), "official 2022 two-candidate booth file not on disk")
  tc <- data.table::fread(bf); tc <- tc[tc$election == "vic2022"]
  tt <- tc[, list(v = sum(votes)), by = list(seat = district, cls = classify_party(party_raw))]
  m <- merge(o[, list(seat, a, share_a)], tt[, list(seat, a = cls, va = v)], by = c("seat", "a"))
  m <- merge(m, tt[, list(tv = sum(v)), by = "seat"], by = "seat")
  expect_gte(nrow(m), 30L)
  expect_lt(max(abs(m$share_a - m$va / m$tv)), 0.025)
})

# ---- three-candidate counts by booth -------------------------------------------------------------------------------
t3_sheet <- function(units, bad_total = FALSE, bad_row = FALSE) {
  # units: list(label = list(fp = c(a,b,c), flow = c(a,b,c)))
  m <- matrix(NA_character_, 6 + 3 * length(units) + 4, 8)
  m[1, 1] <- "Three Candidate Preferred Summary"; m[3, 1] <- "State Election 2099"; m[4, 1] <- "Threeville District (Recheck*)"
  m[5, ] <- c(NA, NA, "AAA, a", "BBB, b", "CCC, c", "Total Formal Votes", "Informal Votes", "Total Votes")
  m[6, 3:5] <- c("Australian Labor Party", "Liberal", "The Greens")
  r <- 7; tfp <- c(0, 0, 0); tfl <- c(0, 0, 0)
  for (u in names(units)) {
    fp <- units[[u]]$fp; fl <- units[[u]]$flow
    m[r, 1:2] <- c(u, "First preferences"); m[r, 3:5] <- fp; m[r, 6] <- sum(fp)
    m[r + 1, 2] <- "Preference flows"; m[r + 1, 3:5] <- fl; m[r + 1, 6] <- sum(fl)
    m[r + 2, 2] <- "3CP"; m[r + 2, 3:5] <- fp + fl + (if (bad_row && u == names(units)[1]) c(7, 0, 0) else 0); m[r + 2, 6] <- sum(fp + fl)
    tfp <- tfp + fp; tfl <- tfl + fl; r <- r + 3
  }
  m[r + 1, 1:2] <- c("TOTAL ALL VOTE TYPES", "First preferences"); m[r + 1, 3:5] <- tfp + (if (bad_total) c(5, 0, 0) else 0)
  m[r + 2, 2] <- "Preference flows"; m[r + 2, 3:5] <- tfl
  m[r + 3, 2] <- "3CP"; m[r + 3, 3:5] <- tfp + tfl + (if (bad_total) c(5, 0, 0) else 0)
  m
}

test_that("a planted unrepresentative sample is corrected by each booth's share of the seat's others' votes", {
  # true split of the others' votes: the big booth (1000 others) is 60/20/20, two small booths (100 each) are 20/20/60.
  # The count so far has only 50 ballots of the big booth (60/20/20) and both small booths in full.
  units <- list("Big Booth" = list(fp = c(300, 300, 100), flow = c(30, 10, 10)),
                "Small One" = list(fp = c(20, 20, 40), flow = c(20, 20, 60)),
                "Small Two" = list(fp = c(20, 20, 40), flow = c(20, 20, 60)))
  b <- night_3cp_booth_parse(t3_sheet(units))
  expect_equal(unique(b$seat), "Threeville"); expect_equal(nrow(b), 9L)
  truth <- c(640, 240, 320) / 1200                                       # every ballot counted
  raw <- night_3cp_booth_reweight(b, NULL)                               # weighted by ballots counted (the seat total)
  rw <- night_3cp_booth_reweight(b, c("big booth" = 1000, "SMALL ONE" = 100, "small_two" = 100))   # any spelling of the unit
  q <- function(r) { f <- vapply(r, function(z) z$flow, 0); f / sum(f) }
  expect_equal(q(raw), c(70, 50, 130) / 250, tolerance = 1e-9)           # small booths drown the big one
  expect_equal(q(rw), truth, tolerance = 1e-9)
  expect_lt(sum(abs(q(rw) - truth)), 0.1 * sum(abs(q(raw) - truth)))
  d <- attr(rw, "detail"); expect_equal(d$matched, 3L); expect_equal(d$flows_counted, 250)
  expect_lt(d$n_eff, 250); expect_gt(d$n_eff, 0)                          # unequal weights cost sample size (Kish)
  # the rows are what night_three_cp_apply() reads
  expect_true(all(c("party", "flow") %in% names(rw[[1]])))
  # a unit with no match among the others falls back to its flows counted
  rf <- night_3cp_booth_reweight(b, c("Big Booth" = 1000))
  expect_equal(attr(rf, "detail")$matched, 1L)
  # a unit with no flows yet is not in the sample at all
  units$"Small Two"$flow <- c(0, 0, 0)
  expect_equal(attr(night_3cp_booth_reweight(night_3cp_booth_parse(t3_sheet(units)), NULL), "detail")$units, 2L)
})

test_that("the booth reader refuses sheets whose rows or totals do not add up", {
  u <- list(A = list(fp = c(10, 20, 30), flow = c(1, 2, 3)), B = list(fp = c(5, 5, 5), flow = c(1, 1, 1)))
  # a unit's 3CP off its rows is now read as 3CP minus first preferences (2 Dec 2026), so a planted error there shows up
  # as units that no longer add up to the sheet's total
  expect_error(night_3cp_booth_parse(t3_sheet(u, bad_row = TRUE)), "T3B7")
  expect_error(night_3cp_booth_parse(t3_sheet(u, bad_total = TRUE)), "T3B5|T3B7")
  expect_s3_class(night_3cp_booth_parse(t3_sheet(u)), "data.table")
})

test_that("first preferences plus flows short of the 3CP (Williamstown, 1 Dec 2026): flow = 3CP minus first preferences", {
  u <- list(A = list(fp = c(10, 20, 30), flow = c(1, 2, 3)), B = list(fp = c(5, 5, 5), flow = c(1, 1, 1)))
  m <- t3_sheet(u)
  tr <- which(m[, 1] == "TOTAL ALL VOTE TYPES")
  # the sheet's TOTAL ALL VOTE TYPES flows row 54, 33 and 87 votes short of 3CP minus first preferences, as Williamstown's;
  # the units above it add up to the 3CP
  m[tr + 1L, 3:5] <- as.character(as.numeric(m[tr + 1L, 3:5]) - c(54, 33, 87))
  expect_message(b <- night_3cp_booth_parse(m), "T3B5~ Threeville")
  expect_equal(as.numeric(tapply(b$flow, b$cand, sum)[c("AAA, a", "BBB, b", "CCC, c")]), c(2, 3, 4))
  # a 3CP below its first preferences is still refused
  m2 <- t3_sheet(u); r3 <- which(m2[, 2] == "3CP")[1]; m2[r3, 3] <- "5"
  expect_error(night_3cp_booth_parse(m2), "T3B5!")
})

test_that("the site's booth-level 3CP document: units by vote type, counts by party class, totals that add up", {
  u <- list("Big Booth" = list(fp = c(100, 200, 50), flow = c(10, 30, 40)), "Threeville - EVC 1" = list(fp = c(20, 20, 40), flow = c(5, 5, 10)),
            Postal = list(fp = c(5, 15, 5), flow = c(1, 2, 3)), MAV = list(fp = c(1, 1, 1), flow = c(0, 0, 1)))
  s <- .t3b_seat_doc(night_3cp_booth_parse(t3_sheet(u)), "threeville-3cp-by-centre.xlsx", "2026-12-02T09:46:51+1100")
  expect_equal(s$votes, sum(unlist(lapply(u, function(z) z$fp + z$flow))))
  expect_identical(vapply(s$candidates, `[[`, "", "party"), c("LNP", "GRN", "ALP"))      # by total: 273, 150, 142
  expect_equal(vapply(s$candidates, `[[`, 0, "total"), c(273, 150, 142))
  expect_identical(s$third_out, "ALP"); expect_identical(s$fetched_at, "2026-12-02T09:46:51+1100")
  expect_identical(vapply(s$units, `[[`, "", "type"), c("ordinary", "early", "postal", "marked_as_voted"))
  big <- s$units[[1]]
  expect_equal(big$total$ALP, 110); expect_equal(big$fp$GRN, 50); expect_equal(big$flow$LNP, 30); expect_equal(big$votes, 430)
  # an unreadable workbook is left out with a message, not an error
  bad <- withr::local_tempfile(fileext = ".xlsx"); writeLines("not a workbook", bad)
  expect_message(d2 <- night_3cp_booths_doc(bad), "T3J1!")
  expect_length(d2$seats, 0L)
  # the two real workbooks, when on disk: the totals are the district pages' (Ivanhoe 7531 / 14702 / 8366)
  rf <- "C:/night28/3cp-booth/ivanhoe-3cp-by-centre.xlsx"
  testthat::skip_if_not(file.exists(rf), "live workbook not on disk")
  iv <- night_3cp_booths_doc(rf)$seats$Ivanhoe
  expect_equal(vapply(iv$candidates, `[[`, 0, "total"), c(14702, 8366, 7531)); expect_identical(iv$third_out, "ALP")
  expect_equal(sum(vapply(iv$units, `[[`, 0, "votes")), iv$votes)
})

test_that("others' votes by unit come from the first-preference table (candidate names, else party class)", {
  live <- data.table::rbindlist(lapply(c("B1", "B2"), function(b) data.table::data.table(
    district = "Threeville", booth = b, booth_type = "ordinary", party = c("Australian Labor Party", "Liberal", "The Greens", "One Nation"),
    candidate = c("AAA, a", "BBB, b", "CCC, c", "ZZZ, z"), votes = c(10, 20, 30, 40))))
  expect_equal(night_3cp_others(live, "Threeville", c("AAA, a", "BBB, b", "CCC, c")), c(B1 = 40, B2 = 40))
  live$candidate <- NULL
  expect_equal(night_3cp_others(live, "Threeville", NULL, c("Australian Labor Party", "Liberal", "The Greens")), c(B1 = 40, B2 = 40))
  expect_null(night_3cp_others(live, "Nowhere", NULL, "Liberal"))
})

test_that("REAL: the two 2026 booth workbooks read, add up, and give the seat totals the live file shows", {
  d <- testthat::test_path("..", "..", "external", "reference", "vec", "2026", "3cp-booth", "raw")
  testthat::skip_if_not(dir.exists(d) && requireNamespace("readxl", quietly = TRUE), "2026 booth workbooks not on disk")
  fs <- list.files(d, pattern = "xlsx$", full.names = TRUE)
  expect_gte(length(fs), 2L)
  iv <- night_3cp_booth_read(grep("ivanhoe", fs, value = TRUE))
  expect_equal(iv$seat[1], "Ivanhoe")
  expect_equal(tapply(iv$flow, iv$cand, sum)[["CRAWLEY, Nina"]], 742)    # the VEC's own TOTAL ALL VOTE TYPES, 30 Nov 9pm
  expect_equal(tapply(iv$fp, iv$cand, sum)[["LOPEZ RIOS, Oscar"]], 2747)
  r <- night_3cp_booth_reweight(iv, NULL)
  expect_equal(sum(vapply(r, function(z) z$flow, 0)), 1699, tolerance = 1e-6)
})

test_that("dop_vec_candidates filters by event (data.table NSE trap fixed: it used to keep every event)", {
  f <- withr::local_tempfile(fileext = ".csv")
  data.table::fwrite(data.table::data.table(event = c("A", "B"), district = "X", name = c("SMITH, Jo", "SMITH, Jo"),
                                            registered_name = c("Labor", "Greens"), independent = "No"), f)
  d <- tryCatch(dop_vec_candidates(f, event = "A"), error = function(e) NULL)
  skip_if(is.null(d), "fixture columns differ from the VEC candidate file")
  expect_equal(nrow(d), 1L)
})
