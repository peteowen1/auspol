test_that("level_recent_per_class() validates AUSPOL_LEVEL_RECENT_PER_CLASS", {
  old <- Sys.getenv("AUSPOL_LEVEL_RECENT_PER_CLASS", unset = NA_character_)
  on.exit(if (is.na(old)) Sys.unsetenv("AUSPOL_LEVEL_RECENT_PER_CLASS") else Sys.setenv(AUSPOL_LEVEL_RECENT_PER_CLASS = old), add = TRUE)

  Sys.unsetenv("AUSPOL_LEVEL_RECENT_PER_CLASS")
  expect_true(level_recent_per_class())
  Sys.setenv(AUSPOL_LEVEL_RECENT_PER_CLASS = "0")
  expect_false(level_recent_per_class())
  Sys.setenv(AUSPOL_LEVEL_RECENT_PER_CLASS = "1")
  expect_true(level_recent_per_class())
  Sys.setenv(AUSPOL_LEVEL_RECENT_PER_CLASS = "bad")
  expect_error(level_recent_per_class(), "AUSPOL_LEVEL_RECENT_PER_CLASS")
})

test_that("level_recent_decay_fit() per-class mode sets GRN k=Inf when recent polls are noisier", {
  skip_if_not(file.exists(out_path("level-recent.csv")), "output/level-recent.csv required")
  old_pc <- Sys.getenv("AUSPOL_LEVEL_RECENT_PER_CLASS", unset = NA_character_)
  old_hl <- Sys.getenv("AUSPOL_LEVEL_RECENT_HALFLIFE", unset = NA_character_)
  on.exit({
    if (is.na(old_pc)) Sys.unsetenv("AUSPOL_LEVEL_RECENT_PER_CLASS") else Sys.setenv(AUSPOL_LEVEL_RECENT_PER_CLASS = old_pc)
    if (is.na(old_hl)) Sys.unsetenv("AUSPOL_LEVEL_RECENT_HALFLIFE") else Sys.setenv(AUSPOL_LEVEL_RECENT_HALFLIFE = old_hl)
  }, add = TRUE)

  Sys.setenv(AUSPOL_LEVEL_RECENT_HALFLIFE = "10", AUSPOL_LEVEL_RECENT_PER_CLASS = "0")
  f0 <- level_recent_decay_fit("vic2026")
  expect_null(f0$k_by_cls)
  expect_true(is.finite(f0$k))

  Sys.setenv(AUSPOL_LEVEL_RECENT_HALFLIFE = "10", AUSPOL_LEVEL_RECENT_PER_CLASS = "1")
  f1 <- level_recent_decay_fit("vic2026")
  expect_true(is.numeric(f1$k_by_cls))
  expect_true(all(c("ALP", "LNP", "GRN") %in% names(f1$k_by_cls)))
  expect_true(is.infinite(f1$k_by_cls[["GRN"]]))
  expect_true(is.finite(f1$k_by_cls[["ALP"]]))
  expect_true(is.finite(f1$k_by_cls[["LNP"]]))
})

test_that("seat_state_sim() honours AUSPOL_OVERRIDE_SMOOTH and AUSPOL_FLOW_COR_RHO", {
  withr::local_envvar(AUSPOL_FLOW_CARRY = "0", AUSPOL_ONP_FLOW_SENATE_SHARED = "0")
  old_os <- Sys.getenv("AUSPOL_OVERRIDE_SMOOTH", unset = NA_character_)
  old_rho <- Sys.getenv("AUSPOL_FLOW_COR_RHO", unset = NA_character_)
  on.exit({
    if (is.na(old_os)) Sys.unsetenv("AUSPOL_OVERRIDE_SMOOTH") else Sys.setenv(AUSPOL_OVERRIDE_SMOOTH = old_os)
    if (is.na(old_rho)) Sys.unsetenv("AUSPOL_FLOW_COR_RHO") else Sys.setenv(AUSPOL_FLOW_COR_RHO = old_rho)
  }, add = TRUE)

  expect_true(all(c("override_smooth", "flow_cor_rho") %in% .SEAT_STATE_NOT_PER_SEAT))

  sh <- matrix(c(42, 40, 12, 6, 38, 44, 12, 6), nrow = 2, byrow = TRUE,
               dimnames = list(c("SeatA", "SeatB"), c("ALP", "LNP", "GRN", "ONP")))
  psd <- c(ALP = 1.5, LNP = 1.5, GRN = 1.5, ONP = 1.5)
  Sys.setenv(AUSPOL_OVERRIDE_SMOOTH = "0", AUSPOL_FLOW_COR_RHO = "0.35")
  sim <- seat_state_sim("vic2022", shares = sh, matrix = NULL, party_sd = psd, seat_sd = 3, n_sims = 50L, seed = 1L)
  expect_true(is.list(sim) && !is.null(sim$win_prob))
  expect_equal(length(unique(sim$win_prob$seat)), 2L)

  Sys.setenv(AUSPOL_FLOW_COR_RHO = "1.2")
  expect_error(seat_state_sim("vic2022", shares = sh, matrix = NULL, party_sd = psd, seat_sd = 3, n_sims = 10L, seed = 1L), "AUSPOL_FLOW_COR_RHO")
})
