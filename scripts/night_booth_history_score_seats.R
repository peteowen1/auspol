# LANE E TIER 2 SCORE (docs/plans/prereg-night-booth-history-2026-12-01.md): seat-winner log loss at the count checkpoints,
# base vs arm, from night_replay_vec.R / night_replay_feed.R runs (same seeds, same flags but --booth-hist).
#
#   Rscript scripts/night_booth_history_score_seats.R --dir=<replay out dir> --base=<label> --arm=<label> --tier1=<tier-1 base dir>
#
# Each seat's checkpoint time (10%, 25%, 50% counted) is the FIRST tier-1 snapshot whose true counted share reaches it (the
# tier-1 base extraction, night-proj-errors-<night>.csv), so the same seat-times as the projection score. Log loss of the
# declared winner's probability (output/published-predictions.csv won), floored at 1e-6 as the replays' own summaries.
# dLL = arm minus base, SE clustered on seat. Check codes NBHT1-NBHT3.
# Also the two-candidate share: the replay's posterior share of `a` in the counted pair (<night>-<label>-tcp.csv, post_a)
# against the declared final two-candidate share of that class in output/booths/<night>-booth-tcp.csv, where the counted
# pair's classes are the declared pair's; at every checkpoint seat-time present in both arms' files.
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
a <- commandArgs(trailingOnly = TRUE)
flag <- function(name, default = NULL) { h <- grep(paste0("^--", name, "="), a, value = TRUE); if (length(h)) sub("^[^=]*=", "", h[1]) else default }
dd <- flag("dir"); lb <- flag("base"); la <- flag("arm"); t1 <- flag("tier1")
nights <- strsplit(flag("nights", "vic2022,fed2022,fed2025"), ",")[[1]]
P <- fread("output/published-predictions.csv", select = c("pair", "seat", "party", "won"))
clock <- function(x) ifelse(grepl("^[0-9]{8}_", x), { h <- as.integer(substr(x, 10, 11)); d <- substr(x, 1, 8)
  sprintf("%02d:%s", ifelse(d > "20221126", 24L + h, h), substr(x, 12, 13)) }, x)
rows <- list(); allrows <- list(); tcprows <- list()
for (n0 in nights) {
  fb <- file.path(dd, sprintf("%s-%s-seats.csv", n0, lb)); fa <- file.path(dd, sprintf("%s-%s-seats.csv", n0, la))
  if (!file.exists(fb) || !file.exists(fa)) { cat(sprintf("NBHT1 %s: replay files missing, skipped\n", n0)); next }
  E <- fread(file.path(t1, sprintf("night-proj-errors-%s.csv", n0)), showProgress = FALSE)[cand_ref == "copy"]
  S <- unique(E[, list(time = clock(time), seat, cs = true_cs)])[order(seat, time)]
  CP <- rbindlist(lapply(c(0.10, 0.25, 0.50), function(c0) S[S$cs >= c0, list(time = time[1]), by = "seat"][, cp := c0]))
  W <- P[P$pair == n0 & P$won == TRUE, list(seat, party)]
  get_p <- function(f) { X <- fread(f, showProgress = FALSE); X[, time := clock(as.character(time))]
    m <- merge(merge(CP, W, by = "seat"), X[, list(seat, party, time, prob)], by = c("seat", "party", "time"), all.x = TRUE)
    m[is.na(prob), prob := 0]; m }
  B <- get_p(fb); A <- get_p(fa)
  if (any(!B$time %in% unique(fread(fb, select = "time")[, clock(as.character(time))]))) cat(sprintf("NBHT1 %s: some checkpoint times are not in the replay (prob 0 there)\n", n0))
  X <- merge(B[, list(seat, cp, time, pb = prob)], A[, list(seat, cp, pa = prob)], by = c("seat", "cp"))
  rows[[n0]] <- X[, `:=`(night = n0, llb = -log(pmax(pb, 1e-6)), lla = -log(pmax(pa, 1e-6)))]
  # reported beside it: every seat at every replayed snapshot (the replay summaries' own log loss), cp = the clock time
  allp <- function(f) { Z <- fread(f, showProgress = FALSE); Z[, time := clock(as.character(time))]
    m <- merge(CJ(seat = W$seat, time = unique(Z$time)), W, by = "seat"); m <- merge(m, Z[, list(seat, party, time, prob)], by = c("seat", "party", "time"), all.x = TRUE)
    m[is.na(prob), prob := 0]; m }
  AB <- allp(fb); AA <- allp(fa)
  XA <- merge(AB[, list(seat, time, pb = prob)], AA[, list(seat, time, pa = prob)], by = c("seat", "time"))
  tb <- file.path(dd, sprintf("%s-%s-tcp.csv", n0, lb)); ta <- file.path(dd, sprintf("%s-%s-tcp.csv", n0, la))
  tf <- file.path("output", "booths", sprintf("%s-booth-tcp.csv", n0))
  if (file.exists(tb) && file.exists(ta) && file.exists(tf)) {
    TT <- fread(tf, showProgress = FALSE); TT[, cls := classify_party(party_raw, code = party_raw)]
    TT <- TT[, list(v = sum(votes, na.rm = TRUE)), by = list(seat = district, cls)][, fin := v / sum(v), by = "seat"]
    two <- TT[, list(ok = .N == 2L), by = "seat"]; TT <- TT[TT$seat %in% two$seat[two$ok]]
    rd2 <- function(f) { Z <- fread(f, showProgress = FALSE); Z[, time := clock(as.character(time))]; Z[, list(seat, a, b, time, post_a)] }
    TB <- rd2(tb); TA <- rd2(ta)
    Y <- merge(merge(CP, TB, by = c("seat", "time")), TA[, list(seat, a, b, time, post_a_arm = post_a)], by = c("seat", "a", "b", "time"))
    Y <- merge(Y, TT[, list(seat, a = cls, fin_a = fin)], by = c("seat", "a"))
    Y <- merge(Y, TT[, list(seat, b = cls, fin_b = fin)], by = c("seat", "b"))
    tcprows[[n0]] <- Y[, list(night = n0, seat, cp, eb = 100 * (post_a - fin_a), ea = 100 * (post_a_arm - fin_a))]
  } else cat(sprintf("NBHT1 %s: two-candidate files missing, two-candidate share not scored\n", n0))
  allrows[[n0]] <- XA[, list(seat, cp = time, time, pb, pa, night = n0, llb = -log(pmax(pb, 1e-6)), lla = -log(pmax(pa, 1e-6)))]
}
X <- rbindlist(rows); X[, cl := paste(night, seat)]
sc <- function(D) { S <- D[, list(d = sum(lla - llb), n = .N, b = sum(llb)), by = "cl"]; dm <- sum(S$d) / sum(S$n)
  data.table(cells = nrow(D), seats = nrow(S), ll_base = sum(S$b) / sum(S$n), ll_arm = (sum(S$b) + sum(S$d)) / sum(S$n), dll = dm,
             se = sqrt(sum((S$d - dm * S$n)^2)) / sum(S$n), right_base = sum(D$pb > 0.5), right_arm = sum(D$pa > 0.5)) }
R <- rbind(sc(X)[, scope := "POOLED (guard)"], X[, sc(.SD), by = "night"][, scope := night][, night := NULL],
           X[, sc(.SD), by = "cp"][, scope := paste("checkpoint", cp)][, cp := NULL], fill = TRUE)
XA <- rbindlist(allrows); XA[, cl := paste(night, seat)]
R <- rbind(R, sc(XA)[, scope := "every seat, every snapshot (reported)"], XA[, sc(.SD), by = "night"][, scope := paste("every snapshot", night)][, night := NULL], fill = TRUE)
R[, z := dll / se]; setcolorder(R, "scope")
cat("NBHT2 seat-winner log loss at the checkpoints (lower is better); dll = arm minus base, se clustered on seat; right = seats with the winner above 0.5\n")
print(R[, lapply(.SD, function(z) if (is.numeric(z)) round(z, 4) else z)])
TC <- rbindlist(tcprows)
if (nrow(TC)) {
  TC[, cl := paste(night, seat)]
  tsc <- function(D) { S <- D[, list(d = sum(ea^2 - eb^2), n = .N, b2 = sum(eb^2)), by = "cl"]; dm <- sum(S$d) / sum(S$n)
    data.table(cells = nrow(D), seats = nrow(S), rmse_base = sqrt(sum(S$b2) / sum(S$n)), rmse_arm = sqrt((sum(S$b2) + sum(S$d)) / sum(S$n)),
               dmse = dm, se = sqrt(sum((S$d - dm * S$n)^2)) / sum(S$n)) }
  RT <- rbind(tsc(TC)[, scope := "POOLED"], TC[, tsc(.SD), by = "night"][, scope := night][, night := NULL],
              TC[, tsc(.SD), by = "cp"][, scope := paste("checkpoint", cp)][, cp := NULL], fill = TRUE)
  RT[, z := dmse / se]; setcolorder(RT, "scope")
  cat("NBHT4 two-candidate share of the declared pair at the checkpoints (points; seats with a counted pair equal by class to the declared one); dmse arm minus base, points^2\n")
  print(RT[, lapply(.SD, function(z) if (is.numeric(z)) round(z, 4) else z)])
}
M <- X[, list(d = sum(lla - llb)), by = c("night", "seat")][order(d)]
cat("NBHT3 most helped:", paste(sprintf("%s %s %.3f", M$night, M$seat, M$d)[1:min(5, nrow(M))], collapse = "; "), "\n")
cat("NBHT3 most hurt:", paste(sprintf("%s %s %+.3f", rev(M$night), rev(M$seat), rev(M$d))[1:min(5, nrow(M))], collapse = "; "), "\n")
