# How-to-vote card selects the Liberal-excluded ALP:GRN flow row -- docs/plans/prereg-htv-flow-2026-09-18.md
fm <- list(conditional = list("LNP|ALP+GRN"     = c(ALP = 60, GRN = 40),
                              "LNP|ALP+GRN+IND" = c(ALP = 50, GRN = 30, IND = 20),
                              "LNP|ALP+IND"     = c(ALP = 70, IND = 30),
                              "GRN|ALP+LNP"     = c(ALP = 80, LNP = 20)))
tab <- data.frame(election = c("vic2022", "vic2022"), seat = c("ALL", "Kew"),
                  greens_above_labor = c(TRUE, FALSE), source = "test")
rows <- list(greens_above = 35, labor_above = 62)

test_that("only Liberal-excluded rows with both ALP and GRN alive change, other survivors untouched", {
  r <- htv_flow_override(NULL, fm, "vic2022", c("Footscray", "Kew"), table = tab, rows = rows)
  expect_equal(unname(r$Footscray[["LNP|ALP+GRN"]]), c(35, 65))
  expect_equal(unname(r$Footscray[["LNP|ALP+GRN+IND"]]), c(80 * 0.35, 80 * 0.65, 20))
  expect_equal(r$Footscray[["LNP|ALP+IND"]], fm$conditional[["LNP|ALP+IND"]])
  expect_equal(r$Footscray[["GRN|ALP+LNP"]], fm$conditional[["GRN|ALP+LNP"]])
  # a seat-level entry overrides the ALL entry
  expect_equal(unname(r$Kew[["LNP|ALP+GRN"]]), c(62, 38))
  expect_equal(attr(r, "htv")$applied, 2L)
})

test_that("no entry for the election leaves the override untouched, and an existing per-seat list is edited in place", {
  ov <- list(Footscray = list("LNP|ALP+GRN" = c(ALP = 55, GRN = 45)))
  attr(ov, "sd") <- "keep-me"
  expect_identical(htv_flow_override(ov, fm, "nsw2023", "Footscray", table = tab, rows = rows), ov)
  r <- htv_flow_override(ov, fm, "vic2022", "Footscray", table = tab, rows = rows)
  expect_equal(unname(r$Footscray[["LNP|ALP+GRN"]]), c(35, 65))
  expect_equal(attr(r, "sd"), "keep-me")
})

test_that("fit_htv_flow_rows leaves the target out and labels by the observed split", {
  withr::local_envvar(AUSPOL_HTV_LABELS = "outcome")   # the result-labelled path; hybrid (published) is in test-htv-researched.R
  d <- tempfile(); dir.create(d)
  tx <- data.table::data.table(
    election = c(rep("a2018", 4), rep("b2022", 4), rep("c2024", 4)),
    seat = rep(c("S1", "S1", "S2", "S2"), 3), round = 3L,
    from = "LNP", to = rep(c("ALP", "GRN"), 6),
    votes = c(60, 40, 60, 40,  30, 70, 30, 70,  70, 30, 70, 30))
  data.table::fwrite(tx, file.path(d, "x-transfers.csv"))
  f <- fit_htv_flow_rows("c2024", dir = d, min_seats = 2L)
  expect_equal(f$greens_above, 30); expect_equal(f$labor_above, 60)   # c2024's own 70% excluded
  g <- fit_htv_flow_rows("zzz", dir = d, min_seats = 2L)
  expect_equal(g$labor_above, 65)                                       # both labor-above elections, seat-weighted
})

test_that("AUSPOL_HTV_RECENCY_HL weights recent elections (prereg-htv-recency-2026-10-31)", {
  withr::local_envvar(AUSPOL_HTV_LABELS = "outcome")
  d <- tempfile(); dir.create(d)
  tx <- data.table::data.table(
    election = c(rep("a2018", 4), rep("c2024", 4)), seat = rep(c("S1", "S1", "S2", "S2"), 2), round = 3L,
    from = "LNP", to = rep(c("ALP", "GRN"), 4), votes = c(60, 40, 60, 40,  70, 30, 70, 30))
  data.table::fwrite(tx, file.path(d, "x-transfers.csv"))
  withr::local_envvar(AUSPOL_HTV_RECENCY_HL = "0")
  expect_equal(fit_htv_flow_rows("x2030", dir = d)$labor_above, 65)          # plain mean
  withr::local_envvar(AUSPOL_HTV_RECENCY_HL = "6")
  expect_equal(fit_htv_flow_rows("x2030", dir = d)$labor_above, (60 * 0.25 + 70 * 0.5) / 0.75)   # ages 12 and 6
  withr::local_envvar(AUSPOL_HTV_RECENCY_HL = "-1")
  expect_error(fit_htv_flow_rows("x2030", dir = d), "HTV11")
})

test_that("htv_card_p applies only when the card is not in the table", {
  tab <- data.table::data.table(election = "vic2022", seat = "ALL", greens_above_labor = TRUE)
  withr::local_envvar(AUSPOL_HTV_CARD_P = "off")                               # "" unsets on Windows, reading the default
  expect_true(is.na(htv_card_p("vic2026", table = tab)))
  withr::local_envvar(AUSPOL_HTV_CARD_P = NA)                                  # unset: the published default applies
  expect_equal(htv_card_p("vic2026", table = tab), 0.67)
  withr::local_envvar(AUSPOL_HTV_CARD_P = "vic=0.67")
  expect_equal(htv_card_p("vic2026", table = tab), 0.67)
  expect_true(is.na(htv_card_p("vic2022", table = tab)))                       # known card: no mixing
  expect_true(is.na(htv_card_p("nsw2027", table = tab)))                       # no NSW entry: Victoria's estimate never leaks
  withr::local_envvar(AUSPOL_HTV_CARD_P = "vic=0.67, nsw=0.8")
  expect_equal(htv_card_p("nsw2027", table = tab), 0.8)
  withr::local_envvar(AUSPOL_HTV_CARD_P = "0.67")
  expect_error(htv_card_p("vic2026", table = tab), "HTV10")                    # a bare number is refused
  withr::local_envvar(AUSPOL_HTV_CARD_P = "vic=1.5")
  expect_error(htv_card_p("vic2026", table = tab), "HTV10")
  withr::local_envvar(AUSPOL_HTV_CARD_P = "vic=0.5,VIC=0.6")
  expect_error(htv_card_p("vic2026", table = tab), "twice")                    # a duplicated region is refused, not first-wins
})

test_that("htv_mix_sims takes the first p*n draws from the Labor-above run and weights win_prob alike", {
  mk <- function(w) list(totals = cbind(ALP = rep(w, 4L), GRN = rep(1L - w, 4L)),
                         tcp_winner = matrix(if (w == 1L) "ALP" else "GRN", 4, 1, dimnames = list(NULL, "S")),
                         tcp_runnerup = matrix(if (w == 1L) "GRN" else "ALP", 4, 1, dimnames = list(NULL, "S")),
                         tcp_share = matrix(0.55, 4, 1, dimnames = list(NULL, "S")),
                         win_prob = data.frame(seat = "S", party = if (w == 1L) "ALP" else "GRN", prob = 1))
  m <- htv_mix_sims(mk(1L), mk(0L), 0.75)
  expect_equal(unname(m$totals[, "ALP"]), c(1L, 1L, 1L, 0L))
  expect_equal(unname(m$tcp_winner[, "S"]), c("ALP", "ALP", "ALP", "GRN"))
  expect_equal(sort(m$win_prob$prob), c(0.25, 0.75))
  expect_equal(attr(m, "htv_card")$n_labor_above, 3L)
  b <- mk(0L); b$totals <- b$totals[1:3, ]
  expect_error(htv_mix_sims(mk(1L), b, 0.5), "HTV12")
})

test_that("the shipped coalition-split bundle is the only source when present (1 Nov: runner read a partial set)", {
  withr::local_envvar(AUSPOL_HTV_LABELS = "outcome")
  d <- tempfile(); dir.create(d)
  mk <- function(el, a, g) data.table::data.table(election = el, seat = c("S1", "S1", "S2", "S2"), round = 3L,
                                                  from = "LNP", to = c("ALP", "GRN", "ALP", "GRN"), votes = c(a, g, a, g))
  full <- rbind(mk("a2018", 60, 40), mk("b2022", 30, 70))
  # a partial set on disk: only a2018's file, which would put b2022's greens-above split out of the fit
  data.table::fwrite(full[full$election == "a2018"], file.path(d, "x-transfers.csv"))
  expect_true(is.na(fit_htv_flow_rows("zzz", dir = d)$greens_above))
  # the bundle carries every LNP row (and non-ALP/GRN rows the card fit must ignore)
  extra <- data.table::data.table(election = "b2022", seat = "S1", round = 3L, from = "LNP", to = "ONP", votes = 999)
  data.table::fwrite(rbind(full, extra), file.path(d, "coalition-split-events.csv"))
  f <- fit_htv_flow_rows("zzz", dir = d)
  expect_equal(f$greens_above, 30); expect_equal(f$labor_above, 60)
  # the diagnostic exclusion still reads the files (it names files, which the bundle cannot honour)
  withr::with_envvar(c(AUSPOL_HTV_EXCLUDE = "nothing.csv"), expect_true(is.na(fit_htv_flow_rows("zzz", dir = d)$greens_above)))
})

test_that("htv_jur_adjust pulls a label toward the target state's own cells, shrunk, and only there", {
  cells <- data.table::data.table(
    election = c("vic2010", "vic2014", "sa2018", "sa2022", "wa2013", "wa2017", "vic2006", "wa2021"),
    label = c(rep("labor_above", 6), "greens_above", "greens_above"),
    alp_share = c(68, 67, 58, 59, 50, 52, 29, 43), w = 1)
  by_lab <- cells[, list(m = mean(alp_share)), by = label]
  a <- suppressMessages(capture.output(r <- htv_jur_adjust(cells, by_lab, "vic2026")))
  la <- r$adj[r$label == "labor_above"]
  expect_gt(la, 0)                                                  # Victoria sits above the label mean ...
  expect_lt(la, 67.5 - by_lab[label == "labor_above", m])           # ... and is shrunk, not taken whole
  expect_null(suppressMessages({ capture.output(z <- htv_jur_adjust(cells, by_lab, "nsw2027")); z }))  # no nsw cells
  # equal states: no between-state variance, so no adjustment
  flat <- data.table::copy(cells)[, alp_share := ifelse(label == "labor_above", 60, 36)]
  capture.output(r0 <- htv_jur_adjust(flat, flat[, list(m = mean(alp_share)), by = label], "vic2026"))
  expect_true(all(r0$adj == 0))
  withr::with_envvar(c(AUSPOL_HTV_JUR_SHRINK = "2"), expect_error(htv_jur_shrink_on(), "HTV15!"))
})

test_that("AUSPOL_HTV_FINAL3: the exact LNP|ALP+GRN key takes the final-three share, wider keys keep theirs", {
  r0 <- htv_flow_override(NULL, fm, "vic2022", c("Footscray", "Kew"), table = tab, rows = rows)
  r1 <- htv_flow_override(NULL, fm, "vic2022", c("Footscray", "Kew"), table = tab,
                          rows = c(rows, list(final3 = list(greens_above = 30, labor_above = 70, open = NA_real_))))
  expect_equal(unname(r1$Footscray[["LNP|ALP+GRN"]]), c(30, 70))
  expect_equal(unname(r1$Kew[["LNP|ALP+GRN"]]), c(70, 30))
  expect_equal(r1$Footscray[["LNP|ALP+GRN+IND"]], r0$Footscray[["LNP|ALP+GRN+IND"]])
  # no final-three share for a label: the all-exclusion share stands
  r2 <- htv_flow_override(NULL, fm, "vic2022", "Kew", table = tab,
                          rows = c(rows, list(final3 = list(greens_above = 30, labor_above = NA_real_, open = NA_real_))))
  expect_equal(unname(r2$Kew[["LNP|ALP+GRN"]]), c(62, 38))
  withr::with_envvar(c(AUSPOL_HTV_FINAL3 = "2"), expect_error(htv_final3_on(), "HTV16!"))
})

test_that("htv_seat_splits_final3 keeps only Liberal rounds that went to Labor and the Greens alone", {
  d <- tempfile(); dir.create(d)
  tx <- data.table::data.table(election = "a2018", seat = c("S1", "S1", "S1", "S1", "S1"), round = c(2L, 2L, 2L, 4L, 4L),
                               from = "LNP", to = c("ALP", "GRN", "IND", "ALP", "GRN"), votes = c(10, 10, 30, 70, 30))
  data.table::fwrite(tx, file.path(d, "x-transfers.csv"))
  tx2 <- data.table::data.table(election = "b2022", seat = c("S2", "S2"), round = c(4L, 4L),
                                from = "LNP", to = c("ALP", "GRN"), votes = c(40, 60))
  data.table::fwrite(tx2, file.path(d, "y-transfers.csv"))
  s <- htv_seat_splits_final3(d)
  expect_equal(nrow(s), 2L)
  expect_equal(s[election == "a2018", alp], 70); expect_equal(s[election == "a2018", tot], 100)
  withr::with_envvar(c(AUSPOL_HTV_EXCLUDE = "y-transfers.csv"), {
    s_ex <- htv_seat_splits_final3(d)
    expect_equal(nrow(s_ex), 1L)
    expect_identical(s_ex$election, "a2018")
  })
})
