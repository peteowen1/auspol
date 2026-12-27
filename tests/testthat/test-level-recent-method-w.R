test_that("poll_method_class_fine separates IVR, SMS, mixed, and modern online panels", {
  df <- data.frame(
    firm = c("uComms", "ReachTEL", "SMS Morgan", "Morgan multi-mode", "F2F Morgan", "Newspoll3", "YouGov2", "DemosAU"),
    date = as.Date("2026-10-01") + seq_len(8),
    stringsAsFactors = FALSE
  )
  cls <- poll_method_class_fine("vic", df, eras = data.table::data.table(fam = character(), method = character(), d = as.Date(character())),
                                alias = data.table::data.table(pattern = character(), canonical = character()))
  expect_identical(cls, c("ivr", "ivr", "sms", "mixed", "inperson", "online", "online", "online"))
})

test_that("poll_method_precision_weights is strictly time-forward and respects precision ordering", {
  # Synthetic table with 25 past rows (online low error, ivr high error) + 25 future rows (reversed!)
  past_online <- data.table::data.table(
    region = "vic", year = 2022L, election_date = as.Date("2022-11-26"),
    is_fed = 0L, method = "online", party = "ALP", rel_err = rep(0.8, 15), w20 = rep(1.0, 15)
  )
  past_ivr <- data.table::data.table(
    region = "vic", year = 2022L, election_date = as.Date("2022-11-26"),
    is_fed = 0L, method = "ivr", party = "ALP", rel_err = rep(3.2, 15), w20 = rep(1.0, 15)
  )
  future_leak <- data.table::data.table(
    region = "vic", year = 2026L, election_date = as.Date("2026-11-28"),
    is_fed = 0L, method = c(rep("online", 15), rep("ivr", 15)), party = "ALP",
    rel_err = c(rep(10.0, 15), rep(0.1, 15)), w20 = rep(1.0, 30)
  )
  tab <- data.table::rbindlist(list(past_online, past_ivr, future_leak))

  # Evaluating strictly BEFORE 2026-11-28 must ignore future_leak completely!
  w_pre <- poll_method_precision_weights("vic", as_of = as.Date("2026-11-28"), tab = tab)
  expect_true(w_pre[["online"]] > w_pre[["ivr"]])
  expect_true(all(w_pre >= 0.35 & w_pre <= 2.0))

  # Same-date cutoff still excludes election_date == as_of
  w_exact <- poll_method_precision_weights("vic", as_of = as.Date("2022-11-26"), tab = tab)
  expect_identical(length(w_exact), 0L)

  # Similarity boosts same-region weight vs cross-level
  tab_sim <- data.table::rbindlist(list(
    data.table::data.table(region = "nsw", year = 2023L, election_date = as.Date("2023-03-25"),
                           is_fed = 0L, method = "online", party = "ALP", rel_err = rep(0.5, 12), w20 = rep(1.0, 12)),
    data.table::data.table(region = "nsw", year = 2023L, election_date = as.Date("2023-03-25"),
                           is_fed = 0L, method = "ivr", party = "ALP", rel_err = rep(3.5, 12), w20 = rep(1.0, 12)),
    data.table::data.table(region = "fed", year = 2022L, election_date = as.Date("2022-05-21"),
                           is_fed = 1L, method = "online", party = "ALP", rel_err = rep(2.5, 12), w20 = rep(1.0, 12)),
    data.table::data.table(region = "fed", year = 2022L, election_date = as.Date("2022-05-21"),
                           is_fed = 1L, method = "ivr", party = "ALP", rel_err = rep(1.5, 12), w20 = rep(1.0, 12))
  ))
  w_nsw <- poll_method_precision_weights("nsw", as_of = as.Date("2027-03-27"), tab = tab_sim)
  w_fed <- poll_method_precision_weights("fed", as_of = as.Date("2027-03-27"), tab = tab_sim)
  expect_true(w_nsw[["online"]] / w_nsw[["ivr"]] > w_fed[["online"]] / w_fed[["ivr"]])
})

test_that("level_recent_method_w validates env var and defaults to hier (shipped 2026-12-27)", {
  old <- Sys.getenv("AUSPOL_LEVEL_RECENT_METHOD_W", unset = NA_character_)
  on.exit(if (is.na(old)) Sys.unsetenv("AUSPOL_LEVEL_RECENT_METHOD_W") else Sys.setenv(AUSPOL_LEVEL_RECENT_METHOD_W = old), add = TRUE)
  Sys.unsetenv("AUSPOL_LEVEL_RECENT_METHOD_W")
  expect_true(level_recent_method_w())
  expect_identical(level_recent_method_w_mode(), "hier")
  Sys.setenv(AUSPOL_LEVEL_RECENT_METHOD_W = "0")
  expect_false(level_recent_method_w())
  Sys.setenv(AUSPOL_LEVEL_RECENT_METHOD_W = "1")
  expect_true(level_recent_method_w())
  expect_identical(level_recent_method_w_mode(), "1")
  Sys.setenv(AUSPOL_LEVEL_RECENT_METHOD_W = "hier")
  expect_true(level_recent_method_w())
  expect_identical(level_recent_method_w_mode(), "hier")
  Sys.setenv(AUSPOL_LEVEL_RECENT_METHOD_W = "bad")
  expect_error(level_recent_method_w(), "AUSPOL_LEVEL_RECENT_METHOD_W")
})

test_that("poll_method_firm_precision_weights is strictly time-forward and shrinks firms toward their method prior", {
  tab <- data.table::rbindlist(list(
    data.table::data.table(region = "vic", year = 2022L, election_date = as.Date("2022-11-26"),
                           is_fed = 0L, method = "online", fm_key = "yougov::online", party = "ALP",
                           rel_err = rep(0.5, 15), w20 = rep(1.0, 15)),
    data.table::data.table(region = "vic", year = 2022L, election_date = as.Date("2022-11-26"),
                           is_fed = 0L, method = "online", fm_key = "noisy::online", party = "ALP",
                           rel_err = rep(3.5, 15), w20 = rep(1.0, 15)),
    data.table::data.table(region = "vic", year = 2026L, election_date = as.Date("2026-11-28"),
                           is_fed = 0L, method = "online", fm_key = "yougov::online", party = "ALP",
                           rel_err = rep(9.0, 15), w20 = rep(1.0, 15))
  ))
  hw <- poll_method_firm_precision_weights("vic", as_of = as.Date("2026-11-28"), tab = tab)
  expect_true(hw$w_f[["yougov::online"]] > hw$w_f[["noisy::online"]])
  expect_true(all(hw$w_f >= 0.35 & hw$w_f <= 2.0))
  # Same-date cutoff excludes 2022-11-26 completely
  expect_null(poll_method_firm_precision_weights("vic", as_of = as.Date("2022-11-26"), tab = tab))
})
