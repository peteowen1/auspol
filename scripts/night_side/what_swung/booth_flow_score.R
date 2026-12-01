# BOOTH-LEVEL FLOW PROJECTION TEST, step 2 of 2 (2 Dec 2026, docs/plans/prereg-booth-flow-projection-2026-12-02.md).
# Hide and predict: at each snapshot, only the counting units SEEN then; predict the seat's final two-candidate share
# from the seen units' preference flows applied to the unseen votes' first preferences (ORACLE: each unit's latest
# first preferences, so only the flow step is tested). Truth: the latest snapshot's by-booth two-candidate count.
#   Rscript scripts/night_side/what_swung/booth_flow_score.R <parse_dir> [design=pages|masked] [plant=0|1]
#   design pages : seen = units whose by-booth two-candidate count has votes at the snapshot (as published)
#   design masked: seen = units whose first preferences are 90%+ of their latest total at the snapshot (the order the
#                  count reached them); a seen unit's flow is its latest two-candidate count (the 2CP pages were frozen
#                  from 7:48pm 28 Nov to 30 Nov, so this replays the count as if they had kept pace)
#   plant=1 (dry run): +0.10 flow to the first-named finalist on postal votes in every second seat, in seen and truth.
# Arms: M (shipped formula: one flow, type offsets mixed over the counted units, applied to the seat's final first
# preferences), A0 (one seat flow on every unseen vote), A1 (A0 by vote type: seat election-day flow + cross-seat type
# offset, as .night_type_offsets), B (A1 + the seat's own type gap, partial-pooled), C (A1 + neighbour residual for
# unseen election-day booths, kernel on this year's first-preference profile, shrunk), D (B + C). Codes BFS0-BFS9.
suppressMessages(library(data.table))
a <- commandArgs(trailingOnly = TRUE)
dir <- a[1]; design <- if (length(a) >= 2) a[2] else "pages"; plant <- length(a) >= 3 && a[3] == "1"
stopifnot(design %in% c("pages", "masked"))
stamps <- sort(sub("^fp-(.*)\\.csv$", "\\1", list.files(dir, pattern = "^fp-.*csv$")))
LAST <- tail(stamps, 1); stamps_t <- head(stamps, -1)
cat(sprintf("BFS0 design %s | plant %s | truth %s | snapshots %s\n", design, plant, LAST, paste(stamps_t, collapse = ", ")))

rd_fp <- function(st) { x <- fread(file.path(dir, paste0("fp-", st, ".csv")), showProgress = FALSE)
  x[, list(v = sum(votes)), by = list(district, unit = paste(booth_type, booth, sep = "|"), type = booth_type, cls)] }
rd_tc <- function(st) { x <- fread(file.path(dir, paste0("tcp-", st, ".csv")), showProgress = FALSE)
  x[, list(v = sum(votes)), by = list(district, unit = paste(vote_type, booth, sep = "|"), type = vote_type, cls)] }

FL <- rd_fp(LAST); TL <- rd_tc(LAST)
# final pair per seat: the two classes of the latest two-candidate count
PR <- TL[v > 0, list(v = sum(v)), by = list(district, cls)][order(district, -v)]
PR <- PR[, list(n = .N, a = sort(cls[1:2])[1], b = sort(cls[1:2])[2]), by = district]
bad_pair <- PR[n != 2]$district
PR <- PR[n == 2 & a != b]
cat(sprintf("BFS1 seats with a final pair: %d (dropped, not exactly two classes: %s)\n", nrow(PR), paste(bad_pair, collapse = ", ")))

unit_fp <- function(F) {  # per unit: fa, fb, fv for the seat's final pair
  F <- merge(F, PR[, list(district, a, b)], by = "district")
  F[, list(fa = sum(v[cls == a]), fb = sum(v[cls == b]), fv = sum(v)), by = list(district, unit, type)] }
unit_tc <- function(Tt) { Tt <- merge(Tt, PR[, list(district, a, b)], by = "district")
  Tt[, list(ta = sum(v[cls == a]), tv = sum(v), ncls = uniqueN(cls[v > 0]), pair_ok = all(cls[v > 0] %in% c(a[1], b[1]))), by = list(district, unit, type)] }
UL <- merge(unit_fp(FL), unit_tc(TL), by = c("district", "unit", "type"))
UL <- UL[tv > 0 & fv > 0]; UL[, ta := as.numeric(ta)]
if (plant) {   # postal and early (postal piles are rarely 90% done before the end, so early carries the masked dry run)
  pl_seats <- PR$district[seq(2, nrow(PR), 2)]
  UL[district %in% pl_seats & type %in% c("postal", "early"), ta := pmin(tv, ta + 0.10 * (fv - fa - fb) * tv / fv)]
  cat(sprintf("BFS1 PLANTED +0.10 postal and early flow in %d seats (%d units)\n", length(pl_seats), nrow(UL[district %in% pl_seats & type %in% c("postal", "early")])))
}
UL[, s := ta / tv]                     # unit's final 2CP share of a; truth scales it to the unit's first preferences (NTS5)
TRUTH <- UL[, list(truth = sum(s * fv) / sum(fv), final_votes = sum(fv)), by = district]
# first-preference profile of each unit (shares of every class, latest), for the neighbour kernel
PROF <- FL[unit %in% UL$unit][, sh := v / sum(v), by = list(district, unit)][, list(district, unit, cls, sh)]

# --- cross-seat vote-type offsets (.night_type_offsets, from the seen units only) ---
type_offsets <- function(S) {   # S: seen units with district, type, f, n
  g <- S[, list(f = sum(n * f) / sum(n), n = sum(n)), by = list(district, type)]
  o <- g[type == "ordinary", list(district, f_o = f, n_o = n)]
  D <- merge(g[type != "ordinary" & n >= 50], o, by = "district")
  if (!nrow(D)) return(data.table(pair = character(), type = character(), delta = numeric()))
  D <- merge(D, PR[, list(district, pair = paste(a, b, sep = "|"))], by = "district")
  D[, `:=`(d = f - f_o, se2 = 0.25 / n + 0.25 / n_o)]; D <- D[is.finite(d)]
  rbindlist(lapply(unique(D$type), function(ty) { x <- D[type == ty]
    tau2 <- if (nrow(x) >= 3) max(0, var(x$d) - mean(x$se2)) else 0
    w <- 1 / (tau2 + x$se2); mu <- sum(w * x$d) / sum(w)
    pm <- x[, list(mp = sum(d / (tau2 + se2)) / sum(1 / (tau2 + se2)), vp = 1 / sum(1 / (tau2 + se2))), by = pair]
    t2p <- if (nrow(pm) >= 2) max(0, var(pm$mp) - mean(pm$vp)) else 0; if (!is.finite(t2p)) t2p <- 0
    sw <- if (t2p > 0) t2p / (t2p + pm$vp) else rep(0, nrow(pm))
    data.table(pair = pm$pair, type = ty, delta = mu + sw * (pm$mp - mu)) }))
}

score_one <- function(st) {
  if (design == "pages") {
    Ft <- unit_fp(rd_fp(st)); Tt <- unit_tc(rd_tc(st))
    Tt <- Tt[tv > 0]
    pair_bad <- unique(Tt[pair_ok == FALSE]$district)
    X <- merge(UL[, list(district, unit, type, faL = fa, fbL = fb, fvL = fv)], Tt[, list(district, unit, ta_t = ta, tv_t = tv)], by = c("district", "unit"), all.x = TRUE)
    X <- merge(X, Ft[, list(district, unit, fa_t = fa, fb_t = fb, fv_t = fv)], by = c("district", "unit"), all.x = TRUE)
    for (k in c("ta_t", "tv_t", "fa_t", "fb_t", "fv_t")) set(X, which(is.na(X[[k]])), k, 0)
    X <- X[!district %in% pair_bad]
    # seen batch: tv_t two-candidate votes; its first preferences = the unit's at t scaled to tv_t (NTS5)
    X[, sc := ifelse(fv_t > 0, pmin(1, tv_t / fv_t), 0)]
    X[, b := pmin(tv_t, fvL)]
    S <- X[tv_t > 0 & fv_t > 0]
    S[, f := (ta_t / tv_t - fa_t / fv_t) / ((fv_t - fa_t - fb_t) / fv_t)]; S[, n := tv_t * (fv_t - fa_t - fb_t) / fv_t]
    S[, seen_a := ta_t / tv_t * b]
    S[!(n > 0) | !is.finite(f), `:=`(f = 0, n = 0)]   # no other votes: counted, but says nothing about the flow
    # unseen votes: the growth of seen units and every unseen unit, first preferences = latest minus the seen batch's
    # (the seen batch's first preferences: the unit's composition at t, times the batch's b votes)
    U <- X[, list(district, unit, type, ga = pmax(0, faL - ifelse(tv_t > 0 & fv_t > 0, fa_t * b / fv_t, 0)),
                  gb = pmax(0, fbL - ifelse(tv_t > 0 & fv_t > 0, fb_t * b / fv_t, 0)), gv = fvL - b)]
    U[, `:=`(ga = pmin(ga, gv), gb = pmin(gb, gv))]
    mixF <- Ft[fv > 0]   # units with first preferences counted at t (the shipped formula mixes over these)
  } else {
    Ft <- unit_fp(rd_fp(st)); pair_bad <- character()
    X <- merge(UL, Ft[, list(district, unit, fv_t = fv)], by = c("district", "unit"), all.x = TRUE); X[is.na(fv_t), fv_t := 0]
    X[, seen := fv_t >= 0.9 * fv]
    S <- X[seen == TRUE]
    S[, f := (s - fa / fv) / ((fv - fa - fb) / fv)]; S[, n := tv * (fv - fa - fb) / fv]; S[, seen_a := s * fv]; S[, b := fv]
    S[!(n > 0) | !is.finite(f), `:=`(f = 0, n = 0)]
    U <- X[seen == FALSE, list(district, unit, type, ga = fa, gb = fb, gv = fv)]
    mixF <- X[seen == TRUE, list(district, unit, type, fa, fb, fv)]
  }
  U[, rst := pmax(0, gv - ga - gb)]
  off <- type_offsets(S)
  dl <- function(pk, ty) { z <- off$delta[off$pair == pk & off$type == ty]; if (length(z)) z[1] else 0 }
  # between-seat spread of each type's own gap around A1's offset (for B), as-at
  out <- list(); Bg <- list()
  seats <- intersect(unique(S$district), TRUTH$district)
  for (sd in seats) {
    pk <- paste(PR[district == sd]$a, PR[district == sd]$b, sep = "|")
    s1 <- S[district == sd]; u1 <- U[district == sd & gv > 0]
    if (!(sum(s1$n) > 0)) next
    s1[, dd := vapply(type, function(ty) if (ty == "ordinary") 0 else dl(pk, ty), 0)]
    f0 <- sum(s1$n * s1$f) / sum(s1$n)
    f_ord <- sum(s1$n * (s1$f - s1$dd)) / sum(s1$n)
    g <- s1[, list(f = sum(n * f) / sum(n), n = sum(n)), by = type]
    if ("ordinary" %in% g$type) { no <- g[type == "ordinary"]$n
      for (k in which(g$type != "ordinary")) Bg[[length(Bg) + 1]] <- data.table(district = sd, type = g$type[k],
        e = g$f[k] - f_ord - dl(pk, g$type[k]), se2 = 0.25 / g$n[k] + 0.25 / no, own_gap = g$f[k] - f_ord) }
    out[[sd]] <- list(pk = pk, s1 = s1, u1 = u1, f0 = f0, f_ord = f_ord)
  }
  BG <- if (length(Bg)) rbindlist(Bg) else data.table(district = character(), type = character(), e = numeric(), se2 = numeric(), own_gap = numeric())
  tauB <- if (nrow(BG)) BG[, list(tau2 = if (.N >= 3) max(0, var(e) - mean(se2)) else 0), by = type] else data.table(type = character(), tau2 = numeric())
  res <- list()
  for (sd in names(out)) {
    o <- out[[sd]]; s1 <- o$s1; u1 <- o$u1; pk <- o$pk
    seen_a <- sum(s1$seen_a); tot <- TRUTH[district == sd]$final_votes
    # M: the shipped formula (one flow, offsets mixed over counted units' type mix, applied to the seat's final FP)
    mx <- mixF[district == sd, list(rs = sum(fv - fa - fb)), by = type][rs > 0]
    fM <- if (nrow(mx)) o$f_ord + sum(mx$rs * vapply(mx$type, function(ty) if (ty == "ordinary") 0 else dl(pk, ty), 0)) / sum(mx$rs) else o$f0
    UF <- UL[district == sd]
    pM <- (sum(UF$fa / UF$fv * UF$fv) + min(1, max(0, fM)) * sum(UF$fv - UF$fa - UF$fb)) / sum(UF$fv)
    # per unseen vote flows
    fA0 <- rep(o$f0, nrow(u1))
    fA1 <- o$f_ord + vapply(u1$type, function(ty) if (ty == "ordinary") 0 else dl(pk, ty), 0)
    gB <- vapply(u1$type, function(ty) { if (ty == "ordinary") return(0)
      d0 <- dl(pk, ty); own <- BG[district == sd & type == ty]; if (!nrow(own)) return(d0)
      t2 <- tauB[type == ty]$tau2; if (!length(t2) || !is.finite(t2[1])) t2 <- 0
      if (!is.finite(own$own_gap[1]) || !is.finite(own$se2[1])) return(d0)
      w <- if (t2 > 0) t2 / (t2 + own$se2[1]) else 0; d0 + w * (own$own_gap[1] - d0) }, 0)
    fB <- o$f_ord + gB
    if (identical(Sys.getenv("BFS_DEBUG"), sd)) {
      cat(sprintf("BFS8 %s %s: f0 %.3f f_ord %.3f | seen by type: %s\n", st, sd, o$f0, o$f_ord,
                  paste(s1[, list(f = sum(n * f) / sum(n), n = round(sum(n))), by = type][, sprintf("%s f %.3f n %d", type, f, n)], collapse = "; ")))
      cat("BFS8 own gaps:\n"); print(BG[district == sd]); print(tauB)
      cat("BFS8 unseen:\n"); print(data.table(unit = u1$unit, type = u1$type, rst = round(u1$rst), fA1 = round(fA1, 3), fB = round(fB, 3), rC = round(rC, 3)))
    }
    # C: neighbour residual for unseen election-day booths
    rC <- rep(0, nrow(u1)); so <- s1[type == "ordinary" & n > 0]
    if (nrow(so) >= 2 && any(u1$type == "ordinary")) {
      so[, r := f - o$f_ord]; so[, s2 := pmin(pmax(f, 0.02), 0.98) * (1 - pmin(pmax(f, 0.02), 0.98)) / pmax(n, 1)]
      wv <- so$n / sum(so$n); tau2 <- max(0, sum(wv * (so$r - sum(wv * so$r))^2) - sum(wv * so$s2))
      if (tau2 > 0) {
        P <- dcast(PROF[district == sd & unit %in% c(so$unit, u1$unit[u1$type == "ordinary"])], unit ~ cls, value.var = "sh", fill = 0)
        pm <- as.matrix(P[, -1]); rownames(pm) <- P$unit
        uu <- u1$unit[u1$type == "ordinary"]; uu <- uu[uu %in% rownames(pm)]; jj <- so$unit[so$unit %in% rownames(pm)]
        if (length(uu) && length(jj) >= 2) {
          so2 <- so[match(jj, unit)]
          D2 <- matrix(0, length(uu), length(jj)); for (c0 in colnames(pm)) D2 <- D2 + outer(100 * pm[uu, c0], 100 * pm[jj, c0], "-")^2
          K <- exp(-D2 / (2 * 10^2)) * matrix(so2$n, length(uu), length(jj), byrow = TRUE)
          rs <- rowSums(K); rb <- as.vector(K %*% so2$r) / pmax(rs, 1e-9); vb <- as.vector((K^2) %*% so2$s2) / pmax(rs, 1e-9)^2
          sh <- tau2 / (tau2 + vb); rh <- ifelse(rs > 1e-6, rb * sh, 0)
          rC[match(uu, u1$unit)] <- rh
        }
      }
    }
    pr <- function(f) (seen_a + sum(u1$ga + pmin(1, pmax(0, f)) * u1$rst)) / tot
    cnt <- sum(s1$b) / tot
    tr <- TRUTH[district == sd]$truth
    res[[sd]] <- data.table(stamp = st, district = sd, pair = pk, counted = cnt, unseen_votes = tot - sum(s1$b), final_votes = tot,
      n_seen = nrow(s1), n_unseen_ord = sum(u1$type == "ordinary"), truth = tr,
      M = pM, A0 = pr(fA0), A1 = pr(fA1), B = pr(fB), C = pr(fA1 + rC), D = pr(fB + rC),
      chB = if (nrow(u1)) sum(abs(fB - fA1) * u1$rst) / max(sum(u1$rst), 1) else 0,
      chC = if (nrow(u1)) sum(abs(rC) * u1$rst) / max(sum(u1$rst), 1) else 0)
  }
  r <- rbindlist(res)
  cat(sprintf("BFS2 %s: %d seat(s) scored, %d dropped for a different counted pair; offsets %s; mean |B-A1| flow %.4f, |C-A1| %.4f (unseen-vote weighted)\n",
              st, nrow(r), length(pair_bad), if (nrow(off)) paste(off[, sprintf("%s %s %+.3f", type, pair, delta)][1:min(4, nrow(off))], collapse = "; ") else "none",
              if (nrow(r)) weighted.mean(r$chB, r$unseen_votes + 1) else NA, if (nrow(r)) weighted.mean(r$chC, r$unseen_votes + 1) else NA))
  r
}
R <- rbindlist(lapply(stamps_t, score_one))
R <- R[counted < 0.999]   # nothing to predict once every vote is seen
arms <- c("M", "A0", "A1", "B", "C", "D")
for (k in arms) R[, paste0("e_", k) := 100 * (get(k) - truth)]
R[, bin := cut(100 * counted, c(-Inf, 30, 60, 85, Inf), labels = c("<30", "30-60", "60-85", "85+"), right = FALSE)]
out_f <- file.path(dir, sprintf("score-%s%s.csv", design, if (plant) "-plant" else ""))
fwrite(R, out_f)
# clustered SE of a mean (cluster = seat)
cse <- function(x, cl) { n <- length(x); m <- mean(x); s <- tapply(x - m, cl, sum); sqrt(sum(s^2)) / n }
tab <- function(R) {
  rows <- lapply(c(levels(R$bin), "pooled"), function(bb) { x <- if (bb == "pooled") R else R[bin == bb]
    if (!nrow(x)) return(NULL)
    o <- data.table(bin = bb, seats = uniqueN(x$district), seat_snaps = nrow(x), unseen_votes = sum(x$unseen_votes))
    for (k in arms) o[, paste0("MAE_", k) := round(mean(abs(x[[paste0("e_", k)]])), 3)]
    for (k in setdiff(arms, BASE)) { dd <- abs(x[[paste0("e_", k)]]) - abs(x[[paste0("e_", BASE)]])
      o[, paste0("d_", k) := sprintf("%+.3f (%.3f)", mean(dd), cse(dd, x$district))] }
    o })
  rbindlist(rows)
}
# Baseline M, the shipped formula (prereg amendment 1: A1 turned out not to be what ships)
BASE <- "M"
cat("BFS3 MAE of the seat's final two-candidate share (points, lower is better); d_X = mean paired |error| difference, arm X minus M (shipped), (SE clustered on seat); negative = arm better\n")
TB <- tab(R); fwrite(TB, sub("\\.csv$", "-table.csv", out_f))
print(TB[, c("bin", "seats", "seat_snaps", "unseen_votes", paste0("MAE_", arms)), with = FALSE])
print(TB[, c("bin", paste0("d_", setdiff(arms, BASE))), with = FALSE])
if (plant) { pl <- R[district %in% pl_seats]
  cat("BFS6 planted seats only, MAE:", paste(sprintf("%s %.3f", arms, sapply(arms, function(k) mean(abs(pl[[paste0("e_", k)]])))), collapse = "; "), "\n") }
cat("BFS4 seat-snapshots by snapshot:\n"); print(R[, list(seats = .N, median_counted = round(median(counted), 3), unseen_votes = sum(unseen_votes)), by = stamp])
# leave one seat out: does each arm's pooled gain over A1 keep its sign without any single seat?
for (k in c("A0", "A1", "B", "C", "D")) { dd <- abs(R[[paste0("e_", k)]]) - abs(R$e_M)
  lo <- vapply(unique(R$district), function(sd) mean(dd[R$district != sd]), 0)
  cat(sprintf("BFS5 %s leave-one-seat-out pooled difference vs M: range %+.4f to %+.4f (full %+.4f)\n", k, min(lo), max(lo), mean(dd))) }
cat("BFS9 written", out_f, "\n")
