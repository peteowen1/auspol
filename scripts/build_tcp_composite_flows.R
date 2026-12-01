# TWO-CANDIDATE COMPOSITE FLOW ROWS for elections counted but with no distribution of preferences in the flow feature
# file yet (AUSPOL_ONP_FLOW_TCP_HIST; docs/plans/prereg-onp-flow-vic-conditioned-2026-12-01.md).
#
#   powershell.exe -Command 'Rscript "scripts/build_tcp_composite_flows.R"'
#   -> external/elections/tcp-composite-flows.csv   (gitignored, like every commission-derived file)
#
# vic2026 only, today. WHAT IS MISSING: the VEC's district distributions of preferences (the source of every earlier
# Victorian row in output/xgb-flows-v1-features.csv, scripts/fetch_preferences_vic.R). On the 1 Dec 2026 capture of
# vec.vic.gov.au/results/2026-results/election-downloads-page the district downloads carry first preferences by voting
# centre only, the region "Distributions of preferences" read "No downloads available yet", and the three-candidate
# indicative counts cover two seats (Ivanhoe, Williamstown), neither with One Nation. Once the distributions are
# published and the flow file is rebuilt with vic2026, onp_tcp_hist_add() skips these rows (election already in hist).
#
# WHAT THE COUNTS GIVE: per seat, first preferences by class (booth results, external/elections/vic2026-tcp-inputs/
# booth-raw-vic2026.csv, from scripts/night_side/what_swung/booth_raw.R) and the two-candidate count (tcp-seat-totals.json,
# VEC district pages). For a seat counted A v One Nation (A = Coalition or Labor):
#     R = (A's two-candidate share - A's first-preference share) / (everyone else's first-preference share)
# = the share of every other candidate's votes that ended with A. ONE number per seat; the split by class is NOT
# measured. It is imputed by one common logit shift on the Senate rates (latest federal Senate before the target, same
# state; share ranking A above One Nation, by first-preference class) solved so the first-preference-weighted rates
# reproduce R exactly. A free per-class fit across seats is not identifiable (the parties' votes move together from
# seat to seat; scripts/night_side/what_swung/pair_flows.py header).
#
# Shares, not votes, link the two files: they are different snapshots (booth file 30 Nov, two-candidate totals later),
# and coverage (two-candidate votes / first-preference votes) is printed per seat.
# Each class c in a seat becomes one row pair (from = c, surv = "A+ONP", to = A / ONP), votes = c's first-preference
# votes split by its imputed rate: everyone else's votes counted as if excluded into the final two, the quantity the
# Senate anchor's final-two cell uses. Codes TCB*.
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })

EL <- "vic2026"
IN <- election_data_path("vic2026-tcp-inputs")
FP_F <- file.path(IN, "booth-raw-vic2026.csv")
TCP_F <- file.path(IN, "tcp-seat-totals.json")
OUT_F <- election_data_path("tcp-composite-flows.csv")
stopifnot(file.exists(FP_F), file.exists(TCP_F))

raw <- fread(FP_F, showProgress = FALSE)
cat(sprintf("TCB0 first preferences: %d booth rows, %d districts, %s votes, snapshot %s\n", nrow(raw), uniqueN(raw$district),
            format(sum(raw$votes), big.mark = ","), paste(unique(raw$snapshot), collapse = ",")))
stopifnot(uniqueN(raw$district) == 88L, all(raw$kls %in% c("ALP", "LNP", "GRN", "ONP", "IND", "OTH", "OTH_RIGHT")))
FP <- raw[, list(votes = sum(votes)), by = c("district", "kls")]
TT <- jsonlite::fromJSON(TCP_F, simplifyVector = FALSE)
cat(sprintf("TCB0 two-candidate totals built %s, %d seats\n", TT$built_at, length(TT$seats)))
nk <- function(x) gsub("[^a-z]", "", tolower(x))

senate_rate <- function(a) {   # share ranking A above One Nation, by first-preference class, plus the all-class rate
  r <- senate_cond_rates(EL, a = if (a == "LNP") "COAL" else "ALP", extra_sets = list(character(0)))
  r <- r[r$x == a]
  list(by = stats::setNames(r$r_sen, r$from), all = sum(r$r_sen * r$ballots) / sum(r$ballots), senate = r$senate[1])
}
SR <- list(LNP = senate_rate("LNP"), ALP = senate_rate("ALP"))
for (a in names(SR)) cat(sprintf("TCB1 Senate (%s, VIC) %s above One Nation: %s\n", SR[[a]]$senate, a,
                                 paste(sprintf("%s %.1f%%", names(SR[[a]]$by), 100 * SR[[a]]$by), collapse = ", ")))

rows <- list(); summ <- list()
for (s in names(TT$seats)) {
  t <- TT$seats[[s]]
  cl <- vapply(t, function(z) z$party_class, "")
  if (length(cl) != 2L || !"ONP" %in% cl) next
  a <- setdiff(cl, "ONP")
  if (!a %in% c("LNP", "ALP")) next
  tv <- vapply(t, function(z) as.numeric(z$votes), 0)
  tcp_a <- tv[cl == a] / sum(tv)
  f <- FP[nk(FP$district) == nk(s)]
  if (!nrow(f)) stop("TCB9! no first preferences for ", s)
  tot <- sum(f$votes)
  fa <- sum(f$votes[f$kls == a]) / tot; fo <- sum(f$votes[f$kls == "ONP"]) / tot
  oth <- f[!f$kls %in% c(a, "ONP") & f$votes > 0]
  R <- (tcp_a - fa) / (1 - fa - fo)
  Rc <- min(max(R, 0.005), 0.995)
  r0 <- SR[[a]]$by[oth$kls]; r0[is.na(r0)] <- SR[[a]]$all
  w <- oth$votes / sum(oth$votes)
  sh <- stats::uniroot(function(z) sum(w * stats::plogis(stats::qlogis(r0) + z)) - Rc, c(-15, 15), tol = 1e-12)$root
  r1 <- stats::plogis(stats::qlogis(r0) + sh)
  stopifnot(abs(sum(w * r1) - Rc) < 1e-8)
  surv <- paste(sort(c(a, "ONP")), collapse = "+")
  # ONLY THE CLASS EXCLUDED INTO THE FINAL TWO (prereg amendment 2): a class's row here is its votes' ULTIMATE
  # destination. For the largest remaining class (Labor in a Coalition v One Nation seat), excluded last, that is the
  # House quantity of a real final-two exclusion. For the Greens, independents and others it is mostly Labor's split
  # passed on, NOT their own direct split between the Coalition and One Nation, which is what the history pull feeds
  # in multi-survivor cells (where the step score shows the House already gives the Coalition less than the Senate).
  # Every class still enters the shift solve above; only the last one excluded is written.
  last <- which.max(oth$votes)
  for (i in last) {
    ev <- paste(EL, s, "tcp", oth$kls[i], sep = "|")
    rows[[length(rows) + 1L]] <- data.table(election = EL, seat = s, event_id = ev,   # no `round`: a composite has no count round
 from = oth$kls[i],
                                            surv = surv, to = c(a, "ONP"), votes = oth$votes[i] * c(r1[i], 1 - r1[i]),
                                            y = c(r1[i], 1 - r1[i]), basis = "tcp_composite", seat_r = R, shift = sh,
                                            r_senate = r0[i], fp_votes = tot, tcp_votes = sum(tv),
                                            fp_snapshot = raw$snapshot[1], tcp_built_at = TT$built_at)
  }
  summ[[length(summ) + 1L]] <- data.table(seat = s, pair = surv, fp_a = 100 * fa, fp_onp = 100 * fo, tcp_a = 100 * tcp_a,
                                          R = 100 * R, senate_mix = 100 * sum(w * r0), shift = sh, coverage = sum(tv) / tot)
}
O <- rbindlist(rows); S <- rbindlist(summ)
setorder(S, pair, seat)
cat("TCB2 per seat (percent): A's first preference, One Nation's, A's two-candidate share, R = everyone else's share to A",
    "(counted), the Senate rates mixed by the seat's first preferences, the logit shift that reproduces R, coverage\n")
print(S[, list(seat, pair, fp_a = round(fp_a, 1), fp_onp = round(fp_onp, 1), tcp_a = round(tcp_a, 1), R = round(R, 1),
               senate_mix = round(senate_mix, 1), shift = round(shift, 2), coverage = round(coverage, 2))])
for (p in unique(S$pair)) cat(sprintf("TCB3 %s: %d seats, mean R %.1f%% (Senate mix %.1f%%), mean logit shift %+.2f\n",
                                      p, sum(S$pair == p), mean(S$R[S$pair == p]), mean(S$senate_mix[S$pair == p]),
                                      mean(S$shift[S$pair == p])))
# check: one excluded class per seat (the shift solve itself is asserted to reproduce each seat's R, above)
if (any(O[, uniqueN(from), by = "seat"]$V1 != 1L) || uniqueN(O$seat) != nrow(S)) stop("TCB9! expected exactly one class per seat")
cat("TCB3 class written per seat (the largest remaining, excluded last):", paste(sprintf("%s %s %.1f%%", O$seat[O$to != "ONP"], O$from[O$to != "ONP"], 100 * O$y[O$to != "ONP"]), collapse = "; "), "\n")
if (any(S$R < 0 | S$R > 100)) cat("TCB3! a seat's composite fell outside 0-100 and was clamped\n")
fwrite(O, OUT_F)
cat(sprintf("TCB4 wrote %s: %d rows, %d seats\n", OUT_F, nrow(O), uniqueN(O$seat)))
