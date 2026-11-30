# A unit only partly in the two-candidate count is read as a sample of that unit (30 Nov 2026, Narre Warren South:
# postal 1,376 two-candidate votes of 3,049 postal first preferences after the VEC's re-count). Synthetic inputs only.

tp_fp <- function() data.table::rbindlist(lapply(c("B1", "B2", "postal"), function(u) data.table::data.table(
  district = "Narre", booth = if (u == "postal") "" else u, booth_type = if (u == "postal") "postal" else "ordinary",
  party = c("Liberal", "Australian Labor Party", "Pauline Hanson's One Nation"), candidate = c("L", "A", "O"), votes = c(40, 35, 25))))
tp_tcp <- function(postal_votes = c(24, 16)) data.table::rbindlist(list(
  data.table::data.table(district = "Narre", booth = c("B1", "B1", "B2", "B2"), vote_type = "ordinary",
                         party_raw = rep(c("Liberal", "Australian Labor Party"), 2), votes = c(60, 40, 60, 40)),
  data.table::data.table(district = "Narre", booth = "", vote_type = "postal",
                         party_raw = c("Liberal", "Australian Labor Party"), votes = postal_votes)))
tp_post <- matrix(c(35, 40, 0, 25), 1, dimnames = list("Narre", c("ALP", "LNP", "GRN", "ONP")))

test_that("a part-counted unit's two-candidate share is scaled to its first preferences", {
  withr::local_envvar(NIGHT_TCP_SEAT_TOTALS = "")
  u <- list(Narre = c("B1", "B2", "postal"))
  # every unit at Liberal 60%: postal holds 40 of its 100 votes in the count. Scaled: Liberal 180 of 300, first
  # preferences 120, others 75, flow (180 - 120) / 75 = 0.8. Unscaled it would read (144 - 120) / 75 = 0.32.
  o <- night_tcp_obs(tp_tcp(), tp_fp(), u, tp_post)
  expect_equal(o$a, "ALP"); expect_equal(o$b, "LNP")
  expect_equal(1 - o$flow, 0.8, tolerance = 1e-9)   # flow is to the first class alphabetically (ALP)
  # a fully counted postal unit gives the same answer: nothing changes for complete units
  o_full <- night_tcp_obs(tp_tcp(c(60, 40)), tp_fp(), u, tp_post)
  expect_equal(o_full$flow, o$flow, tolerance = 1e-9)
  expect_message(night_tcp_obs(tp_tcp(), tp_fp(), u, tp_post), "NTS5 Narre: 1 unit")
})
