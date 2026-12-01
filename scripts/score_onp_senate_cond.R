# STEP-LEVEL FLOW SCORE of AUSPOL_ONP_FLOW_SENATE_COND (docs/plans/prereg-onp-flow-vic-conditioned-2026-12-01.md).
#
#   Rscript scripts/score_onp_senate_cond.R [out_csv]
#
# Every distribution-of-preferences step in output/xgb-flows-v1-features.csv where the Coalition (LNP or NAT) and One
# Nation both survive and the excluded class is neither: the ACTUAL Coalition share of the votes reaching the Coalition
# or One Nation, against the split the anchored step predicts, time-forward (history and Senate file from before the
# target only), shipped calibration (k = 20, half-life 2, n_elec counted 1 each):
#     pred = r0 + E/(E+k) (r_hist - r0),   r0 = pairwise Senate rate (arm 0) or the survivor-conditioned rate (arm 1)
# Error: |pred - actual| in points, weighted by the step's votes reaching the Coalition or One Nation. Primary: steps
# where the arm acts (a Labor and/or Greens survivor beside the pair). Per election, then the mean over elections
# (each election one unit); change arm minus base, SE clustered on election. Lower is better.
# Also printed: the step and seat counts per election, and the Labor-excluded estimate under each pooling (codes SCS*).
args <- commandArgs(TRUE)
out_csv <- if (length(args) >= 1) args[1] else file.path(tempdir(), "score-onp-senate-cond.csv")
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
K <- 20; HL <- 2
TR <- fread("output/xgb-flows-v1-features.csv", showProgress = FALSE,
            select = c("election", "seat", "round", "event_id", "from", "surv", "to", "votes"))
cat(sprintf("SCS0 flow file: %d rows, %d elections (%s)\n", nrow(TR), uniqueN(TR$election), paste(sort(unique(TR$election)), collapse = ",")))
d <- election_dates()
sv <- strsplit(TR$surv, "+", fixed = TRUE)
sel <- vapply(sv, function(s) "ONP" %in% s && any(c("LNP", "NAT") %in% s), TRUE) & !TR$from %in% c("LNP", "NAT", "ONP")
ST <- TR[sel]
ST[, n_surv := lengths(strsplit(surv, "+", fixed = TRUE))]

# ---- counts per election (the coordinator's question: how many steps carry evidence) -----------------------------
E <- unique(ST[, list(election, seat, event_id, from, surv, n_surv)])
E[, level := vapply(strsplit(surv, "+", fixed = TRUE), function(s) senate_cond_extra(s, "LNP")$level, "")]
sen_ok <- vapply(unique(E$election), function(e) nrow(senate_onp_rates_cached(e)) > 0, TRUE)
E[, has_senate := sen_ok[election]]
CT <- E[, list(steps = .N, seats = uniqueN(seat), final2_steps = sum(n_surv == 2L), final2_seats = uniqueN(seat[n_surv == 2L]),
               multi_full = sum(level == "full"), multi_partial = sum(level == "partial"), multi_none = sum(level == "none"),
               labor_steps = sum(from == "ALP"), labor_final2 = sum(from == "ALP" & n_surv == 2L), senate_before = has_senate[1]),
        by = "election"][order(d[election])]
cat("SCS1 steps with the Coalition and One Nation both alive, excluded class neither, by election (all steps / seats;",
    "final two; multi-survivor steps the conditioned rate covers fully, partly, not at all; Labor-excluded steps)\n")
print(CT)
cat(sprintf("SCS1 total %d steps in %d seats; %d steps in %d elections with a Senate file before them\n", nrow(E),
            uniqueN(paste(E$election, E$seat)), sum(E$has_senate), uniqueN(E$election[E$has_senate])))

# ---- step-level score ------------------------------------------------------------------------------------------
targets <- CT$election[CT$senate_before]
res <- list()
for (tg in targets) {
  hist <- TR[elections_before(TR$election, tg)]
  rates <- onp_pair_rates(hist, d[[tg]], HL, d)
  anc <- senate_onp_rates_cached(tg); cnd <- senate_cond_rates_cached(tg)
  st <- ST[ST$election == tg]
  for (x in c("LNP", "NAT")) {
    s <- st[vapply(strsplit(st$surv, "+", fixed = TRUE), function(z) x %in% z, TRUE)]
    if (!nrow(s)) next
    A <- s[, list(vx = sum(votes[to == x]), vo = sum(votes[to == "ONP"])), by = c("event_id", "seat", "from", "surv", "n_surv")]
    A <- A[A$vx + A$vo > 0]
    A[, `:=`(x = x, actual = vx / (vx + vo), w = vx + vo)]
    A[, extra := vapply(strsplit(surv, "+", fixed = TRUE), function(z) senate_cond_extra(z, x)$extra, "")]
    A[, r_pair := anc$r_sen[match(paste(from, x), paste(anc$from, anc$x))]]
    A[, r_cond := ifelse(nzchar(extra), cnd$r_sen[match(paste(from, x, extra), paste(cnd$from, cnd$x, cnd$extra))], r_pair)]
    j <- match(paste(A$from, x), paste(rates$from, rates$x))
    A[, `:=`(ne = ifelse(is.na(j), 0, rates$n_elec[j]), rh = ifelse(is.na(j), NA_real_, rates$r_hist[j]))]
    pull <- function(r0) ifelse(is.na(A$rh), r0, r0 + A$ne / (A$ne + K) * (A$rh - r0))
    A[, `:=`(p0 = pull(r_pair), p1 = pull(r_cond))]
    A[, election := tg]
    res[[length(res) + 1L]] <- A[!is.na(A$r_pair)]
  }
}
R <- rbindlist(res)
R[, acts := nzchar(extra) & abs(r_cond - r_pair) > 0]
R[, `:=`(e0 = 100 * abs(p0 - actual), e1 = 100 * abs(p1 - actual), b0 = 100 * (p0 - actual), b1 = 100 * (p1 - actual))]
fwrite(R, out_csv)
per <- function(sub, lab) {
  P <- sub[, list(steps = .N, seats = uniqueN(seat), err_pair = sum(w * e0) / sum(w), err_cond = sum(w * e1) / sum(w),
                  bias_pair = sum(w * b0) / sum(w), bias_cond = sum(w * b1) / sum(w)), by = "election"]
  P[, change := err_cond - err_pair]
  n <- nrow(P); se <- if (n > 1) stats::sd(P$change) / sqrt(n) else NA_real_
  cat(sprintf("\nSCS2 %s: vote-weighted |predicted - actual| Coalition share of the Coalition + One Nation part, points (lower is better)\n", lab))
  print(P[, lapply(.SD, function(v) if (is.numeric(v)) round(v, 2) else v)])
  cat(sprintf("SCS3 %s: mean over %d elections: pairwise %.2f, conditioned %.2f, change %+.2f (SE %.2f, clustered on election); %d steps, %d elections better / %d worse\n",
              lab, n, mean(P$err_pair), mean(P$err_cond), mean(P$change), se, sum(P$steps), sum(P$change < 0), sum(P$change > 0)))
  if (n > 2) for (e in P$election) cat(sprintf("SCS4 %s without %s: change %+.3f\n", lab, e, mean(P$change[P$election != e])))
  invisible(P)
}
per(R[R$acts], "PRIMARY, steps where the arm acts")
per(R, "all steps with both alive (final two unchanged by construction)")
per(R[R$acts & R$from == "ALP"], "Labor-excluded steps where the arm acts")

# ---- the Labor-excluded estimate under each pooling (Senate-to-House gap, logit; time-forward for nsw2027) --------
gap_rows <- function(hist, cond) {
  o <- senate_house_gap_obs(hist, cond = cond)
  o[, `:=`(vx = r_house * (votes + 1) - 0.5)]
  o
}
pool_gap <- function(o, classes, types) {   # one value per election (votes pooled), then the mean over elections
  o <- o[o$from %in% classes & o$type %in% types]
  if (!nrow(o)) return(c(gap = NA, se = NA, n = 0))
  e <- o[, list(rh = (sum(vx) + 0.5) / (sum(votes) + 1), rs = sum(votes * r_sen) / sum(votes)), by = "election"]
  g <- stats::qlogis(e$rh) - stats::qlogis(e$rs)
  c(gap = mean(g), se = if (length(g) > 1) stats::sd(g) / sqrt(length(g)) else NA, n = length(g))
}
for (tg in c("vic2026", "nsw2027")) {
  hist <- TR[elections_before(TR$election, tg)]
  for (tcp in c(FALSE, TRUE)) {
    if (tcp && tg == "vic2026") next
    h <- if (tcp) { utils::capture.output(hh <- onp_tcp_hist_add(hist, tg)); hh } else hist
    o0 <- gap_rows(h, FALSE); o1 <- gap_rows(h, TRUE)
    rows <- list(
      c("Labor-excluded, final two only, pairwise Senate rate (the shipped gap fit's cell)", pool_gap(o0, "ALP", "final2")),
      c("Labor-excluded, final two + multi, pairwise rate", pool_gap(o0, "ALP", c("final2", "multi"))),
      c("Labor-excluded, final two + multi, conditioned rate", pool_gap(o1, "ALP", c("final2", "multi"))),
      c("every class, final two + multi, conditioned rate (borrows from other classes)", pool_gap(o1, unique(o1$from), c("final2", "multi"))),
      c("every class, final two only, pairwise rate", pool_gap(o0, unique(o0$from), "final2")))
    cat(sprintf("\nSCS5 %s%s: Senate-to-House logit gap (House share to the Coalition minus Senate, logit; mean over elections, SE over elections, n elections)\n",
                tg, if (tcp) " + vic2026 two-candidate composites" else ""))
    for (r in rows) cat(sprintf("SCS5   %-85s %+.2f (SE %s, n %s)\n", r[1], as.numeric(r[2]),
                                ifelse(is.na(as.numeric(r[3])), "-", sprintf("%.2f", as.numeric(r[3]))), r[4]))
  }
}
cat(sprintf("\nSCS6 wrote %s (%d step-pairs)\n", out_csv, nrow(R)))
