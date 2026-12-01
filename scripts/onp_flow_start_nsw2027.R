# STARTING COALITION v ONE NATION SPLIT FOR A FUTURE TARGET (default nsw2027), before and after the two arms of
# docs/plans/prereg-onp-flow-vic-conditioned-2026-12-01.md, computed from the objects the anchored step uses (not the
# full override: the trees are not retrained and do not enter an anchored split).
#
#   Rscript scripts/onp_flow_start_nsw2027.R [target]
#
# For each excluded class: the pairwise Senate rate (latest federal Senate before the target, target state), the
# history rate between the Coalition and One Nation (onp_pair_rates(), half-life 2 years) with and without the
# two-candidate composites (AUSPOL_ONP_FLOW_TCP_HIST), E = elections measuring it, and the final-two start
# r = r_sen + E/(E+20) (r_hist - r_sen), plus the same with the decayed count (AUSPOL_ONP_FLOW_CAL_NEFF=1). And, for a
# three-left cell with Labor alive (the Greens / others excluded), the conditioned Senate rate. Codes NSS*.
args <- commandArgs(TRUE)
TG <- if (length(args) >= 1) args[1] else "nsw2027"
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
K <- 20; HL <- 2
TR <- fread("output/xgb-flows-v1-features.csv", showProgress = FALSE, select = c("election", "seat", "round", "event_id", "from", "surv", "to", "votes"))
d <- election_dates()
hist0 <- TR[elections_before(TR$election, TG)]
utils::capture.output(hist1 <- onp_tcp_hist_add(hist0, TG))
cat(sprintf("NSS0 %s: history %d elections without the composites, %d with (%s added)\n", TG, uniqueN(hist0$election),
            uniqueN(hist1$election), paste(setdiff(unique(hist1$election), unique(hist0$election)), collapse = ",")))
sen <- senate_onp_rates(TG); cnd <- senate_cond_rates(TG)
cat(sprintf("NSS0 Senate file %s (%s)\n", sen$senate[1], sen$state[1]))
r0 <- onp_pair_rates(hist0, d[[TG]], HL, d); r1 <- onp_pair_rates(hist1, d[[TG]], HL, d)
start <- function(rs, rr, neff) {
  if (is.null(rr) || !nrow(rr) || is.na(rr$r_hist)) return(rs)
  E <- if (neff) rr$n_eff else rr$n_elec
  rs + E / (E + K) * (rr$r_hist - rs)
}
out <- list()
for (f in c("ALP", "GRN", "IND", "OTH", "OTH_RIGHT")) {
  rs <- sen$r_sen[sen$from == f & sen$x == "LNP"]
  if (!length(rs)) next
  a <- r0[r0$from == f & r0$x == "LNP"]; b <- r1[r1$from == f & r1$x == "LNP"]
  rc <- cnd$r_sen[cnd$from == f & cnd$x == "LNP" & cnd$extra == "ALP"]
  out[[f]] <- data.table(from = f, senate = 100 * rs, senate_cond_ALP_alive = if (length(rc)) 100 * rc else NA_real_,
                         hist_before = if (nrow(a)) 100 * a$r_hist else NA_real_, E_before = if (nrow(a)) a$n_elec else 0L,
                         hist_after = if (nrow(b)) 100 * b$r_hist else NA_real_, E_after = if (nrow(b)) b$n_elec else 0L,
                         start_before = 100 * start(rs, a, FALSE), start_after = 100 * start(rs, b, FALSE),
                         start_before_neff = 100 * start(rs, a, TRUE), start_after_neff = 100 * start(rs, b, TRUE))
}
O <- rbindlist(out)
cat(sprintf("NSS1 %s: Coalition share of the Coalition + One Nation part, percent, by excluded class. senate = pairwise Senate rate;",
            TG), "senate_cond_ALP_alive = conditioned on a surviving Labor candidate; hist = history rate (E elections);",
    "start = the final-two cell's starting split, before / after the vic2026 composites; _neff = with the decayed count\n")
print(O[, lapply(.SD, function(v) if (is.numeric(v)) round(v, 1) else v)])
