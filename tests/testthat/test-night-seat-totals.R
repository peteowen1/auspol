# Seat-level two-candidate totals for night_tcp_obs() (R/night_update.R; election night 28 Nov 2026 and the review of
# 29 Nov). Synthetic inputs only: one seat, three booths of 1,000 first preferences, the commission counting IND v LNP.

st_fp <- function() data.table::rbindlist(lapply(c("B1", "B2", "B3"), function(b) data.table::data.table(
  district = "Mildura", booth = b, booth_type = "ordinary",
  party = c("Independent", "National Party", "Australian Labor Party"), candidate = c("CUPPER", "BENHAM", "ZIG"), votes = c(400, 400, 200))))
st_tcp <- function() data.table::rbindlist(lapply(c("B1", "B2", "B3"), function(b) data.table::data.table(
  district = "Mildura", booth = b, vote_type = "ordinary", party_raw = c("Independent", "National Party"), votes = c(480, 520))))
st_post <- matrix(c(20, 40, 0, 40), 1, dimnames = list("Mildura", c("ALP", "LNP", "GRN", "IND")))
st_u <- list(Mildura = c("B1", "B2", "B3"))
st_reset <- function() { e <- auspol:::.night_tcp_seat_cache; rm(list = ls(e, all.names = TRUE), envir = e) }
st_write <- function(f, seats, built = Sys.time(), failed = character()) {
  jsonlite::write_json(list(built_at = format(built, "%Y-%m-%dT%H:%M:%S+1100", tz = "Australia/Sydney"), seats = seats, failed = as.list(failed)), f, auto_unbox = TRUE)
  Sys.setFileTime(f, Sys.time() + stats::runif(1, 1, 50))   # a new timestamp each write, so the cache re-reads
}
st_pair <- function(a = "IND", b = "LNP", va = 1300, vb = 1700) list(list(party_class = a, votes = va), list(party_class = b, votes = vb))

test_that("fresh seat totals for the model's pair are used, and a read that is not used says which seat and why", {
  f <- withr::local_tempfile(fileext = ".json"); withr::local_envvar(NIGHT_TCP_SEAT_TOTALS = f); st_reset()
  st_write(f, list(Mildura = st_pair()))
  # the booth pages hold only two of the three booths (2,000 votes): the totals hold more, so they are used
  tcp2 <- st_tcp(); tcp2[tcp2$booth == "B3", votes := 0]
  o <- night_tcp_obs(tcp2, st_fp(), st_u, st_post)
  expect_equal(o$votes, 3000); expect_equal(o$raw_share_a[o$a == "IND"], 1300 / 3000)   # the totals, not the booths' 48%
  # 30 Nov: when the booth pages hold as many votes as the totals, the booth count (matched to its own units) is kept
  expect_message(o1 <- night_tcp_obs(st_tcp(), st_fp(), st_u, st_post), "NTS2!.*not 5% more than the booth-level")
  expect_equal(o1$raw_share_a[o1$a == "IND"], 0.48)
  st_reset(); st_write(f, list(Mildura = st_pair(a = "ALP")))                               # the commission counts another pair
  expect_message(o2 <- night_tcp_obs(st_tcp(), st_fp(), st_u, st_post), "NTS2!.*Mildura.*pair ALP v LNP.*booth-level count kept")
  expect_equal(o2$raw_share_a[o2$a == "IND"], 0.48)                                          # and the booth-level count stands
  st_reset(); st_write(f, list(Mildura = st_pair(va = 300, vb = 400)))
  expect_message(night_tcp_obs(st_tcp(), st_fp(), st_u, st_post), "NTS2!.*700 votes, under 1,000")
  st_reset(); st_write(f, list(Mildura = st_pair(va = 2000, vb = 2000)))                     # more votes than the counted first preferences
  expect_message(night_tcp_obs(st_tcp(), st_fp(), st_u, st_post), "NTS2!.*newer than this snapshot")
  withr::local_envvar(NIGHT_TCP_SEAT_TOTALS = ""); st_reset()
  expect_no_message(night_tcp_obs(st_tcp(), st_fp(), st_u, st_post))                         # unset: nothing read, nothing said
})

test_that("a broken totals file keeps the last good read and says so; age is the totals' own, not the file's", {
  f <- withr::local_tempfile(fileext = ".json"); withr::local_envvar(NIGHT_TCP_SEAT_TOTALS = f, NIGHT_TCP_SEAT_MAX_AGE = "45"); st_reset()
  tot <- auspol:::.night_tcp_seat_totals
  st_write(f, list(Mildura = st_pair()), built = Sys.time() - 30 * 60)                       # fetched 30 minutes ago
  expect_equal(tot()$mildura$votes, 3000)
  writeLines("{\"built_at\": \"20", f); Sys.setFileTime(f, Sys.time() + 100)                 # half a file, brand-new timestamp
  expect_message(v <- tot(), "NTS3!.*could not be read.*keeping the last good read")
  expect_equal(v$mildura$votes, 3000)
  expect_no_message(tot())                                                                   # said once per broken write
  assign("built", Sys.time() - 50 * 60, envir = auspol:::.night_tcp_seat_cache)              # 20 minutes on: the totals are 50 old
  expect_message(v2 <- tot(), "NTS1!.*50 minutes old"); expect_null(v2)                      # the fresh broken file does not hide it
  expect_no_message(expect_null(tot()))                                                      # said once per stale spell
  st_reset(); writeLines("not json", f)
  expect_message(expect_null(tot()), "NTS3!.*no seat-level totals")                          # broken from the first read
  st_reset(); unlink(f)
  expect_message(expect_null(tot()), "NTS3!.*does not exist"); expect_no_message(expect_null(tot()))
})

test_that("unusable entries and failed district pages are reported when the totals are read", {
  f <- withr::local_tempfile(fileext = ".json"); withr::local_envvar(NIGHT_TCP_SEAT_TOTALS = f); st_reset()
  st_write(f, list(Mildura = st_pair(), Lowan = list(list(votes = 900), list(party_class = "LNP", votes = 1100)),   # no class on one side
                   Euroa = list(list(party_class = "LNP", votes = 5))), failed = c("Geelong", "Sydenham"))            # one candidate
  expect_message(v <- auspol:::.night_tcp_seat_totals(), "NTS4.*1 seat\\(s\\); 2 entry\\(ies\\) unusable \\(Lowan, Euroa\\); 2 district page\\(s\\) failed at the source and dropped \\(Geelong, Sydenham\\); 0 carried")
  expect_identical(names(v), "mildura")
  st_reset()
})
