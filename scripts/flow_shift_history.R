# HOW MUCH DOES A PREFERENCE PAIR'S SHIFT MOVE FROM ELECTION TO ELECTION, AND HOW MUCH CARRIES TO THE NEXT ONE?
# The two measurements the baseline-plus-shift flow model rests on (docs/plans/flows-baseline-shift-2026-11-30.md;
# Pete's calls 30 Nov 2026, NEXT-STEPS "WALK WITH PETE: iterated preference flows").
#   Rscript scripts/flow_shift_history.R [tf|loo]  ->  C:/night28/swung/flowshift/flow-shift-history-<mode>.csv (one row per election x pair)
#                                                     C:/night28/swung/flowshift/flow-shift-events-<mode>.csv (one row per exclusion event)
# An EVENT is one exclusion in one seat where both members of a pair (two of Labor, Coalition, Greens, One Nation)
# were still in. Its value is the logit of the share of the excluded candidate's votes reaching A rather than B.
# Its BASELINE is the vote-weighted share for the same excluded party, the same pair and the same number of surviving
# classes (2, 3, 4+), pooled over every OTHER election (leave one election out: this measures variation, it is not a
# forecast). An election's SHIFT for a pair is the vote-weighted mean of (event logit - baseline logit) over its events.
# Then: tau = spread of the true shifts across elections (observed spread with sampling noise taken out), and the
# carry-over = slope of a pair's shift on the same pair's shift at the PREVIOUS election (previous by polling day, any
# jurisdiction; and separately within the same jurisdiction).
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
D <- election_data_path()
files <- c("aec-fed-2001-transfers.csv", "aec-fed-transfers.csv", "ecq-qld-transfers.csv", "ecsa-2026-sa-transfers.csv",
           "nswec-2011-nsw-transfers.csv", "nswec-nsw-transfers.csv", "ntec-nt-transfers.csv", "vec-2006-vic-transfers.csv",
           "vec-2010-vic-transfers.csv", "vec-2014-vic-transfers.csv", "vec-2018-vic-transfers.csv", "vec-2022-vic-transfers.csv",
           "waec-wa-transfers.csv")
tx <- rbindlist(lapply(files, function(f) fread(file.path(D, f), select = c("election", "seat", "round", "from", "to", "votes"))), use.names = TRUE)
cat(sprintf("FSH0 transfer rows %d | elections %d | votes moved %s\n", nrow(tx), uniqueN(tx$election), format(sum(tx$votes), big.mark = ",")))
stopifnot(nrow(tx) > 30000, uniqueN(tx$election) >= 25)
P4 <- c("ALP", "LNP", "GRN", "ONP")
PAIRS <- list(c("ALP", "LNP"), c("ALP", "GRN"), c("ALP", "ONP"), c("LNP", "GRN"), c("LNP", "ONP"), c("GRN", "ONP"))
# survivors of a round = the classes that received anything in it (EXH is not a survivor)
tx[, ev := paste(election, seat, round, sep = "|")]
surv <- tx[!to %in% c("EXH", "EXHAUSTED", ""), .(ncls = uniqueN(to)), by = ev]
ev_rows <- list()
for (pr in PAIRS) {
  pa <- pr[1]; pb <- pr[2]
  e <- tx[, .(a = sum(votes[to == pa]), b = sum(votes[to == pb]), has_a = any(to == pa), has_b = any(to == pb), x = from[1], election = election[1], seat = seat[1]), by = ev]
  e <- e[has_a & has_b & !x %in% c(pa, pb) & (a + b) > 0]
  e[, pair := paste(pa, "v", pb)]
  ev_rows[[length(ev_rows) + 1L]] <- e
}
E <- rbindlist(ev_rows)[surv, on = "ev", nomatch = 0L]
E[, nb := pmin(ncls, 4L)]; E[, n := a + b]; E[, lg := qlogis((a + 0.5) / (n + 1))]
cat(sprintf("FSH1 pair events %d | by pair: %s\n", nrow(E), paste(E[, .N, by = pair][, sprintf("%s %d", pair, N)], collapse = ", ")))
# baseline per (pair, excluded party, survivor bucket). MODE (first argument):
#   loo   pooled over every OTHER election: how much shifts vary around the all-time average
#   tf    pooled over EARLIER elections only (time-forward): what a forecast made before polling day would have had to
#         correct, which is the quantity the prior and the carry-over are actually for
MODE <- { a <- commandArgs(trailingOnly = TRUE); if (length(a)) a[1] else "tf" }; stopifnot(MODE %in% c("loo", "tf"))
dates <- election_dates()
if (is.na(dates["fed2001"])) dates["fed2001"] <- as.Date("2001-11-10")   # missing from election_dates(); polling day 10 Nov 2001
E[, day := as.Date(unname(dates[election]))]; stopifnot(!anyNA(E$day))
cellv <- E[, .(A = sum(a), N = sum(n), day = day[1]), by = .(pair, x, nb, election)]
if (MODE == "loo") {
  tot <- cellv[, .(At = sum(A), Nt = sum(N)), by = .(pair, x, nb)]
  cellv <- tot[cellv, on = c("pair", "x", "nb")]
  cellv[, base_n := Nt - N]; cellv[, base := qlogis((At - A + 0.5) / (Nt - N + 1))]
} else {
  cv2 <- copy(cellv); setnames(cv2, c("A", "N", "day", "election"), c("A0", "N0", "day0", "election0"))
  j <- cv2[cellv, on = .(pair, x, nb, day0 < day), allow.cartesian = TRUE, nomatch = NA]
  # after a non-equi join the right-hand day column carries the LEFT table's value; keep the target's identity from cellv
  bt <- j[, .(base_A = sum(A0, na.rm = TRUE), base_n = sum(N0, na.rm = TRUE)), by = .(pair, x, nb, election)]
  cellv <- bt[cellv, on = c("pair", "x", "nb", "election")]
  cellv[is.na(base_n), base_n := 0]; cellv[, base := qlogis((base_A + 0.5) / (base_n + 1))]
}
cat("FSH1b baseline mode:", MODE, "\n")
E <- cellv[, .(pair, x, nb, election, base, base_n)][E, on = c("pair", "x", "nb", "election")]
E <- E[base_n >= 200]   # a cell seen nowhere else has no baseline to shift from: dropped, and counted
cat(sprintf("FSH2 events with a baseline from other elections (>= 200 votes): %d\n", nrow(E)))
E[, dev := lg - base]
fwrite(E[, .(election, seat, pair, x, nb, a, b, n, lg, base, dev)], sprintf("C:/night28/swung/flowshift/flow-shift-events-%s.csv", MODE))
# election x pair shift, with a seat-clustered standard error
S <- E[, {
  w <- n / sum(n); m <- sum(w * dev)
  sm <- .SD[, .(d = sum(n * (dev - m)) / sum(n), W = sum(n)), by = seat]
  se <- sqrt(sum((sm$W / sum(sm$W))^2 * sm$d^2)) * sqrt(nrow(sm) / max(1, nrow(sm) - 1))
  .(shift = m, se = se, events = .N, seats = uniqueN(seat), votes = sum(n))
}, by = .(election, pair)]
S[, day := as.Date(unname(dates[election]))]
S[, region := sub("[0-9]+$", "", election)]
if (anyNA(S$day)) cat("FSH3! no polling day for:", paste(unique(S$election[is.na(S$day)]), collapse = ", "), "\n")
S <- S[seats >= 3]
setorder(S, pair, day)
fwrite(S, sprintf("C:/night28/swung/flowshift/flow-shift-history-%s.csv", MODE))
cat(sprintf("FSH4 election x pair shifts: %d (on 3+ seats) | elections %d\n", nrow(S), uniqueN(S$election)))
# spread of true shifts: observed variance minus mean sampling variance
cat("FSH5 how far a pair's shift moves between elections (logit scale; 0.4 is about 10 points at a 50% flow)\n")
TAU <- S[, .(elections = .N, observed_sd = sd(shift), noise_sd = sqrt(mean(se^2)), tau = sqrt(max(0, var(shift) - mean(se^2))),
             biggest = election[which.max(abs(shift))], biggest_shift = shift[which.max(abs(shift))]), by = pair]
print(TAU[, lapply(.SD, function(v) if (is.numeric(v)) round(v, 2) else v)], row.names = FALSE)
cat(sprintf("FSH5 all pairs pooled: tau %.2f over %d election-pairs\n", sqrt(max(0, var(S$shift) - mean(S$se^2))), nrow(S)))
# carry-over: slope of shift on the previous election's shift for the same pair, weighted by precision
carry <- function(d, lab) {
  d <- copy(d); d[, prev := shift.prev]; d <- d[!is.na(prev)]
  if (nrow(d) < 6) { cat("FSH6", lab, ": too few pairs\n"); return(invisible(NULL)) }
  w <- 1 / (d$se^2 + 0.05^2); f <- lm(shift ~ 0 + prev, data = d, weights = w); s <- summary(f)$coefficients
  cat(sprintf("FSH6 carry-over %-26s slope %.2f (se %.2f) over %d consecutive pairs; correlation %.2f\n", lab, s[1, 1], s[1, 2], nrow(d), cor(d$shift, d$prev)))
  d
}
prev_any <- S[, {o <- order(day); .(election = election[o], day = day[o], shift = shift[o], se = se[o], shift.prev = c(NA, shift[o][-.N]))}, by = pair]
prev_reg <- S[, {o <- order(day); .(election = election[o], day = day[o], shift = shift[o], se = se[o], shift.prev = c(NA, shift[o][-.N]))}, by = .(pair, region)]
c1 <- carry(prev_any, "(previous election anywhere)")
c2 <- carry(prev_reg, "(previous in the same place)")
cat("FSH7 One Nation pairs, every election (shift on the logit scale, positive = toward the first-named party):\n")
print(S[grepl("ONP", pair), .(pair, election, shift = round(shift, 2), se = round(se, 2), seats, votes)], row.names = FALSE)
