# Strictly time-forward level_sd(target) table for AUSPOL_LEVEL_SD_TF="1"
# (R/level_sd_tf.R). Replaces the legacy August 2026 pre-XGBoost constant
# c(1.10, 8.67) with a strictly time-forward (day < target_day, HL = 8y decay)
# fit on size_f * comp_f-adjusted prior sharedetail residuals, netted by 1.5^2
# to preserve the exact harness_sw_net_sd() variance identity.
#
# Run AFTER fit_spread_by_size.R and fit_spread_by_composition.R, and BEFORE
# fit_error_distribution.R:
#   Rscript scripts/fit_level_sd_tf.R
options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
suppressMessages(library(data.table))
OUT <- "output"
source("scripts/ledger_inputs.R")

HL_YEARS <- as.numeric(Sys.getenv("AUSPOL_LEVEL_SD_TF_HL", "8"))
if (!is.finite(HL_YEARS) || HL_YEARS <= 0) stop("AUSPOL_LEVEL_SD_TF_HL must be positive")

pb <- fread(file.path(OUT, "pooled-backtest.csv"), showProgress = FALSE)
S <- rbindlist(lapply(pb$pair, function(pr) {
  d <- tryCatch(run_table(pr, "sharedetail"), error = function(e) NULL)
  if (is.null(d) || !nrow(d)) return(NULL)
  if (!"pair" %in% names(d)) d[, pair := pr]
  d[pair == pr]
}), fill = TRUE)
S <- S[is.finite(pred_share) & is.finite(actual_share) & pred_share >= 2]
ed <- election_dates()
S[, day := as.Date(unname(ed[pair]))]
if (anyNA(S$day)) stop("LSD0! no election date for: ", paste(unique(S$pair[is.na(S$day)]), collapse = ", "))

# Divide out the strictly time-forward size_f and comp_f factors that each pair applied,
# so tiny seats (e.g. NT) and IND-heavy seats never inflate normal-seat level_sd or double-count.
withr::local_envvar(AUSPOL_SIZE_SD = "1", AUSPOL_COMPOSITION_SD = "1")
sf <- rbindlist(lapply(unique(S$pair), function(pr) {
  seats <- unique(S$seat[S$pair == pr])
  m <- matrix(0, length(seats), 1, dimnames = list(seats, "ALP"))
  invisible(utils::capture.output(f <- auspol:::.size_factor(m, pr, pr, NULL)))
  data.table(pair = pr, seat = seats, size_f = if (is.null(f)) 1 else f)
}))
ctab_path <- file.path(OUT, "spread-by-composition.csv")
if (!file.exists(ctab_path)) stop("LSD1! output/spread-by-composition.csv missing -- run scripts/fit_spread_by_composition.R first")
ctab <- fread(ctab_path, showProgress = FALSE)
cf <- rbindlist(lapply(unique(S$pair), function(pr) {
  d <- S[pair == pr]
  w <- dcast(d, seat ~ party, value.var = "pred_share", fill = 0, fun.aggregate = sum)
  m <- as.matrix(w[, -1L, with = FALSE]); rownames(m) <- w$seat
  co <- ctab[ctab$target %in% pr]
  f <- if (nrow(co)) composition_sd_factor(m, co) else rep(1, nrow(m))
  data.table(pair = pr, seat = rownames(m), comp_f = f)
}))
S <- merge(S, sf, by = c("pair", "seat"), all.x = TRUE)
S <- merge(S, cf, by = c("pair", "seat"), all.x = TRUE)
S[is.na(size_f), size_f := 1]
S[is.na(comp_f), comp_f := 1]
S[, p := pmin(pmax(pred_share, 0.5), 99.5) / 100]
S[, sq := sqrt(p * (1 - p))]
S[, err_adj := (actual_share - pred_share) / (size_f * comp_f)]

cat(sprintf("LSD0  %d cells across %d elections (HL = %.1fy recency decay)\n",
            nrow(S), uniqueN(S$pair), HL_YEARS))

targets <- unique(c(pb$pair, "vic2026", "nsw2027", "fed2028"))
leg_at40 <- 1.10 + 8.67 * sqrt(0.4 * 0.6)

res <- rbindlist(lapply(targets, function(tg) {
  tday <- as.Date(unname(ed[tg]))
  if (is.na(tday)) return(NULL)
  tr <- S[S$day < tday]
  n_el <- uniqueN(tr$pair)
  n_c  <- nrow(tr)
  if (n_el < 4L || n_c < 1000L) {
    return(data.table(target = tg, n_pairs = n_el, n_cells = n_c,
                      a = NA_real_, b = NA_real_, at40 = NA_real_,
                      ratio_vs_leg = NA_real_, hl_years = HL_YEARS))
  }
  yrs <- as.numeric(tday - tr$day) / 365.25
  tr <- copy(tr)
  tr[, w := 0.5^(yrs / HL_YEARS)]
  tr[, band := cut(pred_share, c(2, 5, 10, 15, 25, 35, 45, 55, 100), include.lowest = TRUE)]
  B <- tr[, .(W = sum(w), sq = weighted.mean(sq, w), v_tot = weighted.mean(err_adj^2, w)), by = band][W > 0]
  if (nrow(B) < 3L) {
    return(data.table(target = tg, n_pairs = n_el, n_cells = n_c,
                      a = NA_real_, b = NA_real_, at40 = NA_real_,
                      ratio_vs_leg = NA_real_, hl_years = HL_YEARS))
  }
  B[, y := sqrt(pmax(v_tot - 1.5^2, 0.25))]
  f <- stats::lm(y ~ sq, data = B, weights = W)
  cf_v <- stats::coef(f)
  a <- max(0.25, unname(cf_v[1L]))
  b <- max(1.00, unname(cf_v[2L]))
  at40 <- a + b * sqrt(0.4 * 0.6)
  data.table(target = tg, n_pairs = n_el, n_cells = n_c,
             a = round(a, 4), b = round(b, 4), at40 = round(at40, 3),
             ratio_vs_leg = round(at40 / leg_at40, 4), hl_years = HL_YEARS)
}))

fwrite(res, file.path(OUT, "level-sd-tf.csv"))
print(res[!is.na(a)][order(n_pairs)], nrows = 50)
cat(sprintf("LSD1  wrote output/level-sd-tf.csv (%d targets, %d fitted)\n",
            nrow(res), sum(!is.na(res$a))))
