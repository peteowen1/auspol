# Lane C (docs/plans/prereg-flow-polls-uh-2026-12-01.md): pure pieces only, inline fixtures, no anchor, no external/.

test_that("implied minor flow reads a respondent-allocated figure", {
  # minors 20 points, 12 of them to Labor -> 60%
  expect_equal(fpu_implied_minor_flow(52, 40, 40), 60)
  # undecided renormalised away: 36/36 with 10 undecided is 40/40
  expect_equal(fpu_implied_minor_flow(52, 36, 36, und = 10), 60)
  expect_true(is.na(fpu_implied_minor_flow(50, 50, 49.5)))
})

test_that("previous flow at the poll's mix weights by the poll's primaries and refuses an unknown class", {
  expect_equal(fpu_prev_at_mix(c(GRN = 10, ONP = 10), c(GRN = 80, ONP = 20, OTH = 50)), 50)
  expect_error(fpu_prev_at_mix(c(XYZ = 5), c(GRN = 80)), "FPU!")
})

test_that("shift rules move the pooled mean by d and clamp", {
  b <- c(GRN = 80, ONP = 30)
  expect_equal(fpu_apply_shift(b, 5), c(GRN = 85, ONP = 35))
  expect_equal(fpu_apply_shift(c(GRN = 98), 5), c(GRN = 99))
  l <- fpu_apply_shift(b, 5, "logit", w = c(1, 1))
  expect_equal(mean(l), mean(b) + 5, tolerance = 1e-4)
  expect_equal(fpu_apply_shift(b, NA), b)
})

test_that("cross-entropy is smallest at the actual value", {
  ce <- fpu_cross_entropy(30, c(20, 30, 40))
  expect_equal(which.min(ce), 2L)
  expect_true(is.finite(fpu_cross_entropy(0, 0)))   # clamped
})

test_that("sentence parser reads both measures, the leader, and ignores earlier values", {
  s1 <- "The Coalition has strengthened two points on both two-party preferred measures, now leading 54-46 on respondent-allocated preferences and 52-48 on preferences as they divided at the 2010 election."
  r <- fpu_parse_ra_sentence(s1)
  expect_equal(r$ra, 54); expect_equal(r$prev, 52); expect_equal(r$leader, "LNP")
  s2 <- "Labor’s lead on respondent-allocated preferences is unchanged at 54.5-45.5, while its lead on previous election preferences is in from 54-46 to 53-47."
  r <- fpu_parse_ra_sentence(s2)
  expect_equal(c(r$ra, r$prev), c(54.5, 53)); expect_equal(r$leader, "ALP")
  s3 <- "Polling conducted over the weekend had Labor’s two-party preferred lead steady at 51-49, according to both respondent-allocated and previous election preference measures."
  r <- fpu_parse_ra_sentence(s3)
  expect_equal(c(r$ra, r$prev), c(51, 51))
  # against One Nation pairs are dropped
  s4 <- "Labor is credited with two-party preferred leads on respondent-allocated preferences of 55.5-44.5 over One Nation (out from 53-47) and 56-44 over the Coalition (out from 52-48), and a lead of 55-45 over the Coalition on previous election preference flows (out from 52.5-47.5)."
  r <- fpu_parse_ra_sentence(s4)
  expect_equal(c(r$ra, r$prev), c(56, 55))
  expect_null(fpu_parse_ra_sentence("Labor leads 52-48 in a poll of 1000 respondents."))
  # the only respondent-allocated pair is against One Nation: not a Labor-v-Coalition reading
  s5 <- "Labor’s lead over One Nation on the respondent-allocated two-party measure is in from 55-45 to 53-47, while its lead over the Coalition on the previous election flows two-party measure is unchanged at 52-48."
  expect_null(fpu_parse_ra_sentence(s5))
  # an earlier poll's figure is not this poll's other measure
  s6 <- "Labor is credited with a 51-49 lead on respondent-allocated as well as previous election preferences, the former having been 50-50 in the previous poll."
  r <- fpu_parse_ra_sentence(s6)
  expect_true(is.null(r) || r$ra == r$prev)
  # seat polls are skipped
  expect_null(fpu_parse_ra_sentence("In Page, Labor challenger Janelle Saffin leads 52-48 on both respondent-allocated and previous election preferences."))
})

test_that("a sign-flipped sentence flips the leader (the parser is not reading a constant)", {
  s <- "The Coalition now leads 54.5-45.5 on respondent-allocated preferences and 51.5-48.5 on previous election preferences."
  f <- sub("The Coalition", "Labor", s)
  expect_equal(fpu_parse_ra_sentence(s)$leader, "LNP")
  expect_equal(fpu_parse_ra_sentence(f)$leader, "ALP")
})

test_that("Senate counts become class shares to Labor", {
  counts <- data.frame(
    first_name = c("The Greens", "The Greens", "The Greens", "Pauline Hanson's One Nation", "Pauline Hanson's One Nation"),
    order = c("ALP>COAL", "COAL>ALP", "none", "ALP>COAL", "COAL"),
    n = c(80, 20, 100, 25, 75))
  out <- fpu_senate_class_flows(counts, classify = function(x) ifelse(grepl("Green", x), "GRN", "ONP"))
  expect_equal(out[class == "GRN"]$to_alp, 80)
  expect_equal(out[class == "GRN"]$exhaust, 50)
  expect_equal(out[class == "ONP"]$to_alp, 25)
})

test_that("pair order reads which of two group sets each class ranks first", {
  groups <- data.frame(letter = c("A", "B", "C", "D"), name = c("Lib", "ON", "Grn", "Lab"))
  seqs <- data.frame(seq = c("C>A>B", "C>B>A", "C>D", "D>B>A"), n = c(30, 10, 60, 5))
  cl <- function(x) c(Lib = "LNP", ON = "ONP", Grn = "GRN", Lab = "ALP")[x]
  out <- fpu_pair_order(seqs, groups, a = "A", b = "B", classify = cl)
  expect_equal(out[class == "GRN"]$a_share, 75)   # 30 Lib-first v 10 ON-first; 60 rank neither
  expect_equal(out[class == "ALP"]$a_share, 0)
})

test_that("ecological ratio recovers a planted split and needs absent-candidate districts", {
  set.seed(1)
  n <- 40
  up_ONP <- runif(n, 2, 15)
  up_ALP <- runif(n, 25, 45); up_LNP <- runif(n, 25, 45)
  wide <- data.table::data.table(votes = 1000, up_ONP = up_ONP, lo_ONP = 0, up_ALP = up_ALP, up_LNP = up_LNP,
                                 lo_ALP = up_ALP + 0.3 * up_ONP, lo_LNP = up_LNP + 0.6 * up_ONP)
  r <- fpu_eco_ratio(wide, "ONP")
  expect_equal(r$to_alp, 100 / 3, tolerance = 1e-6)
  wide$lo_ONP <- 5
  expect_true(is.na(fpu_eco_ratio(wide, "ONP")$to_alp))
})

test_that("distribution transfers are credited to the excluded candidate's class", {
  dist <- data.frame(region = "R", count_no = 2, row_type = "BPs",
                     count_details = "Exclusion of SMITH, Jo, 100 ballot papers from count 1",
                     candidate = c("SMITH, Jo", "ALPGUY, A", "LIBGUY, B"), votes = c(-100, 30, 70))
  cc <- data.frame(region = "R", candidate = c("SMITH, Jo", "ALPGUY, A", "LIBGUY, B"), class = c("ONP", "ALP", "LNP"))
  out <- fpu_dop_class_flows(dist, cc)
  expect_equal(out$class, "ONP"); expect_equal(out$to_alp, 30)
})
