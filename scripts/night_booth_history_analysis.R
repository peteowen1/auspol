# LANE E QUESTIONS 1 AND 2 (docs/plans/prereg-night-booth-history-2026-12-01.md): booth swing persistence and vote-type
# gaps over every booth set we hold, time-forward.
#
#   Rscript scripts/night_booth_history_analysis.R --hist=<dir from night_booth_history_prep.R> --out=<dir>
#
# Q1. For each jurisdiction, consecutive elections (a -> b): ordinary booths of b matched to a (match_booth_units()),
#     class shares s (fraction of the booth's votes), swing d = s_b - s_a for every class standing in the seat at both.
#     Vote-weighted (b's booth votes) decomposition of sum(w d^2) into state (the state swing), seat (seat swing minus
#     state) and booth (e = d minus the seat swing). Persistence: e at (a -> b) against the same booth's e at the swing
#     before (lag 1) and the one before that (lag 2), and against its level deviation at a (x = s_a minus the seat's
#     matched mean at a; lane A1's term, reported only). Time-forward held-out: every swing set is scored with a slope
#     fitted on the sets whose later election is EARLIER by date; MSE of e vs predicting 0 (uniform seat swing).
# Q2. Per pair and seat: each non-ordinary type's swing minus the seat's ordinary swing (matched ordinary booths), by
#     class, weighted by the type's votes at b. Mean gap by jurisdiction, pair, type, class; stability across pairs.
# Writes <out>/q1-*.csv, <out>/q2-*.csv, <out>/booth-resid.csv (every booth residual: the history the arm reads) and
# <out>/rho-timeforward.csv. Check codes NBHA1-NBHA9.
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
a <- commandArgs(trailingOnly = TRUE)
flag <- function(name, default = NULL) { h <- grep(paste0("^--", name, "="), a, value = TRUE); if (length(h)) sub("^[^=]*=", "", h[1]) else default }
hist_dir <- flag("hist"); out_dir <- flag("out")
if (is.null(hist_dir) || is.null(out_dir)) stop("NBHA1! --hist=<dir> and --out=<dir> are required")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

files <- list.files(hist_dir, pattern = "^[a-z]+[0-9]{4}[.]csv$", full.names = TRUE)
els <- sub("[.]csv$", "", basename(files))
ed <- election_dates(els); EL <- data.table(election = els, jur = sub("[0-9]{4}$", "", els), date = as.Date(unname(ed[els])), f = files)
stopifnot(!anyNA(EL$date))
setorder(EL, jur, date)
cat(sprintf("NBHA1 %d booth sets: %s\n", nrow(EL), paste(EL$election, collapse = " ")))

grp <- function(x) ifelse(grepl("^OTH", x), "OTH", x)
load_set <- function(f) {
  X <- fread(f, showProgress = FALSE)
  X[, cls := grp(cls)]
  X[, unit := ifelse(booth_type == "ordinary", booth, booth_type)]
  X[, list(v = sum(votes)), by = c("district", "unit", "booth_type", "cls")]
}
SETS <- lapply(setNames(EL$f, EL$election), load_set)

# ---- Q1: booth swings per consecutive pair ---------------------------------------------------------------------------
pair_swings <- function(el_a, el_b) {
  A <- SETS[[el_a]][booth_type == "ordinary"]; B <- SETS[[el_b]][booth_type == "ordinary"]
  M <- match_booth_units(unique(B[, list(district, unit, booth_type)]), unique(A[, list(district, unit, booth_type)]))
  ta <- A[, list(ta = sum(v)), by = c("district", "unit")]; tb <- B[, list(tb = sum(v)), by = c("district", "unit")]
  sa_ <- merge(A, ta, by = c("district", "unit"))[ta > 0, list(ref_district = district, ref_unit = unit, cls, s_a = v / ta)]
  sb_ <- merge(B, tb, by = c("district", "unit"))[tb > 0, list(district, unit, cls, s_b = v / tb, w = tb)]
  # per LIVE unit: its classes at b and its matched reference unit's classes at a (one reference unit can match two live
  # units through the statewide-unique-name rule, so the reference side is joined per live unit, not per reference unit)
  wt <- unique(merge(unique(sb_[, list(district, unit, w)]), M[, list(district, unit, ref_district, ref_unit)], by = c("district", "unit")))
  LA <- merge(wt[, list(district, unit, ref_district, ref_unit)], sa_, by = c("ref_district", "ref_unit"), allow.cartesian = TRUE)
  LB <- merge(sb_[, list(district, unit, cls, s_b)], wt[, list(district, unit)], by = c("district", "unit"))
  G <- merge(LA[, list(district, unit, cls, s_a)], LB, by = c("district", "unit", "cls"), all = TRUE)
  G <- merge(G, wt, by = c("district", "unit"))
  G[is.na(s_a), s_a := 0]; G[is.na(s_b), s_b := 0]
  both <- G[, list(at_a = sum(s_a) > 0, at_b = sum(s_b) > 0), by = c("district", "cls")][at_a & at_b]
  G <- merge(G, both[, list(district, cls)], by = c("district", "cls"))
  G[, dsw := s_b - s_a]
  G[, st_sw := sum(w * dsw) / sum(w), by = "cls"]
  G[, seat_sw := sum(w * dsw) / sum(w), by = c("district", "cls")]
  G[, seat_sa := sum(w * s_a) / sum(w), by = c("district", "cls")]
  G[, `:=`(e = dsw - seat_sw, x = s_a - seat_sa, n_seat_booths = .N)]
  G[, `:=`(from = el_a, to = el_b)]
  G
}
PAIRS <- EL[, list(from = election[-.N], to = election[-1]), by = "jur"]
SW <- rbindlist(lapply(seq_len(nrow(PAIRS)), function(i) pair_swings(PAIRS$from[i], PAIRS$to[i])))
SW[, `:=`(date_to = EL$date[match(to, EL$election)], jur = sub("[0-9]{4}$", "", to))]
cat(sprintf("NBHA2 %d booth-class swings over %d pairs, %d booths\n", nrow(SW), uniqueN(SW[, paste(from, to)]), uniqueN(SW[, paste(to, district, unit)])))
fwrite(SW[, list(from, to, district, unit, ref_district, ref_unit, cls, w, s_a, s_b, dsw, seat_sw, st_sw, e, x)], file.path(out_dir, "booth-resid.csv"))

# matched-booth coverage per pair: share of b's ordinary votes matched to an a booth
COV <- rbindlist(lapply(seq_len(nrow(PAIRS)), function(i) {
  B <- SETS[[PAIRS$to[i]]][booth_type == "ordinary"]
  mt <- unique(SW[SW$to == PAIRS$to[i], list(district, unit, w)])
  data.table(jur = PAIRS$jur[i], pair = paste(PAIRS$from[i], PAIRS$to[i], sep = "->"), ord_votes_matched = round(100 * sum(mt$w) / sum(B$v), 1),
             booths_matched = nrow(mt), seats = uniqueN(mt$district))
}))
cat("NBHA2 matched ordinary votes by pair (percent of the later election's ordinary votes):\n"); print(COV, nrows = 60)
fwrite(COV, file.path(out_dir, "q1-coverage.csv"))

# variance decomposition: shares of sum(w d^2) (state, seat, booth), by jurisdiction and class
DEC <- SW[, list(ss_state = sum(w * st_sw^2), ss_seat = sum(w * (seat_sw - st_sw)^2), ss_booth = sum(w * e^2), ss_tot = sum(w * dsw^2),
                 n_booths = uniqueN(paste(to, district, unit)), n_seats = uniqueN(paste(to, district)), n_pairs = uniqueN(to)), by = c("jur", "cls")]
DEC[, `:=`(state_pct = round(100 * ss_state / ss_tot, 1), seat_pct = round(100 * ss_seat / ss_tot, 1), booth_pct = round(100 * ss_booth / ss_tot, 1))]
DEC2 <- SW[, list(rms_booth_resid = round(100 * sqrt(sum(w * e^2) / sum(w)), 2), rms_seat_dev = round(100 * sqrt(sum(w * (seat_sw - st_sw)^2) / sum(w)), 2)), by = c("jur", "cls")]
DEC <- merge(DEC, DEC2, by = c("jur", "cls"))
DEC <- DEC[DEC$cls %in% c("ALP", "LNP", "GRN", "ONP", "IND", "OTH")][order(jur, cls)]
cat("NBHA3 decomposition of booth swing (share of vote-weighted sum of squares, percent):\n")
print(DEC[, list(jur, cls, n_pairs, n_seats, n_booths, state_pct, seat_pct, booth_pct, rms_seat_dev, rms_booth_resid)], nrows = 100)
fwrite(DEC, file.path(out_dir, "q1-decomposition.csv"))

# ---- Q1 persistence: link each booth's e to its e at the previous swing (lag 1) and the one before (lag 2) ----------
# The previous swing of booth (to = b, unit u) is the row with to = a and (district, unit) = (ref_district, ref_unit).
prev <- SW[, list(to_p = to, district_p = district, unit_p = unit, cls, e1 = e, rd_p = ref_district, ru_p = ref_unit)]
L1 <- merge(SW, prev, by.x = c("from", "ref_district", "ref_unit", "cls"), by.y = c("to_p", "district_p", "unit_p", "cls"))
prev2 <- SW[, list(to_q = to, district_q = district, unit_q = unit, cls, e2 = e)]
L1[, from2 := PAIRS$from[match(from, PAIRS$to)]]
L2 <- merge(L1, prev2, by.x = c("from2", "rd_p", "ru_p", "cls"), by.y = c("to_q", "district_q", "unit_q", "cls"), all.x = TRUE)
L2 <- L2[L2$cls %in% c("ALP", "LNP", "GRN", "ONP", "IND", "OTH")]
cat(sprintf("NBHA4 lag-1 links: %d booth-class rows (%d booths); with lag 2 as well: %d\n", nrow(L2), uniqueN(L2[, paste(to, district, unit)]), sum(!is.na(L2$e2))))

wls <- function(y, X, w, cl) {   # weighted least squares, no intercept, SE clustered on cl
  X <- as.matrix(X); W <- w / mean(w)
  XtWX <- crossprod(X * W, X); b <- solve(XtWX, crossprod(X * W, y))
  r <- as.vector(y - X %*% b)
  U <- rowsum(X * (W * r), cl); V <- solve(XtWX) %*% crossprod(U) %*% solve(XtWX)
  list(b = as.vector(b), se = sqrt(diag(V)))
}
L2[, `:=`(cl = paste(to, district), rid = .I)]
PER <- rbindlist(lapply(c("ALL", "ALP", "LNP", "GRN", "ONP", "IND", "OTH"), function(k) {
  D <- if (k == "ALL") L2 else L2[L2$cls == k]
  if (nrow(D) < 10) return(NULL)
  f1 <- wls(D$e, D[, list(e1)], D$w, D$cl); fx <- wls(D$e, D[, list(x)], D$w, D$cl)
  D2 <- D[!is.na(D$e2)]
  f2 <- if (nrow(D2) >= 10) wls(D2$e, D2[, list(e1, e2)], D2$w, D2$cl) else list(b = c(NA, NA), se = c(NA, NA))
  data.table(cls = k, n_rows = nrow(D), n_seats = uniqueN(D$cl), rho1 = f1$b, se1 = f1$se, beta_level = fx$b, se_level = fx$se,
             n_rows_lag2 = nrow(D2), lag2_rho1 = f2$b[1], lag2_rho2 = f2$b[2], lag2_se2 = f2$se[2],
             corr_e_e1 = stats::cov.wt(cbind(D$e, D$e1), wt = D$w, cor = TRUE)$cor[1, 2])
}))
cat("NBHA5 in-sample slopes (all pairs; reported only): e_t on e_{t-1}; on level deviation x; e_t on e_{t-1} + e_{t-2}\n")
print(PER[, lapply(.SD, function(z) if (is.numeric(z)) signif(z, 3) else z)])
fwrite(PER, file.path(out_dir, "q1-persistence-insample.csv"))
PJ <- rbindlist(lapply(unique(L2$jur), function(j) { D <- L2[L2$jur == j & L2$cls %in% c("ALP", "LNP", "GRN")]
  if (nrow(D) < 10) return(NULL); f1 <- wls(D$e, D[, list(e1)], D$w, D$cl)
  data.table(jur = j, n_rows = nrow(D), n_seats = uniqueN(D$cl), rho1 = f1$b, se1 = f1$se) }))
cat("NBHA5 lag-1 slope by jurisdiction, ALP + LNP + GRN:\n"); print(PJ)
fwrite(PJ, file.path(out_dir, "q1-persistence-by-jur.csv"))

# ---- Q1 time-forward held-out ---------------------------------------------------------------------------------------
# Per class, rho fitted on rows whose later election is EARLIER by date than the target set's, partial-pooled toward the
# all-class slope: w = tau^2 / (tau^2 + se_c^2), tau^2 = between-class variance of the slopes beyond their sampling variance.
fit_rho <- function(D, lag2 = FALSE) {
  cols <- if (lag2) c("e1", "e2") else "e1"
  if (lag2) D <- D[!is.na(D$e2)]
  if (nrow(D) < 10) return(NULL)
  fa <- wls(D$e, D[, cols, with = FALSE], D$w, D$cl)
  pc <- rbindlist(lapply(c("ALP", "LNP", "GRN", "ONP", "IND", "OTH"), function(k) { Dk <- D[D$cls == k]
    if (nrow(Dk) < 5 || uniqueN(Dk$cl) < 3) return(data.table(cls = k, term = cols, b = fa$b, se = Inf))
    f <- wls(Dk$e, Dk[, cols, with = FALSE], Dk$w, Dk$cl); data.table(cls = k, term = cols, b = f$b, se = f$se) }))
  pc[, b_all := fa$b[match(term, cols)]]
  pc[, tau2 := { ok <- is.finite(se); if (sum(ok) >= 2) max(0, stats::var(b[ok]) - mean(se[ok]^2)) else 0 }, by = "term"]
  pc[, wsh := ifelse(is.finite(se), tau2 / (tau2 + se^2), 0)]
  pc[!is.finite(wsh), wsh := 0]
  pc[, rho := b_all + wsh * (b - b_all)]
  pc[, n_train := nrow(D)]
  pc[]
}
targets <- unique(L2[, list(to, date_to, jur)])[order(date_to)]
HO <- list(); RHO <- list()
for (i in seq_len(nrow(targets))) {
  tg <- targets$to[i]; dt0 <- targets$date_to[i]
  tr <- L2[L2$date_to < dt0]; te <- L2[L2$to == tg]
  for (lg in c(FALSE, TRUE)) {
    r <- fit_rho(tr, lag2 = lg); if (is.null(r)) next
    RHO[[length(RHO) + 1]] <- r[, `:=`(target = tg, lag2 = lg)]
    tt <- if (lg) te[!is.na(te$e2)] else te
    if (!nrow(tt)) next
    p1 <- r[r$term == "e1", list(cls, r1 = rho)]; tt <- merge(tt, p1, by = "cls")
    pred <- tt$r1 * tt$e1
    if (lg) { p2 <- r[r$term == "e2", list(cls, r2 = rho)]; tt <- merge(tt, p2, by = "cls"); pred <- tt$r1 * tt$e1 + tt$r2 * tt$e2 }
    HO[[length(HO) + 1]] <- tt[, list(target = tg, jur, lag2 = lg, cls, cl, rid, w, err0 = e^2, err1 = (e - pred)^2, has_lag2 = !is.na(e2))]
  }
}
HO <- rbindlist(HO); RHO <- rbindlist(RHO)
fwrite(RHO, file.path(out_dir, "rho-timeforward.csv"))
summ_ho <- function(H) {
  S <- H[, list(d = sum(w * (err1 - err0)), w = sum(w), e0 = sum(w * err0)), by = "cl"]
  dm <- sum(S$d) / sum(S$w); se <- sqrt(sum((S$d - dm * S$w)^2)) / sum(S$w)
  data.table(n_rows = nrow(H), n_seats = nrow(S), rmse_uniform = 100 * sqrt(sum(S$e0) / sum(S$w)),
             rmse_model = 100 * sqrt((sum(S$e0) + sum(S$d)) / sum(S$w)), dmse_pts2 = 1e4 * dm, se_pts2 = 1e4 * se)
}
TF <- rbind(HO[, summ_ho(.SD), by = c("lag2")][, scope := "all targets"],
            HO[, summ_ho(.SD), by = c("lag2", "jur")][, scope := "by jurisdiction"], fill = TRUE)
# lag 1 vs lag 2 on the SAME rows (those with both histories)
same <- merge(HO[HO$lag2 == FALSE & HO$has_lag2, list(rid, cl, w, err_l1 = err1, err0)], HO[HO$lag2 == TRUE, list(rid, err_l2 = err1)], by = "rid")
SM <- same[, list(d = sum(w * (err_l2 - err_l1)), w = sum(w), e1 = sum(w * err_l1), e0 = sum(w * err0)), by = "cl"]
dm <- sum(SM$d) / sum(SM$w); sem <- sqrt(sum((SM$d - dm * SM$w)^2)) / sum(SM$w)
cat("NBHA6 time-forward held-out, booth residual (points): RMSE predicting 0 (uniform seat swing) vs the fitted lag model; dMSE = model minus uniform, points^2, negative is better, SE clustered on seat\n")
print(TF[, lapply(.SD, function(z) if (is.numeric(z)) round(z, 4) else z)], nrows = 60)
cat(sprintf("NBHA7 lag 2 vs lag 1 on the same %d rows (%d seats): RMSE lag1 %.4f, lag2 %.4f, dMSE %.5f (SE %.5f) points^2 -> lag 2 %s\n",
            nrow(same), nrow(SM), 100 * sqrt(sum(SM$e1) / sum(SM$w)), 100 * sqrt((sum(SM$e1) + sum(SM$d)) / sum(SM$w)), 1e4 * dm, 1e4 * sem,
            if (dm < -sem) "USED (better by more than 1 SE)" else "NOT used (prereg: needs more than 1 SE)"))
fwrite(rbind(TF, data.table(scope = "lag2 vs lag1 same rows", lag2 = TRUE, n_rows = nrow(same), n_seats = nrow(SM), dmse_pts2 = 1e4 * dm, se_pts2 = 1e4 * sem), fill = TRUE),
       file.path(out_dir, "q1-timeforward.csv"))

# ---- Q2: vote-type gaps --------------------------------------------------------------------------------------------
type_gaps <- function(el_a, el_b) {
  A <- SETS[[el_a]]; B <- SETS[[el_b]]
  M <- match_booth_units(unique(B[, list(district, unit, booth_type)]), unique(A[, list(district, unit, booth_type)]))
  Am <- merge(A, M[, list(ref_district, ref_unit, district_b = district, unit_b = unit)], by.x = c("district", "unit"), by.y = c("ref_district", "ref_unit"), allow.cartesian = TRUE)
  Bm <- merge(B, unique(M[, list(district, unit)]), by = c("district", "unit"))
  sw_of <- function(Xb, Xa) {
    lb <- Xb[, list(vb = sum(v)), by = c("district", "booth_type", "cls")]; tb <- Xb[, list(tb = sum(v)), by = c("district", "booth_type")]
    la <- Xa[, list(va = sum(v)), by = c("district_b", "booth_type", "cls")]; ta <- Xa[, list(ta = sum(v)), by = c("district_b", "booth_type")]
    G <- merge(merge(lb, tb, by = c("district", "booth_type")), merge(la, ta, by = c("district_b", "booth_type")),
               by.x = c("district", "booth_type", "cls"), by.y = c("district_b", "booth_type", "cls"), all = TRUE)
    G <- G[, list(district, booth_type, cls, vb = data.table::fifelse(is.na(vb), 0, vb), va = data.table::fifelse(is.na(va), 0, va))]
    G[, `:=`(tb = sum(vb), ta = sum(va)), by = c("district", "booth_type")]
    G[tb > 0 & ta > 0, list(district, booth_type, cls, sw = vb / tb - va / ta, sh_b = vb / tb, wb = tb)]
  }
  S <- sw_of(Bm, Am)
  st_c <- S[, list(both = TRUE), by = c("district", "cls")]   # classes standing in the seat (rows present on either side)
  O <- S[S$booth_type == "ordinary", list(district, cls, sw_o = sw)]
  G <- merge(S[S$booth_type != "ordinary"], O, by = c("district", "cls"))
  G[, `:=`(gap = sw - sw_o, from = el_a, to = el_b)]
  G
}
TG <- rbindlist(lapply(seq_len(nrow(PAIRS)), function(i) type_gaps(PAIRS$from[i], PAIRS$to[i])))
TG[, jur := sub("[0-9]{4}$", "", to)]; TG[, cls := grp(cls)]
TG <- TG[TG$cls %in% c("ALP", "LNP", "GRN", "ONP", "IND", "OTH")]
fwrite(TG, file.path(out_dir, "q2-seat-gaps.csv"))
MG <- TG[, list(mean_gap = round(100 * sum(wb * gap) / sum(wb), 2), sd_seats = round(100 * sqrt(sum(wb * (gap - sum(wb * gap) / sum(wb))^2) / sum(wb)), 2),
                n_seats = uniqueN(district), type_votes = sum(wb)), by = c("jur", "from", "to", "booth_type", "cls")][order(jur, booth_type, cls, to)]
fwrite(MG, file.path(out_dir, "q2-mean-gaps.csv"))
cat("NBHA8 vote-type gap (type swing minus ordinary swing, points; + = the type swung MORE toward the class), majors and Greens:\n")
print(MG[MG$cls %in% c("ALP", "LNP", "GRN") & MG$booth_type %in% c("early", "postal", "absent"),
         list(jur, pair = paste(from, to, sep = "->"), booth_type, cls, mean_gap, sd_seats, n_seats)], nrows = 300)
# stability: consecutive pairs' mean gaps over (jur, type, class) cells, and seat-level gaps (same district name)
MG[, k := paste(jur, booth_type, cls)]; setorder(MG, k, to)
MG[, prev_gap := shift(mean_gap), by = "k"]
st1 <- MG[!is.na(prev_gap) & MG$cls %in% c("ALP", "LNP", "GRN")]
SG <- merge(TG[, list(jur, to, district, booth_type, cls, gap, wb)], TG[, list(to_prev = to, district, booth_type, cls, gap_prev = gap)],
            by = c("district", "booth_type", "cls"), allow.cartesian = TRUE)
SG <- SG[PAIRS$from[match(SG$to, PAIRS$to)] == SG$to_prev & SG$cls %in% c("ALP", "LNP", "GRN")]
STAB <- rbind(st1[, list(level = "mean gap, consecutive pairs", n = .N, corr = stats::cor(mean_gap, prev_gap),
                          mean_abs_change = mean(abs(mean_gap - prev_gap))), by = "booth_type"],
              SG[, list(level = "seat gap, same seat consecutive pairs", n = .N, corr = stats::cov.wt(cbind(gap, gap_prev), wt = wb, cor = TRUE)$cor[1, 2],
                        mean_abs_change = 100 * sum(wb * abs(gap - gap_prev)) / sum(wb)), by = "booth_type"])
cat("NBHA9 stability of vote-type gaps (ALP, LNP, GRN), correlation between consecutive pairs and mean absolute change (points):\n")
print(STAB[, lapply(.SD, function(z) if (is.numeric(z)) round(z, 3) else z)])
fwrite(STAB, file.path(out_dir, "q2-stability.csv"))

# ---- Q2 time-forward: would the prereg's H2 prior (historical mean gap) have beaten 0 (today's prior)? ----------------
# For every (jurisdiction, type, class) cell and pair with an earlier pair: hist = the vote-weighted mean of the same
# jurisdiction's earlier pairs' mean gaps, shrunk toward the all-jurisdiction earlier mean by m / (m + 3) (m earlier
# same-jurisdiction pairs), exactly H2's prior. Scored on the pair's seat gaps (vote-weighted), SE clustered on seat.
MG2 <- TG[, list(g = sum(wb * gap) / sum(wb), wt = sum(wb)), by = c("jur", "to", "booth_type", "cls")]
MG2[, date_to := EL$date[match(to, EL$election)]]
H2 <- rbindlist(lapply(seq_len(nrow(MG2)), function(i) {
  r <- MG2[i]; earlier <- MG2[MG2$date_to < r$date_to & MG2$booth_type == r$booth_type & MG2$cls == r$cls]
  if (!nrow(earlier)) return(NULL)
  same_j <- earlier[earlier$jur == r$jur]; m <- nrow(same_j)
  all_m <- sum(earlier$wt * earlier$g) / sum(earlier$wt)
  own <- if (m) sum(same_j$wt * same_j$g) / sum(same_j$wt) else all_m
  data.table(jur = r$jur, to = r$to, booth_type = r$booth_type, cls = r$cls, hist = all_m + (m / (m + 3)) * (own - all_m), m = m)
}))
SG2 <- merge(TG[, list(jur, to, district, booth_type, cls, gap, wb)], H2, by = c("jur", "to", "booth_type", "cls"))
SG2 <- SG2[SG2$cls %in% c("ALP", "LNP", "GRN")]
SG2[, cl := paste(to, district)]
h2s <- function(D) { S <- D[, list(d = sum(wb * ((gap - hist)^2 - gap^2)), w = sum(wb), e0 = sum(wb * gap^2)), by = "cl"]
  dm <- sum(S$d) / sum(S$w); data.table(n_seat_types = nrow(D), n_seats = nrow(S), rmse_zero = 100 * sqrt(sum(S$e0) / sum(S$w)),
    rmse_hist = 100 * sqrt((sum(S$e0) + sum(S$d)) / sum(S$w)), dmse_pts2 = 1e4 * dm, se_pts2 = 1e4 * sqrt(sum((S$d - dm * S$w)^2)) / sum(S$w)) }
H2R <- rbind(SG2[, h2s(.SD)][, booth_type := "all"], SG2[, h2s(.SD), by = "booth_type"], fill = TRUE)
cat("NBHA10 H2 prior check, time-forward: seat type gap (points) predicted by 0 (today) vs by the historical mean gap (H2); dMSE hist minus zero, negative = H2 better\n")
print(H2R[, lapply(.SD, function(z) if (is.numeric(z)) round(z, 3) else z)])
fwrite(H2R, file.path(out_dir, "q2-h2-prior-check.csv"))

# ---- slopes for the arm: per target (time-forward) and "live" (every pair), wide, as night_booth_history() reads them ---
LIVE <- rbind(fit_rho(L2)[, `:=`(target = "live", lag2 = FALSE)], fit_rho(L2, lag2 = TRUE)[, `:=`(target = "live", lag2 = TRUE)])
RA <- rbind(RHO, LIVE)
wide <- rbindlist(lapply(unique(RA$target), function(tg) {
  r <- RA[RA$target == tg]
  l1 <- r[r$lag2 == FALSE & r$term == "e1", list(cls, lag1 = rho)]
  l2a <- r[r$lag2 == TRUE & r$term == "e1", list(cls, l2_e1 = rho)]; l2b <- r[r$lag2 == TRUE & r$term == "e2", list(cls, l2_e2 = rho)]
  w <- merge(merge(l1, l2a, by = "cls", all.x = TRUE), l2b, by = "cls", all.x = TRUE)
  w[is.na(l2_e1), `:=`(l2_e1 = lag1, l2_e2 = 0)]   # no lag-2 training rows before this target: lag 1 only
  w[, target := tg][]
}))
fwrite(wide, file.path(out_dir, "rho-wide.csv"))
cat("NBHA11 slopes the arm reads (live = every pair; per-target = pairs ending before it):\n")
print(wide[wide$target %in% c("live", "vic2022", "fed2022", "fed2025"), lapply(.SD, function(z) if (is.numeric(z)) round(z, 4) else z)])

# ---- H3 slopes (prereg amendment 1): a seat's centred vote-type gap on its gap at the previous pair, per vote type ------
# r = seat gap minus the vote-weighted mean gap over the pair's seats (per type and class); slope of r_t on r_{t-1} (same
# district name, type, class; every class pooled), weighted by the type's votes, SE clustered on seat; each type's slope
# partial-pooled toward the all-type slope (tau^2 = between-type variance beyond sampling). Time-forward per target date.
TGc <- copy(TG)[, r := gap - sum(wb * gap) / sum(wb), by = c("to", "booth_type", "cls")]
TGc[, date_to := EL$date[match(to, EL$election)]]
LT <- merge(TGc[, list(jur, to, date_to, district, booth_type, cls, r, wb)],
            TGc[, list(to_prev = to, district, booth_type, cls, r_prev = r)], by = c("district", "booth_type", "cls"), allow.cartesian = TRUE)
LT <- LT[PAIRS$from[match(LT$to, PAIRS$to)] == LT$to_prev]
LT[, cl := paste(to, district)]
cat(sprintf("NBHA12 type-gap links: %d rows, %d seat-elections, types %s\n", nrow(LT), uniqueN(LT$cl), paste(sort(unique(LT$booth_type)), collapse = " ")))
fit_type <- function(D) {
  if (nrow(D) < 10) return(NULL)
  fa <- wls(D$r, D[, list(r_prev)], D$wb, D$cl)
  pt <- rbindlist(lapply(sort(unique(D$booth_type)), function(k) { Dk <- D[D$booth_type == k]
    if (nrow(Dk) < 5 || uniqueN(Dk$cl) < 3) return(data.table(booth_type = k, b = fa$b, se = Inf, n = nrow(Dk)))
    f <- wls(Dk$r, Dk[, list(r_prev)], Dk$wb, Dk$cl); data.table(booth_type = k, b = f$b, se = f$se, n = nrow(Dk)) }))
  ok <- is.finite(pt$se); tau2 <- if (sum(ok) >= 2) max(0, stats::var(pt$b[ok]) - mean(pt$se[ok]^2)) else 0
  pt[, rho := fa$b + ifelse(is.finite(se), tau2 / (tau2 + se^2), 0) * (b - fa$b)]
  pt[, b_all := fa$b][]
}
tgt <- c(unique(LT$to), "vic2022", "fed2022", "fed2025")
RT <- rbindlist(lapply(unique(c(tgt, "live")), function(tg) {
  tr <- if (tg == "live") LT else LT[LT$date_to < as.Date(unname(election_dates(tg)))]
  f <- fit_type(tr); if (is.null(f)) return(NULL); f[, target := tg][]
}))
fwrite(RT, file.path(out_dir, "rho-type-wide.csv"))
cat("NBHA12 H3 slopes (r_t on r_{t-1}) per vote type; live = every pair:\n")
print(RT[RT$target %in% c("live", "vic2022", "fed2022", "fed2025"), lapply(.SD, function(z) if (is.numeric(z)) round(z, 4) else z)])
# held-out check of the slope itself (time-forward, every target with training rows): MSE of r vs predicting 0
HT <- rbindlist(lapply(unique(LT$to), function(tg) { r0 <- RT[RT$target == tg]; if (!nrow(r0)) return(NULL)
  te <- merge(LT[LT$to == tg], r0[, list(booth_type, rho)], by = "booth_type"); te[, list(cl, wb, e0 = r^2, e1 = (r - rho * r_prev)^2, booth_type)] }))
HS <- HT[, list(d = sum(wb * (e1 - e0)), w = sum(wb), b0 = sum(wb * e0)), by = "cl"]; dm <- sum(HS$d) / sum(HS$w)
cat(sprintf("NBHA13 H3 slope held-out (time-forward): %d rows, %d seats; RMSE of the centred type gap %.3f -> %.3f points; dMSE %.4f (SE %.4f) points^2\n",
            nrow(HT), nrow(HS), 100 * sqrt(sum(HS$b0) / sum(HS$w)), 100 * sqrt((sum(HS$b0) + sum(HS$d)) / sum(HS$w)), 1e4 * dm, 1e4 * sqrt(sum((HS$d - dm * HS$w)^2)) / sum(HS$w)))
