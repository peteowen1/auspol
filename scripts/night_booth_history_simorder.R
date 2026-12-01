# LANE E GENERALISATION GUARD (docs/plans/prereg-night-booth-history-2026-12-01.md): the booth-history arm on every state
# pair with two earlier booth sets, with a SIMULATED report order (no real night feed exists for them).
#
#   Rscript scripts/night_booth_history_simorder.R --hist=<prep dir> --rho=<rho-wide.csv> --out=<file.csv> [--pairs=...] [--knn=10,1,10,2]
#
# For each target election: live = its booth table, ref = the election before, history = the one or two before that,
# night_booth_update(frac = 0.1, 0.25, 0.5) with .night_order()'s order (small ordinary booths first, early last, postal
# after), counted share over the final table, gap_k 5, cand_ref "copy", lane F's per-booth guess on in base and arm
# (the live night's setting). Projection of each seat's final first preferences by class against the final table.
# Slopes = the target's own time-forward row of rho-wide.csv. Writes one row per (pair, frac, seat, class).
# Check codes NBHO1-NBHO4.
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
a <- commandArgs(trailingOnly = TRUE)
flag <- function(name, default = NULL) { h <- grep(paste0("^--", name, "="), a, value = TRUE); if (length(h)) sub("^[^=]*=", "", h[1]) else default }
hd <- flag("hist"); rw <- fread(flag("rho")); out <- flag("out")
pairs <- strsplit(flag("pairs", "vic2014,vic2018,vic2022,nsw2019,nsw2023,qld2020,qld2024,sa2026,wa2013,wa2017,wa2021,wa2025"), ",")[[1]]
knn <- if (identical(flag("knn", "10,1,10,2"), "off")) NULL else night_lane_a_args(booth_knn = flag("knn", "10,1,10,2"))$booth_knn
fracs <- c(0.1, 0.25, 0.5)
seq_of <- function(j) { e <- sub("[.]csv$", "", list.files(hd, pattern = paste0("^", j, "[0-9]{4}[.]csv$"))); e[order(as.Date(unname(election_dates(e))))] }
rows <- list()
score_only <- identical(flag("score-only", "0"), "1")   # re-score an existing --out file without re-running
if (score_only) pairs <- character(0)
for (tg in pairs) {
  t0 <- proc.time()[["elapsed"]]
  js <- seq_of(sub("[0-9]{4}$", "", tg)); i <- match(tg, js)
  if (is.na(i) || i < 3) { cat(sprintf("NBHO1 %s: fewer than two earlier booth sets, skipped\n", tg)); next }
  rd <- function(e) fread(file.path(hd, sprintf("%s.csv", e)), showProgress = FALSE)
  live <- rd(js[i]); ref <- rd(js[i - 1]); hs <- lapply(js[(i - 2):max(1, i - 3)], rd)
  r0 <- rw[rw$target == tg]
  if (!nrow(r0)) { cat(sprintf("NBHO1 %s: no time-forward slopes (no booth-swing pair with a lag ended before it), skipped\n", tg)); next }
  rr <- as.data.frame(r0[, list(cls, lag1, l2_e1, l2_e2)]); if (identical(flag("h3-only", "0"), "1")) rr[, c("lag1", "l2_e1", "l2_e2")] <- 0
  rt <- NULL; if (!is.null(flag("rho-type"))) { ty0 <- fread(flag("rho-type")); ty0 <- ty0[ty0$target == tg]
    if (!nrow(ty0)) { cat(sprintf("NBHO1 %s: no type slopes, skipped\n", tg)); next }; rt <- stats::setNames(ty0$rho, ty0$booth_type) }
  bh <- night_booth_history(ref, hs, rr, rho_type = rt)
  cv <- attr(bh, "coverage")
  L <- copy(live); L[, cls := classify_party(party)]
  fin <- L[, list(v = sum(votes, na.rm = TRUE)), by = c("district", "cls")][, final := 100 * v / sum(v), by = "district"]
  seats <- sort(unique(L$district)); cls_all <- sort(unique(L$cls))
  sh <- matrix(100 / length(cls_all), length(seats), length(cls_all), dimnames = list(seats, cls_all)); psd <- sh * 0 + 5
  cat(sprintf("NBHO2 %s: ref %s, history %s; %d seats; history covers %.1f%% of ref ordinary votes (two swings %.1f%%)\n",
              tg, js[i - 1], paste(js[(i - 2):max(1, i - 3)], collapse = ","), length(seats), 100 * cv[["one"]], 100 * cv[["two"]]))
  for (fr in fracs) {
    run <- function(b) night_booth_update(sh, psd, fr, live, ref, gap_k = 5, cand_ref = "copy", keep_proj = TRUE, booth_knn = knn, booth_hist = b)$proj_detail
    pb <- run(NULL); pa <- run(bh)
    X <- merge(pb[, list(seat, cls, pb = proj, cs = counted_share)], pa[, list(seat, cls, pa = proj)], by = c("seat", "cls"))
    X <- merge(X, fin[, list(seat = district, cls, final)], by = c("seat", "cls"), all.x = TRUE); X[is.na(final), final := 0]
    rows[[length(rows) + 1]] <- X[, `:=`(pair = tg, frac = fr)]
  }
  cat(sprintf("NBHO3 %s done in %.0f s\n", tg, proc.time()[["elapsed"]] - t0))
}
if (score_only) R <- fread(out) else { R <- rbindlist(rows); fwrite(R, out) }
bad <- !is.finite(R$pb) | !is.finite(R$pa)
if (any(bad)) cat(sprintf("NBHO4 %d cells with a non-finite projection left out (base NaN %d, arm NaN %d): %s\n", sum(bad), sum(!is.finite(R$pb)),
                          sum(!is.finite(R$pa)), paste(unique(paste(R$pair[bad], R$seat[bad])), collapse = ", ")))
R <- R[!bad]
R[, `:=`(eb = pb - final, ea = pa - final, jur = sub("[0-9]{4}$", "", pair), cl = paste(pair, seat))]
sc <- function(D) { S <- D[, list(d = sum(ea^2 - eb^2), n = .N, b2 = sum(eb^2)), by = "cl"]; dm <- sum(S$d) / sum(S$n)
  data.table(cells = nrow(D), seats = nrow(S), rmse_base = sqrt(sum(S$b2) / sum(S$n)), rmse_arm = sqrt((sum(S$b2) + sum(S$d)) / sum(S$n)),
             dmse = dm, se = sqrt(sum((S$d - dm * S$n)^2)) / sum(S$n)) }
P <- rbind(sc(R)[, scope := "POOLED"], R[, sc(.SD), by = "jur"][, scope := jur][, jur := NULL], R[, sc(.SD), by = "pair"][, scope := pair][, pair := NULL],
           R[, sc(.SD), by = "frac"][, scope := paste("frac", frac)][, frac := NULL], fill = TRUE)
P[, z := dmse / se]; setcolorder(P, "scope")
cat("NBHO4 simulated report order: projection RMSE (points), dmse arm minus base (points^2, negative better), se clustered on seat\n")
print(P[, lapply(.SD, function(z) if (is.numeric(z)) round(z, 4) else z)], nrows = 60)
fwrite(P, sub("[.]csv$", "-summary.csv", out))
