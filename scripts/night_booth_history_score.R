# LANE E TIER 1 SCORE (docs/plans/prereg-night-booth-history-2026-12-01.md): projection error at count checkpoints on the
# three real replayed nights, base vs arm, from two scripts/fit_night_projection_sd.R --extract-only=1 runs.
#
#   Rscript scripts/night_booth_history_score.R --base=<dir> --arm=<dir> [--nights=vic2022,fed2022,fed2025] [--out=<file.csv>]
#
# Checkpoints: for each night and seat, the FIRST snapshot whose true counted share (counted votes over the seat's final
# votes) reaches 10%, 25%, 50% (the same snapshot for both arms: the count does not depend on the arm). Cells = (night,
# checkpoint, seat, class), cand_ref "copy". dMSE = arm minus base squared error (points^2), SE clustered on (night, seat).
# Also the posterior (prior and projection combined, normal-normal, not renormalised) as a reported line.
# Check codes NBHS1-NBHS6.
suppressMessages(library(data.table))
a <- commandArgs(trailingOnly = TRUE)
flag <- function(name, default = NULL) { h <- grep(paste0("^--", name, "="), a, value = TRUE); if (length(h)) sub("^[^=]*=", "", h[1]) else default }
bd <- flag("base"); ad <- flag("arm"); nights <- strsplit(flag("nights", "vic2022,fed2022,fed2025"), ",")[[1]]
rd <- function(d) rbindlist(lapply(nights, function(n) { f <- file.path(d, sprintf("night-proj-errors-%s.csv", n))
  if (!file.exists(f)) stop("NBHS1! missing ", f); fread(f, showProgress = FALSE) }), fill = TRUE)
B <- rd(bd)[cand_ref == "copy"]; A <- rd(ad)[cand_ref == "copy"]
key <- c("night", "time", "seat", "cls")
X <- merge(B[, list(night, time, seat, cls, true_cs, final, pb = proj, prior, prior_sd, sdb = sd_proj)],
           A[, list(night, time, seat, cls, pa = proj, sda = sd_proj)], by = key)
cat(sprintf("NBHS1 base %d rows, arm %d rows, joined %d; cells changed by the arm %d (%.1f%%), max |change| %.2f points\n",
            nrow(B), nrow(A), nrow(X), sum(abs(X$pa - X$pb) > 1e-9), 100 * mean(abs(X$pa - X$pb) > 1e-9), max(abs(X$pa - X$pb))))
if (nrow(X) != nrow(B)) stop("NBHS1! base and arm rows do not line up (", nrow(B), " vs ", nrow(X), " joined)")
if (!any(abs(X$pa - X$pb) > 1e-9)) message("NBHS1! the arm changed NO cell: it did not run")
# checkpoint snapshots per night x seat (time strings sort in clock order in both feeds' formats)
S <- unique(X[, list(night, time, seat, cs = true_cs)])[order(night, seat, time)]
CP <- rbindlist(lapply(c(0.10, 0.25, 0.50), function(c0) S[S$cs >= c0, list(time = time[1], cs = cs[1]), by = c("night", "seat")][, cp := c0]))
Z <- merge(X, CP[, list(night, seat, time, cp)], by = c("night", "seat", "time"))
Z[, `:=`(eb = pb - final, ea = pa - final)]
post <- function(p, s) (Z$prior / Z$prior_sd^2 + p / s^2) / (1 / Z$prior_sd^2 + 1 / s^2)
Z[, `:=`(qb = post(pb, sdb) - final, qa = post(pa, sda) - final)]
Z[, grp := ifelse(cls %in% c("ALP", "LNP"), "majors", ifelse(cls == "GRN", "GRN", "others"))]
Z[, cl := paste(night, seat)]
sc <- function(D, col_b = "eb", col_a = "ea") {   # column NAMES as strings, read with [[ ]] outside the brackets (NSE trap)
  ok <- is.finite(D[[col_b]]) & is.finite(D[[col_a]])
  D <- data.table(cl = D$cl[ok], xb = D[[col_b]][ok], xa = D[[col_a]][ok])
  if (!nrow(D)) return(data.table(cells = 0L))
  S <- D[, list(d = sum(xa^2 - xb^2), n = .N, b2 = sum(xb^2)), by = "cl"]
  dm <- sum(S$d) / sum(S$n); se <- sqrt(sum((S$d - dm * S$n)^2)) / sum(S$n)
  data.table(cells = nrow(D), seats = nrow(S), rmse_base = sqrt(sum(S$b2) / sum(S$n)), rmse_arm = sqrt((sum(S$b2) + sum(S$d)) / sum(S$n)),
             dmse = dm, se = se, z = dm / se)
}
rnd <- function(T) T[, lapply(.SD, function(z) if (is.numeric(z)) round(z, 4) else z)]
cat("NBHS2 seats reaching each checkpoint, per night:\n"); print(dcast(CP, night ~ cp, value.var = "seat", fun.aggregate = length))
P <- rbind(sc(Z)[, scope := "POOLED (primary)"],
           Z[, sc(.SD), by = "night"][, scope := paste("night", night)][, night := NULL],
           Z[, sc(.SD), by = "cp"][, scope := paste("checkpoint", cp)][, cp := NULL],
           Z[, sc(.SD), by = c("night", "cp")][, scope := paste(night, cp)][, c("night", "cp") := NULL],
           Z[, sc(.SD), by = "grp"][, scope := paste("class", grp)][, grp := NULL],
           sc(Z, "qb", "qa")[, scope := "posterior (prior combined), pooled"],
           Z[, sc(.SD, "qb", "qa"), by = "night"][, scope := paste("posterior", night)][, night := NULL], fill = TRUE)
for (n0 in unique(Z$night)) P <- rbind(P, sc(Z[Z$night != n0])[, scope := paste("leave out", n0)], fill = TRUE)
setcolorder(P, "scope")
cat("NBHS3 projection error of final first preferences (points); dmse = arm minus base squared error (points^2), negative is better; se clustered on night x seat; z = dmse / se\n")
print(rnd(P), nrows = 100)
# Mildura vic2022, Coalition (prereg known answer): first snapshot at or after 7pm and 8pm
M <- X[X$night == "vic2022" & X$seat == "Mildura" & X$cls %in% c("LNP", "IND")]
if (nrow(M)) {
  M[, hh := substr(sub("^[0-9]{8}_", "", time), 1, 2)]
  for (h0 in c("19", "20", "21")) { m <- M[M$hh == h0]; if (!nrow(m)) next; t0 <- min(m$time); m <- m[m$time == t0]
    cat(sprintf("NBHS4 Mildura %s: %s (counted %.1f%%)\n", t0, paste(sprintf("%s base %.1f arm %.1f final %.1f", m$cls, m$pb, m$pa, m$final), collapse = "; "), 100 * m$true_cs[1])) }
}
# the seats the arm moved most (summed squared-error change)
W <- Z[, list(d = sum(ea^2 - eb^2)), by = c("night", "seat")][order(d)]
cat("NBHS5 seats helped most:", paste(sprintf("%s %s %.0f", W$night, W$seat, W$d)[seq_len(min(6, nrow(W)))], collapse = "; "), "\n")
cat("NBHS5 seats hurt most:", paste(sprintf("%s %s %+.0f", rev(W$night), rev(W$seat), rev(W$d))[seq_len(min(6, nrow(W)))], collapse = "; "), "\n")
o <- flag("out"); if (!is.null(o)) { fwrite(P, o); cat("NBHS6 wrote", o, "\n") }
