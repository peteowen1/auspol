# Lane B step 4: the pre-registered decision table from AUSPOL_FLOW_CENSUS_DIR/fc-seat-scores-<tag>.csv.
# Seat two-candidate MAE (points; lower is better), seat flow MAE (points of the excluded votes), per election with n,
# paired differences with SE clustered on election, leave-one-election-out, and each election's own 2-SE check.
# Run: powershell.exe -Command 'Rscript "scripts/flow_census_report.R" main'
suppressPackageStartupMessages(library(data.table))
OUT <- Sys.getenv("AUSPOL_FLOW_CENSUS_DIR", "")
a <- commandArgs(TRUE); TAG <- if (length(a)) a[1] else "main"
SR <- fread(file.path(OUT, sprintf("fc-seat-scores-%s.csv", TAG)))
for (m in c("C", "B", "T")) {
  set(SR, j = paste0("e_", m), value = 100 * abs(SR[[paste0("pred_", m)]] - SR$actual))
  # flow of all excluded votes to the left candidate, predicted vs actual, points
  set(SR, j = paste0("fe_", m), value = 100 * abs((SR[[paste0("pred_", m)]] - SR$actual) * SR$T / SR$excl))
}
clus <- function(d, g) {           # mean of d, SE clustered on g
  n <- length(d); m <- mean(d); G <- length(unique(g))
  s <- tapply(d - m, g, sum)
  c(mean = m, se = sqrt(G / (G - 1) * sum(s^2)) / n)
}
cat("\nSEAT TWO-CANDIDATE MAE, points of the formal vote (lower is better); flow MAE = error in the share of\n")
cat("excluded votes flowing to the left candidate, points (lower is better). C = Census flows, B = pooled, T = today.\n")
per <- SR[, list(seats = .N, C = mean(e_C), B = mean(e_B), T = mean(e_T),
                 C_minus_B = mean(e_C - e_B), se_own = stats::sd(e_C - e_B) / sqrt(.N),
                 C_minus_T = mean(e_C - e_T), flowC = mean(fe_C), flowB = mean(fe_B), flowT = mean(fe_T),
                 lambda_beta = lambda_beta[1], train_el = n_train[1], train_booths = train_booths[1]),
          by = election]
per[, worse_2se := C_minus_B > 2 * se_own]
print(per, digits = 3)
tot <- clus(SR$e_C - SR$e_B, SR$election)
cat(sprintf("\nPOOLED %d seats, %d elections: C %.3f  B %.3f  T %.3f | C-B %+.3f (SE %.3f, clustered on election) | ",
            nrow(SR), uniqueN(SR$election), mean(SR$e_C), mean(SR$e_B), mean(SR$e_T, na.rm = TRUE), tot[1], tot[2]))
okT <- is.finite(SR$e_T)
tt <- clus(SR$e_C[okT] - SR$e_T[okT], SR$election[okT])
cat(sprintf("C-T %+.3f (SE %.3f, %d seats)\n", tt[1], tt[2], sum(okT)))
cat(sprintf("flow MAE: C %.2f  B %.2f  T %.2f\n", mean(SR$fe_C), mean(SR$fe_B), mean(SR$fe_T, na.rm = TRUE)))
cat("\nLEAVE ONE ELECTION OUT (C - B; needs < -1 SE every time):\n")
lo <- rbindlist(lapply(unique(SR$election), function(e) {
  k <- SR$election != e; r <- clus(SR$e_C[k] - SR$e_B[k], SR$election[k])
  data.table(dropped = e, diff = r[1], se = r[2], passes = r[1] < -r[2])
}))
print(lo, digits = 3)
cat("\nBY PAIRING (C - B), with training seat-elections of that pairing:\n")
print(SR[, list(seats = .N, C_minus_B = mean(e_C - e_B), C_minus_T = mean(e_C - e_T, na.rm = TRUE),
                min_train = min(pair_train_seats)), by = pairing][order(-seats)], digits = 3)
thin <- SR$pair_train_seats < 3
cat(sprintf("\nUNACCEPTABLE-WIN CHECK: gain from pairings with <3 training seat-elections = %+.3f over %d seats; rest %+.3f over %d\n",
            if (any(thin)) mean(SR$e_C[thin] - SR$e_B[thin]) else NA, sum(thin), mean(SR$e_C[!thin] - SR$e_B[!thin]), sum(!thin)))
r2 <- SR[order(e_C - e_B)][-(1:2)]
cat(sprintf("Two largest-gain seats removed: C-B %+.3f\n", mean(r2$e_C - r2$e_B)))
cat(sprintf("Seats where C moved the call vs B by >1 point: %d; of those C closer: %d\n",
            sum(abs(SR$pred_C - SR$pred_B) > 0.01), sum(abs(SR$pred_C - SR$pred_B) > 0.01 & SR$e_C < SR$e_B)))
fwrite(per, file.path(OUT, sprintf("fc-report-%s.csv", TAG)))
