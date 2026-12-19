# Strictly time-forward empirical level_sd(target) = c(a_t, b_t)
# (AUSPOL_LEVEL_SD_TF, default "0" for isolated unit calls; "1" in scripts/published_flags.R).
#
# Why this exists (Wave 11 calibration audit, 19 Dec 2026):
#   Legacy AUSPOL_LEVEL_SD = "1.10,8.67" was fitted on 27 Aug 2026 (pre-XGBoost linear swing).
#   After Waves 5-10 cut primary forecast error significantly (AEF-8 5-way wRMSE 4.374 vs AEF 5.546),
#   the legacy curve became ~11-15% too wide on modern elections, pushing seat-win calibration slope
#   up to 1.244 (no-int) / 1.291 (with-int) on AEF-8 (1.097 / 1.181 across 20 Wave 10 elections).
#   scripts/fit_level_sd_tf.R fits a_t + b_t * sqrt(p(1-p)) strictly time-forward (day < target_day,
#   HL = 8y recency decay) on size_f * comp_f-adjusted prior sharedetail residuals, netted by 1.5^2
#   to preserve the exact harness_sw_net_sd() variance identity (R/forecast_statewide.R).
#   On the 20-election common-seed screen (B8), this brings All-20 calibration slope from 1.097 -> 1.006,
#   Modern-14 from 1.182 -> 1.061, AEF-8 from 1.244 -> 1.107, while simultaneously improving LL across
#   all three cohorts (AEF-8 -0.0013, Modern-14 -0.0013, All-20 -0.0004), joint seat-total CRPS
#   (AEF-8 3.614 -> 3.473), and Majority-Probability Log-Loss (AEF-8 0.271 -> 0.260).

.level_sd_tf_cache <- new.env(parent = emptyenv())

#' @noRd
level_sd_tf_on <- function() {
  m <- Sys.getenv("AUSPOL_LEVEL_SD_TF", "0")
  if (!m %in% c("0", "1")) {
    stop("AUSPOL_LEVEL_SD_TF must be \"0\" or \"1\", got \"", m, "\"", call. = FALSE)
  }
  identical(m, "1")
}

.load_level_sd_tf_table <- function(path = NULL) {
  if (is.null(path)) {
    p1 <- out_path("level-sd-tf.csv")
    p2 <- file.path("output", "level-sd-tf.csv")
    path <- if (file.exists(p1)) p1 else if (file.exists(p2)) p2 else p1
  }
  if (!file.exists(path)) {
    stop("AUSPOL_LEVEL_SD_TF=1 but ", path, " is missing -- run scripts/fit_level_sd_tf.R", call. = FALSE)
  }
  mt <- as.character(file.info(path)$mtime)
  key <- paste0(normalizePath(path, winslash = "/", mustWork = FALSE), "|", mt)
  if (exists(key, envir = .level_sd_tf_cache, inherits = FALSE)) {
    return(get(key, envir = .level_sd_tf_cache, inherits = FALSE))
  }
  tab <- data.table::fread(path, showProgress = FALSE)
  assign(key, tab, envir = .level_sd_tf_cache)
  tab
}

#' Resolve strictly time-forward `level_sd` for one target election
#'
#' When `AUSPOL_LEVEL_SD_TF = "1"` and `base_level_sd` is non-`NULL`, reads
#' `output/level-sd-tf.csv` (built by `scripts/fit_level_sd_tf.R` using ONLY
#' elections strictly prior to `target`) and returns `c(a, b) * mult`. Falls
#' back to `base_level_sd * mult` when `AUSPOL_LEVEL_SD_TF = "0"`, when
#' `base_level_sd` is `NULL`, or when `target` has fewer than `min_pairs`
#' earlier elections in the table.
#'
#' @param target Election label, e.g. `"nsw2027"` or `"vic2026"`.
#' @param base_level_sd Fallback `c(a, b)` vector (typically `c(1.10, 8.67)`), or `NULL`.
#' @param mult Optional scalar multiplier (e.g. `AUSPOL_SEAT_SD_MULT`, default `1`).
#' @param path Optional path override for `level-sd-tf.csv` (used in tests).
#' @param min_pairs Minimum prior elections required (default `4L`).
#' @param quiet Suppress `LV3` diagnostic line.
#' @return Numeric vector `c(a, b)`, or `NULL` when `base_level_sd` is `NULL`.
#' @export
level_sd_for <- function(target, base_level_sd = c(1.10, 8.67), mult = NULL,
                         path = NULL, min_pairs = 4L, quiet = FALSE) {
  if (is.null(base_level_sd)) return(NULL)
  if (!level_sd_tf_on()) return(as.numeric(base_level_sd))
  if (is.null(mult)) {
    mult <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_SEAT_SD_MULT", "1")))
    if (!is.finite(mult) || mult <= 0) mult <- 1
  } else {
    mult <- as.numeric(mult)
    if (length(mult) != 1L || !is.finite(mult) || mult <= 0) {
      stop("level_sd_for: mult must be a single positive finite number", call. = FALSE)
    }
  }
  tab <- .load_level_sd_tf_table(path)
  tg <- as.character(target)[1L]
  row <- tab[tab$target %in% tg]
  if (!nrow(row) || is.na(row$a[1L]) || is.na(row$b[1L]) ||
      as.integer(row$n_pairs[1L]) < as.integer(min_pairs)) {
    if (!quiet) {
      cat(sprintf("LV3  %s: time-forward level_sd unavailable (<%d prior elections); keeping base a=%.2f b=%.2f\n",
                  tg, as.integer(min_pairs), base_level_sd[1L], base_level_sd[2L]))
    }
    return(as.numeric(base_level_sd))
  }
  out <- c(as.numeric(row$a[1L]), as.numeric(row$b[1L])) * mult
  if (!quiet) {
    cat(sprintf("LV3  %s: time-forward level_sd a=%.3f b=%.3f (%d prior elections, HL=%.0fy; legacy %.2f, %.2f)\n",
                tg, out[1L], out[2L], as.integer(row$n_pairs[1L]),
                if ("hl_years" %in% names(row)) as.numeric(row$hl_years[1L]) else 8,
                base_level_sd[1L], base_level_sd[2L]))
  }
  out
}
