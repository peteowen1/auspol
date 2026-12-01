# FLOW-ONLY SCORE of AUSPOL_ONP_FLOW_SENATE_GAP (docs/plans/prereg-onp-senate-house-gap-2026-12-01.md), copied from
# scripts/score_onp_flow_senate.R. Arms: the gap "0" against the arm value (default "1"), both with the shipped Senate
# anchor (AUSPOL_ONP_FLOW_SENATE=1) and calibration (AUSPOL_ONP_FLOW_CAL=1). Codes SGS*.
# Each seat's ACTUAL primaries go through the count (distribute_preferences()) with the shipped per-seat flows
# (xgb_flow_conditional_override_for() fed the actual primaries, time-forward pooled table behind it). Scored on seats
# whose ACTUAL final two was One Nation v Labor or the Coalition: |predicted One Nation share of the final two - actual|,
# points, where the predicted final two is the actual pair under both arms. Also prints, per target, the fitted gap
# table (the OSG1 lines). Stops if the arm's OSG1 line is missing (the override sits in a tryCatch in the harnesses).
#
# Usage: Rscript scripts/score_onp_senate_gap.R <root with output/ and external/> <out_csv> [arm] [pairs]
args <- commandArgs(TRUE)
root <- normalizePath(args[1]); out_csv <- args[2]
arm_val <- if (length(args) >= 3) args[3] else "1"
pairs <- if (length(args) >= 4) strsplit(args[4], ",")[[1]] else
  c("wa2017", "fed2019", "nsw2019", "qld2020", "wa2021", "fed2022", "vic2022", "nsw2023", "qld2024", "fed2025", "wa2025", "sa2026")
options(auspol.root = root)
suppressMessages(devtools::load_all(".", quiet = TRUE))
suppressMessages(library(data.table))
cat("SGS0 arm AUSPOL_ONP_FLOW_SENATE_GAP =", arm_val, "| pairs", paste(pairs, collapse = ","), "\n")
SMOOTH <- 0.15
SD <- fread(file.path(root, "output", "pooled-sharedetail.csv"), showProgress = FALSE)
TR <- fread(file.path(root, "output", "xgb-flows-v1-features.csv"), showProgress = FALSE,
            select = c("election", "seat", "round", "event_id", "from", "surv", "to", "votes"))
TR[, sk := normalise_seat(seat)]
RAW <- unique(TR[, c("election", "seat", "round", "from", "to", "votes")])
dates <- election_dates()
prev_of <- function(e) {
  j <- sub("[0-9]+$", "", e)
  cand <- names(dates)[startsWith(names(dates), j) & grepl("^[a-z]+[0-9]{4}$", names(dates))]
  cand <- cand[dates[cand] < dates[[e]]]
  if (!length(cand)) NA_character_ else cand[which.max(dates[cand])]
}
res <- list()
for (e in pairs) {
  pe <- prev_of(e); region <- sub("[0-9]+$", "", e)
  sd_e <- SD[SD$pair == e]
  if (!nrow(sd_e)) { cat("SGS! no sharedetail rows for", e, "\n"); next }
  M <- dcast(sd_e, seat ~ party, value.var = "actual_share", fill = 0)
  shares <- as.matrix(M[, -1]); rownames(shares) <- M$seat
  ev <- TR[TR$election == e]
  last <- ev[, list(surv = surv[round == max(round)][1]), by = "sk"]
  fin <- last[last$surv %in% c("LNP+ONP", "ALP+ONP", "NAT+ONP")]
  if (!nrow(fin)) { cat("SGS  ", e, ": no One Nation final count\n"); next }
  past <- RAW[elections_before(RAW$election, e)]
  fm <- build_flow_matrix(past, min_n = 3L)
  ovs <- list()
  for (arm in c("0", arm_val)) {
    Sys.setenv(AUSPOL_ONP_FLOW_CAL = "1", AUSPOL_ONP_FLOW_SENATE = "1", AUSPOL_ONP_FLOW_SENATE_GAP = arm)
    lg <- utils::capture.output(o <- xgb_flow_conditional_override_for(shares, e, pe, region))
    if (!any(grepl("^OFS1 ", lg))) stop(e, ": Senate anchor did not apply (no OFS1 line)")
    if (arm != "0" && !any(grepl("^OSG1 ", lg))) stop(e, ": the gap arm did not apply (no OSG1 line)")
    cat(paste0("SGS  ", e, " arm ", arm, ": ", grep("^OSG1|^ONC1|XF9  per-seat", lg, value = TRUE), collapse = "\n"), "\n")
    ovs[[arm]] <- o
  }
  Sys.setenv(AUSPOL_ONP_FLOW_SENATE_GAP = "0")
  sk_rows <- normalise_seat(rownames(shares))
  for (i in seq_len(nrow(fin))) {
    j <- match(fin$sk[i], sk_rows); if (is.na(j)) next
    pr <- strsplit(fin$surv[i], "+", fixed = TRUE)[[1]]; x_cls <- setdiff(pr, "ONP")
    v <- shares[j, ]; v <- v[v > 0]
    if (!all(pr %in% names(v))) next
    tv <- ev[ev$sk == fin$sk[i]]
    t_x <- sum(tv$votes[tv$to == x_cls]); t_o <- sum(tv$votes[tv$to == "ONP"])
    rest <- 100 - v[["ONP"]] - v[[x_cls]]
    act <- v[["ONP"]] + rest * t_o / (t_x + t_o)
    row <- data.table(pair = e, seat = rownames(shares)[j], fin = fin$surv[i], onp_pv = v[["ONP"]], x_pv = v[[x_cls]], actual = act)
    for (k in c("0", "1")) {
      arm <- if (k == "0") "0" else arm_val
      cond <- fm$conditional; o <- ovs[[arm]][[j]]
      if (!is.null(o)) cond[names(o)] <- o
      d <- distribute_preferences(v, conditional = cond, pooled = fm$pooled, smooth = SMOOTH)
      ok <- setequal(d$final_two, pr)
      row[[paste0("pred_", k)]] <- if (ok) 100 * d$final_shares[["ONP"]] / sum(d$final_shares) else NA_real_
      row[[paste0("winner_", k)]] <- d$winner
    }
    res[[length(res) + 1L]] <- row
  }
}
R <- rbindlist(res)
R[, `:=`(err_0 = abs(pred_0 - actual), err_1 = abs(pred_1 - actual), signed_0 = pred_0 - actual, signed_1 = pred_1 - actual)]
fwrite(R, out_csv)
B <- R[is.finite(err_0) & is.finite(err_1)]
cat(sprintf("\nSGS1 One Nation final counts: %d seats over %d elections; scored (actual pair predicted under both arms): %d over %d elections\n",
            nrow(R), uniqueN(R$pair), nrow(B), uniqueN(B$pair)))
print(B[, .(seats = .N, mae_off = round(mean(err_0), 2), mae_on = round(mean(err_1), 2),
            bias_off = round(mean(signed_0), 2), bias_on = round(mean(signed_1), 2), better = sum(err_1 < err_0 - 1e-9),
            worse = sum(err_1 > err_0 + 1e-9)), by = .(pair, fin)])
per_e <- B[, list(n = .N, d = sum(err_1 - err_0)), by = "pair"]
dbar <- sum(per_e$d) / sum(per_e$n)
G <- nrow(per_e)
se <- if (G > 1) sqrt(G / (G - 1) * sum((per_e$d - per_e$n * dbar)^2)) / sum(per_e$n) else NA_real_
cat(sprintf("SGS2 pooled One Nation final-two MAE gap-off %.2f -> arm %.2f, change %+.2f points (SE %.2f, clustered on %d elections; n %d seats)\n",
            mean(B$err_0), mean(B$err_1), dbar, se, G, nrow(B)))
for (g in per_e$pair) {   # leave one election out
  p2 <- per_e[per_e$pair != g]
  if (nrow(p2)) cat(sprintf("SGS3 without %s: change %+.3f points over %d seats\n", g, sum(p2$d) / sum(p2$n), sum(p2$n)))
}
cat(sprintf("SGS4 bias (predicted minus actual One Nation share): off %+.2f, arm %+.2f\n", mean(B$signed_0), mean(B$signed_1)))
cat(sprintf("SGS5 actual winner reproduced from actual primaries: off %d / arm %d of %d\n",
            sum(R$winner_0 == ifelse(R$actual > 50, "ONP", sub("[+]?ONP[+]?", "", R$fin))),
            sum(R$winner_1 == ifelse(R$actual > 50, "ONP", sub("[+]?ONP[+]?", "", R$fin))), nrow(R)))
