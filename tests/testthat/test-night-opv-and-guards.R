test_that("is_opv_election and nsw_exhaust_rates identify NSW elections cleanly", {
  expect_true(is_opv_election("nsw2027"))
  expect_true(is_opv_election("nsw2023"))
  expect_false(is_opv_election("vic2026"))
  expect_false(is_opv_election("fed2025"))
  expect_identical(nsw_exhaust_rates("vic2026", c("ALP", "LNP", "GRN")), 0)

  tf <- tempfile(fileext = ".csv")
  on.exit(unlink(tf), add = TRUE)
  data.table::fwrite(data.table::data.table(
    election = "nsw2023",
    cls = c("ALP", "LNP", "GRN", "IND", "ONP", "OTH", "OTH_RIGHT"),
    rate = c(43.2, 58.9, 32.1, 45.5, 56.9, 48.3, 52.1)
  ), tf)
  old_ex <- Sys.getenv("AUSPOL_NSW_EXHAUST", unset = NA)
  old_src <- Sys.getenv("AUSPOL_NSW_EXHAUST_SRC", unset = NA)
  old_maj <- Sys.getenv("AUSPOL_NSW_EXHAUST_MEAS_MAJORS", unset = NA)
  on.exit({
    if (is.na(old_ex)) Sys.unsetenv("AUSPOL_NSW_EXHAUST") else Sys.setenv(AUSPOL_NSW_EXHAUST = old_ex)
    if (is.na(old_src)) Sys.unsetenv("AUSPOL_NSW_EXHAUST_SRC") else Sys.setenv(AUSPOL_NSW_EXHAUST_SRC = old_src)
    if (is.na(old_maj)) Sys.unsetenv("AUSPOL_NSW_EXHAUST_MEAS_MAJORS") else Sys.setenv(AUSPOL_NSW_EXHAUST_MEAS_MAJORS = old_maj)
  }, add = TRUE)
  Sys.setenv(AUSPOL_NSW_EXHAUST = "1", AUSPOL_NSW_EXHAUST_SRC = "measured", AUSPOL_NSW_EXHAUST_MEAS_MAJORS = "0")
  ex <- nsw_exhaust_rates("nsw2027", c("ALP", "LNP", "GRN", "IND", "ONP", "OTH"), measured_path = tf)
  expect_equal(unname(ex["ALP"]), 0)
  expect_equal(unname(ex["LNP"]), 0)
  expect_equal(unname(ex["GRN"]), 32.1)
  expect_equal(unname(ex["ONP"]), 56.9)
  expect_false("OTH_RIGHT" %in% names(ex))
})

test_that("night_tcp_obs opv=TRUE recovers conditional flow and exhaustion without partial-count distortion", {
  # 4 booths in SeatA: ALP=350, LNP=350, OTH=300 (fv=1000 each).
  # Under OPV: 40% of OTH exhausts (120 votes), remaining 180 split 75% ALP (135) / 25% LNP (45).
  # So ta = 350 + 135 = 485, tb = 350 + 45 = 395, tv = 880 (< 0.95 * fv = 950!).
  booths <- paste0("B", 1:4)
  fp <- data.table::rbindlist(lapply(booths, function(b) {
    data.table::data.table(district = "SeatA", booth = b, booth_type = "ordinary",
                           party = c("Australian Labor Party", "Liberal", "The Greens"),
                           votes = c(350, 350, 300))
  }))
  tcp <- data.table::rbindlist(lapply(booths, function(b) {
    data.table::data.table(district = "SeatA", booth = b, vote_type = "ordinary",
                           party_raw = c("Australian Labor Party", "Liberal"),
                           votes = c(485, 395))
  }))
  post <- matrix(c(35, 35, 30), nrow = 1, dimnames = list("SeatA", c("ALP", "LNP", "GRN")))
  obs_opv <- night_tcp_obs(tcp, fp, list(SeatA = booths), post, opv = TRUE)
  expect_equal(nrow(obs_opv), 1L)
  expect_equal(obs_opv$exhaust[1], 0.40, tolerance = 1e-4)
  expect_equal(obs_opv$flow[1], 0.75, tolerance = 1e-4)
  expect_equal(obs_opv$booths[1], 4L)
  expect_equal(obs_opv$share_a[1], 485 / 880, tolerance = 1e-4)
})

test_that("night_tcp_obs emits exact counted-unit totals (A0) for partly-counted CPV units", {
  # Booth B1 fully counted (1000/1000), Postal partly counted (200 of 1000 FP).
  fp <- data.table::data.table(
    district = "SeatB",
    booth = c("B1", "B1", "B1", "Postal", "Postal", "Postal"),
    booth_type = c("ordinary", "ordinary", "ordinary", "postal", "postal", "postal"),
    party = rep(c("Australian Labor Party", "Liberal", "The Greens"), 2),
    votes = c(400, 400, 200, 300, 500, 200)
  )
  tcp <- data.table::data.table(
    district = "SeatB",
    booth = c("B1", "B1", "Postal", "Postal"),
    vote_type = c("ordinary", "ordinary", "postal", "postal"),
    party_raw = rep(c("Australian Labor Party", "Liberal"), 2),
    votes = c(560, 440, 92, 108)
  )
  post <- matrix(c(35, 45, 20), nrow = 1, dimnames = list("SeatB", c("ALP", "LNP", "GRN")))
  old_nto <- Sys.getenv("NIGHT_TCP_TYPE_OFFSET", unset = NA)
  on.exit(if (is.na(old_nto)) Sys.unsetenv("NIGHT_TCP_TYPE_OFFSET") else Sys.setenv(NIGHT_TCP_TYPE_OFFSET = old_nto), add = TRUE)
  Sys.setenv(NIGHT_TCP_TYPE_OFFSET = "0")
  obs <- night_tcp_obs(tcp, fp, list(SeatB = c("B1", "postal")), post, opv = FALSE)
  expect_equal(obs$fp_votes[1], 2000)
  # Exact 2CP-counted votes should be 1000 + 200 = 1200, NOT 2000!
  expect_equal(obs$tcp_counted_votes[1], 1200)
  expect_equal(obs$cfa_counted[1], 400 + 300 * 0.2)
  expect_equal(obs$cfb_counted[1], 400 + 500 * 0.2)
})

test_that("NTO2 empirical-Bayes shrinkage damps single-seat noisy early offset", {
  # One seat reports 1 mobile early booth with a huge +0.20 raw offset; shrinkage toward 0 must damp it well below 0.20.
  fp <- data.table::data.table(
    district = "SeatC",
    booth = c("Ord1", "Ord1", "Ord1", "Early1", "Early1", "Early1"),
    booth_type = c("ordinary", "ordinary", "ordinary", "early", "early", "early"),
    party = rep(c("Australian Labor Party", "Liberal", "The Greens"), 2),
    votes = c(400, 400, 200, 200, 200, 100)
  )
  # Ordinary flow to ALP = 0.50 (ta=500); Early flow to ALP = 0.70 (ta=270) -> raw diff = +0.20
  tcp <- data.table::data.table(
    district = "SeatC",
    booth = c("Ord1", "Ord1", "Early1", "Early1"),
    vote_type = c("ordinary", "ordinary", "early", "early"),
    party_raw = rep(c("Australian Labor Party", "Liberal"), 2),
    votes = c(500, 500, 270, 230)
  )
  TT <- data.table::copy(tcp); TT[, cls := classify_party(party_raw)]; TT[, unit := ifelse(vote_type == "ordinary", booth, vote_type)]
  FF <- data.table::copy(fp); FF[, cls := classify_party(party)]; FF[, unit := ifelse(booth_type == "ordinary", booth, booth_type)]
  tofs <- auspol:::.night_type_offsets(TT, FF, list(SeatC = c("Ord1", "early")), "Ord1")
  expect_false(is.null(tofs))
  expect_lt(abs(tofs$delta$delta[1]), 0.14)
})

test_that("night_all_pair_flows_est discovers IND pairs and handles OPV exhaustion", {
  set.seed(42)
  rows_fp <- list(); rows_tcp <- list(); units <- list()
  for (s in c("IndSeat1", "IndSeat2")) {
    bs <- paste0(s, "_B", 1:12)
    units[[s]] <- bs
    for (b in bs) {
      g_v <- sample(120:280, 1)
      o_v <- sample(100:220, 1)
      # ALP vs IND under OPV: 30% of GRN exhausts, 70% live -> 80% IND / 20% ALP
      # 50% of LNP exhausts, 50% live -> 70% IND / 30% ALP
      alp_fp <- 300; ind_fp <- 300
      ta <- round(alp_fp + g_v * 0.70 * 0.20 + o_v * 0.50 * 0.30)
      ti <- round(ind_fp + g_v * 0.70 * 0.80 + o_v * 0.50 * 0.70)
      rows_fp[[length(rows_fp) + 1L]] <- data.table::data.table(
        district = s, booth = b, booth_type = "ordinary",
        party = c("Australian Labor Party", "Independent", "The Greens", "Liberal"),
        votes = c(alp_fp, ind_fp, g_v, o_v)
      )
      rows_tcp[[length(rows_tcp) + 1L]] <- data.table::data.table(
        district = s, booth = b, vote_type = "ordinary",
        party_raw = c("Australian Labor Party", "Independent"),
        votes = c(ta, ti)
      )
    }
  }
  fp <- data.table::rbindlist(rows_fp)
  tcp <- data.table::rbindlist(rows_tcp)
  # CPV mode (opv=FALSE) would drop booths with >10% exhaustion; OPV mode recovers true conditional shares!
  est_cpv <- night_all_pair_flows_est(tcp, fp, units, min_units = 10L, min_votes = 500, n_boot = 20L, opv = FALSE)
  est_opv <- night_all_pair_flows_est(tcp, fp, units, min_units = 10L, min_votes = 500, n_boot = 20L, opv = TRUE)
  expect_equal(nrow(est_cpv), 0L)
  expect_gt(nrow(est_opv), 0L)
  expect_true("ALP|IND" %in% est_opv$pair)
  grn_row <- est_opv[pair == "ALP|IND" & from == "GRN"]
  lnp_row <- est_opv[pair == "ALP|IND" & from == "LNP"]
  expect_equal(grn_row$share_a, 0.20, tolerance = 0.05)
  expect_equal(lnp_row$share_a, 0.30, tolerance = 0.05)
})
