# Lane E (docs/plans/prereg-night-booth-history-2026-12-01.md): booth history in the night projection.

mk <- function(alp, n = 1000, booths = paste0("B", seq_along(alp)), district = "Seat") {
  data.table::rbindlist(lapply(seq_along(alp), function(i) data.table::data.table(
    district = district, booth = booths[i], booth_type = "ordinary", candidate = c("A, Al", "L, Lu"),
    party = c("Australian Labor Party", "Liberal National Party"), votes = round(n * c(alp[i], 1 - alp[i])))))
}
rho_flat <- function(r1 = -0.3, a1 = -0.3, a2 = -0.1)
  data.frame(cls = c("ALP", "LNP"), lag1 = r1, l2_e1 = a1, l2_e2 = a2, stringsAsFactors = FALSE)

# A planted booth effect: B1, B2 swung 10 points to Labor more than their seat last time, B3, B4 10 points less, and
# tonight each reverts by rho = -0.3 of that (Labor +2 seat-wide). B1, B2 report first.
hist2 <- mk(c(0.3, 0.3, 0.5, 0.5))   # two elections ago
ref   <- mk(c(0.4, 0.4, 0.4, 0.4))   # the reference election: residuals +0.1, +0.1, -0.1, -0.1
live  <- mk(0.4 + 0.02 - 0.3 * c(0.1, 0.1, -0.1, -0.1))   # 0.39, 0.39, 0.45, 0.45: final Labor 42.0%

test_that("night_booth_history recovers the planted residuals as h = rho e", {
  bh <- night_booth_history(ref, list(hist2), rho_flat())
  alp <- bh[bh$cls == "ALP"][order(unit)]
  expect_equal(alp$h, -0.3 * c(0.1, 0.1, -0.1, -0.1), tolerance = 1e-9)
  expect_equal(bh[bh$cls == "LNP"][order(unit)]$h, 0.3 * c(0.1, 0.1, -0.1, -0.1), tolerance = 1e-9)
  expect_equal(unname(attr(bh, "coverage")[["one"]]), 1)
  expect_equal(unname(attr(bh, "coverage")[["two"]]), 0)
})

shares <- matrix(c(40, 60), 1, dimnames = list("Seat", c("ALP", "LNP")))
psd <- matrix(5, 1, 2, dimnames = dimnames(shares))
rep <- data.table::data.table(district = "Seat", unit = c("B1", "B2"))
proj_of <- function(nu) { p <- nu$proj_detail; stats::setNames(p$proj, p$cls) }

test_that("with the history the planted effect is projected exactly; without it the first booths' reversion leaks in", {
  base <- night_booth_update(shares, psd, 1, live, ref, reported = rep, keep_proj = TRUE)
  bh <- night_booth_history(ref, list(hist2), rho_flat())
  arm <- night_booth_update(shares, psd, 1, live, ref, reported = rep, keep_proj = TRUE, booth_hist = bh)
  expect_equal(unname(proj_of(base)["ALP"]), 39, tolerance = 1e-6)   # uniform swing of the counted booths (-1)
  expect_equal(unname(proj_of(arm)["ALP"]), 42, tolerance = 1e-6)    # the true final
  expect_equal(arm$booth_hist_units, 4L)
})

test_that("no history reproduces today's projection exactly", {
  base <- night_booth_update(shares, psd, 1, live, ref, reported = rep, keep_proj = TRUE)
  expect_null(night_booth_history(ref, list()))
  off <- night_booth_update(shares, psd, 1, live, ref, reported = rep, keep_proj = TRUE, booth_hist = NULL)
  expect_identical(off, base)
  zero <- night_booth_history(ref, list(hist2), rho_flat(0, 0, 0))   # history present, every h = 0
  z <- night_booth_update(shares, psd, 1, live, ref, reported = rep, keep_proj = TRUE, booth_hist = zero)
  expect_identical(z$shares, base$shares); expect_identical(z$sd, base$sd); expect_identical(z$proj_detail, base$proj_detail)
  # a reference with no matching history booth (renamed) gives no h at all, so the same projection
  far <- mk(c(0.3, 0.3, 0.5, 0.5), booths = paste0("X", 1:4), district = "Elsewhere")
  bh_far <- night_booth_history(ref, list(far), rho_flat())
  expect_equal(nrow(bh_far), 0L)
  f <- night_booth_update(shares, psd, 1, live, ref, reported = rep, keep_proj = TRUE, booth_hist = bh_far)
  expect_identical(f$shares, base$shares)
})

test_that("two earlier swings use the lag-2 slopes", {
  hist3 <- mk(c(0.25, 0.35, 0.45, 0.55))   # hist2 - hist3: +0.05, -0.05, +0.05, -0.05 around a zero seat swing
  bh <- night_booth_history(ref, list(hist2, hist3), rho_flat(-0.3, -0.4, -0.2))
  alp <- bh[bh$cls == "ALP"][order(unit)]
  expect_equal(alp$h, -0.4 * c(0.1, 0.1, -0.1, -0.1) - 0.2 * c(0.05, -0.05, 0.05, -0.05), tolerance = 1e-9)
  expect_equal(unname(attr(bh, "coverage")[["two"]]), 1)
})

test_that("bad slopes are refused", {
  expect_error(night_booth_history(ref, list(hist2), data.frame(cls = "ALP", lag1 = NA, l2_e1 = 0, l2_e2 = 0)), "NBH1!")
})

test_that("the live switch: off by default, built once from NIGHT_BOOTH_HISTORY_FILES, a bad file or value runs without it", {
  f <- tempfile(fileext = ".csv"); data.table::fwrite(hist2, f)
  old <- Sys.getenv(c("NIGHT_BOOTH_HISTORY", "NIGHT_BOOTH_HISTORY_FILES"), unset = NA)
  on.exit({ for (k in names(old)) if (is.na(old[[k]])) Sys.unsetenv(k) else do.call(Sys.setenv, stats::setNames(list(old[[k]]), k)) }, add = TRUE)
  Sys.unsetenv("NIGHT_BOOTH_HISTORY"); cache <- new.env(); cache$ref <- ref
  expect_null(.night_booth_hist_cfg(cache))
  Sys.setenv(NIGHT_BOOTH_HISTORY = "1", NIGHT_BOOTH_HISTORY_FILES = f)
  expect_message(bh <- .night_booth_hist_cfg(cache), "NBH3")
  expect_equal(bh[bh$cls == "ALP"][order(unit)]$h, .NIGHT_BOOTH_RHO$lag1[.NIGHT_BOOTH_RHO$cls == "ALP"] * c(0.1, 0.1, -0.1, -0.1), tolerance = 1e-9)
  expect_identical(.night_booth_hist_cfg(cache), bh)   # cached: no second build
  Sys.setenv(NIGHT_BOOTH_HISTORY_FILES = paste0(f, ".missing")); c2 <- new.env(); c2$ref <- ref
  expect_message(expect_null(.night_booth_hist_cfg(c2)), "NBH4!")
  Sys.setenv(NIGHT_BOOTH_HISTORY = "yes"); c3 <- new.env(); c3$ref <- ref
  expect_message(expect_null(.night_booth_hist_cfg(c3)), "NBH2!")
})

test_that("H3: a planted vote-type gap reverts by rho_type; without rho_type the type blocks are untouched", {
  addtype <- function(X, alp_early) rbind(X, data.table::data.table(district = "Seat", booth = "early", booth_type = "early",
    candidate = c("A, Al", "L, Lu"), party = c("Australian Labor Party", "Liberal National Party"), votes = round(1000 * c(alp_early, 1 - alp_early))))
  # a second seat so the centring over districts has something to centre on: its early block swings like its booths
  other <- function(alp_b, alp_e) { o <- mk(alp_b, district = "Other", booths = c("O1", "O2")); o2 <- addtype(o, alp_e); o2[o2$booth == "early", district := "Other"]; o2 }
  h2 <- rbind(addtype(hist2, 0.40), other(c(0.5, 0.5), 0.50))
  rf <- rbind(addtype(ref, 0.50), other(c(0.5, 0.5), 0.50))   # Seat early swung +10 against an ordinary swing of 0; Other 0 and 0
  bh0 <- night_booth_history(rf, list(h2), rho_flat())
  expect_false(any(bh0$unit == "early"))
  bh <- night_booth_history(rf, list(h2), rho_flat(), rho_type = c(early = -0.3))
  e <- bh[bh$unit == "early" & bh$district == "Seat" & bh$cls == "ALP"]
  # centred over the two seats' early blocks, weighted by their votes (1000 each): Seat +0.05, Other -0.05
  expect_equal(e$h, -0.3 * 0.05, tolerance = 1e-9)
  lv <- addtype(live, 0.5); rp <- data.table::data.table(district = "Seat", unit = c("B1", "B2"))
  pr0 <- night_booth_update(shares, psd, 1, lv, rf, reported = rp, keep_proj = TRUE, booth_hist = bh0)$proj_detail
  pr3 <- night_booth_update(shares, psd, 1, lv, rf, reported = rp, keep_proj = TRUE, booth_hist = bh)$proj_detail
  expect_false(isTRUE(all.equal(pr0$proj, pr3$proj)))   # the early block moved
})

test_that("the live switch can run H3 without H1 (NIGHT_BOOTH_HISTORY_BOOTHS=0)", {
  f <- tempfile(fileext = ".csv"); data.table::fwrite(hist2, f)
  old <- Sys.getenv(c("NIGHT_BOOTH_HISTORY", "NIGHT_BOOTH_HISTORY_FILES", "NIGHT_BOOTH_HISTORY_BOOTHS"), unset = NA)
  on.exit({ for (k in names(old)) if (is.na(old[[k]])) Sys.unsetenv(k) else do.call(Sys.setenv, stats::setNames(list(old[[k]]), k)) }, add = TRUE)
  Sys.setenv(NIGHT_BOOTH_HISTORY = "1", NIGHT_BOOTH_HISTORY_FILES = f, NIGHT_BOOTH_HISTORY_BOOTHS = "0")
  cache <- new.env(); cache$ref <- ref
  bh <- suppressMessages(.night_booth_hist_cfg(cache))
  expect_true(all(bh$h == 0))
})

test_that("H3 default: on for an election after 28 Nov 2026 with history tables found by election; off for vic2026; missing tables warn and leave the night unchanged", {
  d <- tempfile("nh"); dir.create(d)
  for (e in c("nsw2015", "nsw2019", "nsw2023")) data.table::fwrite(hist2, file.path(d, paste0(e, ".csv.gz")), compress = "gzip")
  old <- Sys.getenv(c("NIGHT_BOOTH_HISTORY", "NIGHT_BOOTH_HISTORY_TYPES", "NIGHT_BOOTH_HISTORY_FILES", "NIGHT_HISTORY_DIR"), unset = NA)
  on.exit({ for (k in names(old)) if (is.na(old[[k]])) Sys.unsetenv(k) else do.call(Sys.setenv, stats::setNames(list(old[[k]]), k)) }, add = TRUE)
  Sys.unsetenv(c("NIGHT_BOOTH_HISTORY", "NIGHT_BOOTH_HISTORY_TYPES", "NIGHT_BOOTH_HISTORY_FILES")); Sys.setenv(NIGHT_HISTORY_DIR = d)
  # by election: nsw2027's reference is nsw2023 (skipped); history nsw2019 then nsw2015
  expect_equal(basename(.night_history_files("nsw2027")), c("nsw2019.csv.gz", "nsw2015.csv.gz"))
  expect_true(.night_h3_default("nsw2027")); expect_false(.night_h3_default("vic2026")); expect_false(.night_h3_default("vic2022"))
  expect_true(.night_h3_default("qld2028"))   # no polling day recorded: the label's year decides
  # the current Victorian count: off, silently, whatever tables exist
  cv <- new.env(); cv$ref <- ref; cv$st <- list(pair = "vic2026")
  expect_silent(expect_null(.night_booth_hist_cfg(cv)))
  # a future election with tables: on, booths' h zero (H1 off), vote-type rows built
  ref2 <- rbind(ref, data.table::data.table(district = "Seat", booth = "early", booth_type = "early", candidate = c("A, Al", "L, Lu"),
                                            party = c("Australian Labor Party", "Liberal National Party"), votes = c(500, 500)))
  cn <- new.env(); cn$ref <- ref2; cn$st <- list(pair = "nsw2027")
  expect_message(bh <- .night_booth_hist_cfg(cn), "vote-type history ON, booth history off")
  expect_true(all(bh$h[bh$unit != "early"] == 0))
  # NIGHT_BOOTH_HISTORY_TYPES=0 turns it off
  Sys.setenv(NIGHT_BOOTH_HISTORY_TYPES = "0"); c0 <- new.env(); c0$ref <- ref2; c0$st <- list(pair = "nsw2027")
  expect_null(.night_booth_hist_cfg(c0)); Sys.unsetenv("NIGHT_BOOTH_HISTORY_TYPES")
  # a future election with no tables: NBH4! and NULL, so night_booth_update() runs exactly as today
  cm <- new.env(); cm$ref <- ref; cm$st <- list(pair = "wa2029")
  expect_message(m <- .night_booth_hist_cfg(cm), "NBH4!"); expect_null(m)
  base <- night_booth_update(shares, psd, 1, live, ref, reported = rep, keep_proj = TRUE)
  expect_identical(night_booth_update(shares, psd, 1, live, ref, reported = rep, keep_proj = TRUE, booth_hist = m), base)
})

test_that("NIGHT_BOOTH_HISTORY=shrunk scales the booth slopes by .NIGHT_BOOTH_SHRINK", {
  f <- tempfile(fileext = ".csv"); data.table::fwrite(hist2, f)
  old <- Sys.getenv(c("NIGHT_BOOTH_HISTORY", "NIGHT_BOOTH_HISTORY_FILES", "NIGHT_BOOTH_HISTORY_TYPES"), unset = NA)
  on.exit({ for (k in names(old)) if (is.na(old[[k]])) Sys.unsetenv(k) else do.call(Sys.setenv, stats::setNames(list(old[[k]]), k)) }, add = TRUE)
  Sys.setenv(NIGHT_BOOTH_HISTORY = "shrunk", NIGHT_BOOTH_HISTORY_FILES = f, NIGHT_BOOTH_HISTORY_TYPES = "0")
  cache <- new.env(); cache$ref <- ref
  bh <- suppressMessages(.night_booth_hist_cfg(cache))
  expect_equal(bh[bh$cls == "ALP"][order(unit)]$h,
               .NIGHT_BOOTH_SHRINK * .NIGHT_BOOTH_RHO$lag1[.NIGHT_BOOTH_RHO$cls == "ALP"] * c(0.1, 0.1, -0.1, -0.1), tolerance = 1e-9)
})
