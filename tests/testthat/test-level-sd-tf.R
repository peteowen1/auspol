test_that("level_sd_for returns base unchanged when AUSPOL_LEVEL_SD_TF is off or NULL", {
  withr::local_envvar(AUSPOL_LEVEL_SD_TF = "0")
  expect_null(level_sd_for("nsw2027", NULL))
  expect_equal(level_sd_for("nsw2027", c(1.10, 8.67), quiet = TRUE), c(1.10, 8.67))
  expect_equal(level_sd_for("nsw2027", c(0.99, 7.80), quiet = TRUE), c(0.99, 7.80))
})

test_that("level_sd_for validates env var and falls back gracefully below min_pairs", {
  withr::local_envvar(AUSPOL_LEVEL_SD_TF = "bad")
  expect_error(level_sd_for("nsw2027", c(1.10, 8.67)), "AUSPOL_LEVEL_SD_TF")

  tf <- tempfile(fileext = ".csv")
  on.exit(unlink(tf), add = TRUE)
  data.table::fwrite(data.table::data.table(
    target = c("early2005", "nsw2027"),
    n_pairs = c(2L, 36L),
    n_cells = c(400L, 14000L),
    a = c(2.0, 1.16),
    b = c(5.0, 6.99),
    hl_years = c(8, 8)
  ), tf)

  withr::local_envvar(AUSPOL_LEVEL_SD_TF = "1", AUSPOL_SEAT_SD_MULT = "1")
  # Below min_pairs=4 -> fallback
  expect_equal(level_sd_for("early2005", c(1.10, 8.67), path = tf, quiet = TRUE), c(1.10, 8.67))
  # Missing target -> fallback
  expect_equal(level_sd_for("unknown2099", c(1.10, 8.67), path = tf, quiet = TRUE), c(1.10, 8.67))
  # Valid target -> table values
  expect_equal(level_sd_for("nsw2027", c(1.10, 8.67), path = tf, quiet = TRUE), c(1.16, 6.99))
  # Respects AUSPOL_SEAT_SD_MULT without double-scaling
  withr::local_envvar(AUSPOL_SEAT_SD_MULT = "0.9")
  expect_equal(level_sd_for("nsw2027", c(1.10, 8.67) * 0.9, path = tf, quiet = TRUE), c(1.16, 6.99) * 0.9)
})

test_that("shipped output/level-sd-tf.csv is strictly time-forward and covers nsw2027", {
  f <- out_path("level-sd-tf.csv")
  skip_if_not(file.exists(f), "output/level-sd-tf.csv not built")
  tab <- data.table::fread(f, showProgress = FALSE)
  expect_true(all(c("target", "n_pairs", "a", "b") %in% names(tab)))
  # Monotonicity: strictly later elections must have >= earlier n_pairs
  r22 <- tab[target == "fed2022"]
  r26 <- tab[target == "vic2026"]
  r27 <- tab[target == "nsw2027"]
  expect_equal(nrow(r27), 1L)
  expect_gt(r27$n_pairs, r26$n_pairs)
  expect_gt(r26$n_pairs, r22$n_pairs)
  expect_true(is.finite(r27$a) && r27$a >= 0.25 && is.finite(r27$b) && r27$b >= 1.0)
  withr::local_envvar(AUSPOL_LEVEL_SD_TF = "1", AUSPOL_SEAT_SD_MULT = "1")
  v <- level_sd_for("nsw2027", c(1.10, 8.67), quiet = TRUE)
  expect_equal(v, c(r27$a, r27$b))
})
