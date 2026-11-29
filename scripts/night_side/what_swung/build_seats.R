# WHAT SWUNG THE ELECTION, file 1: one row per seat (Victoria 2026 v 2022). Pete via ITG, 29 Nov 2026.
#   Rscript scripts/night_side/what_swung/build_seats.R [web dir] [out dir]
# 2026: first preferences from the newest VEC snapshot, classified by classify_party() (the model's classes).
# 2022: output/booths-vic2026-ref.csv (the 2022 booth results on the districts this election was fought on).
# Two-candidate: the VEC's seat-level count so far (C:/night28/tcpcheck/tcp-seat-totals.json) v the 2022 final pair.
# Demographics: the 2021 Census table built before the count (cuts/census-wide-vic2026.csv + its dictionary).
# PROVISIONAL: the count is not final. Every row carries the votes counted and their share of enrolment.
options(auspol.root = normalizePath(".")); suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
a <- commandArgs(TRUE); web <- if (length(a) >= 1) a[1] else "C:/night28/web"; out <- if (length(a) >= 2) a[2] else "C:/night28/swung"
dir.create(out, showWarnings = FALSE, recursive = TRUE)
CUTS <- "external/reference/benchmarks/vic2026-night/cuts"
CL <- c("ALP", "LNP", "GRN", "ONP", "IND", "OTH_RIGHT", "OTH")
snap <- night_web_latest(web); w <- night_web_read(snap)
conv <- vec_web_booth_table(w$fp, w$tcp, places = fread("external/reference/vec/2026/voting-locations/places-2026.csv"))
L <- as.data.table(conv$live); L[is.na(votes), votes := 0L]; L[, kls := classify_party(party)]
R <- fread("output/booths-vic2026-ref.csv"); R[is.na(votes), votes := 0L]; R[, kls := classify_party(party)]
nk <- function(x) gsub("[^a-z]", "", tolower(x))   # "South West Coast" v "South-West Coast": every table takes the VEC 2026 spelling
NM <- sort(unique(L$district)); fixn <- function(x) { y <- NM[match(nk(x), nk(NM))]; if (anyNA(y)) stop("WS0! seat name with no 2026 match: ", paste(unique(x[is.na(y)]), collapse = ", ")); y }
R[, district := fixn(district)]
stopifnot(all(unique(c(L$kls, R$kls)) %in% CL), uniqueN(L$district) == 88L, uniqueN(R$district) == 88L)
wide <- function(D, sfx) { x <- D[, .(v = sum(votes)), by = .(district, kls)]; x[, tot := sum(v), by = district]
  y <- dcast(x, district + tot ~ kls, value.var = "v", fill = 0); for (c0 in setdiff(CL, names(y))) y[, (c0) := 0]
  for (c0 in CL) y[, (c0) := round(100 * get(c0) / tot, 2)]
  setnames(y, c("tot", CL), c(paste0("formal_votes_", sfx), paste0("fp_", tolower(CL), "_", sfx))); y[] }
S <- merge(wide(R, "2022"), wide(L, "2026"), by = "district"); stopifnot(nrow(S) == 88L)
for (c0 in tolower(CL)) S[, (paste0("swing_", c0)) := round(get(paste0("fp_", c0, "_2026")) - get(paste0("fp_", c0, "_2022")), 2)]
# MATCHED swing: the same booths and vote types in both years (a unit = the booth for ordinary votes, else the vote
# type), over units with votes in 2026 that also exist in 2022. This is the like-for-like swing; the raw one above compares
# a part-count with a full count and leans to whichever booths are in.
L[, unit := ifelse(booth_type == "ordinary", booth, booth_type)]; R[, unit := ifelse(booth_type == "ordinary", booth, booth_type)]
u26 <- L[, .(v = sum(votes)), by = .(district, unit)][v > 0]; u22 <- R[, .(v = sum(votes)), by = .(district, unit)][v > 0]
mu <- merge(u26[, .(district, unit, v26 = v)], u22[, .(district, unit, v22 = v)], by = c("district", "unit"))
ms <- function(D, sfx) { x <- merge(D, mu[, .(district, unit)], by = c("district", "unit"))[, .(v = sum(votes)), by = .(district, kls)]; x[, tot := sum(v), by = district]
  y <- dcast(x, district + tot ~ kls, value.var = "v", fill = 0); for (c0 in setdiff(CL, names(y))) y[, (c0) := 0]
  for (c0 in CL) y[, (c0) := 100 * get(c0) / tot]; setnames(y, c("tot", CL), c(paste0("mv_", sfx), paste0("m_", tolower(CL), "_", sfx))); y[] }
M <- merge(ms(R, "2022"), ms(L, "2026"), by = "district"); stopifnot(nrow(M) == 88L)
for (c0 in tolower(CL)) M[, (paste0("mswing_", c0)) := round(get(paste0("m_", c0, "_2026")) - get(paste0("m_", c0, "_2022")), 2)]
# the 2022 share each like-for-like swing is measured FROM, same matched booths and vote types (ITG for Pete, 29 Nov:
# "can we add the baseline they're swinging from"); mbase + mswing = the 2026 like-for-like share
for (c0 in tolower(CL)) M[, (paste0("mbase_", c0)) := round(get(paste0("m_", c0, "_2022")), 2)]
M[, `:=`(matched_votes_2026 = mv_2026, matched_votes_2022 = mv_2022)]
M <- merge(M, mu[, .(matched_units = .N), by = district], by = "district")
S <- merge(S, M[, c("district", "matched_units", "matched_votes_2026", "matched_votes_2022", paste0("mswing_", tolower(CL)), paste0("mbase_", tolower(CL))), with = FALSE], by = "district"); stopifnot(nrow(S) == 88L)
S[, matched_share_of_2026_votes := round(100 * matched_votes_2026 / formal_votes_2026, 1)]
# candidates per class in 2026 (a class with no candidate is "did not stand", not a 0% vote)
nc <- L[, .(n = uniqueN(candidate)), by = .(district, kls)]; nc22 <- R[, .(n = uniqueN(candidate)), by = .(district, kls)]
for (c0 in c("ONP", "GRN", "IND")) { S[, (paste0("stood_", tolower(c0), "_2026")) := district %in% nc[kls == c0]$district]
  S[, (paste0("stood_", tolower(c0), "_2022")) := district %in% nc22[kls == c0]$district] }
lead <- L[, .(v = sum(votes)), by = .(district, candidate, kls)][order(district, -v)][, .SD[1], by = district]
S <- merge(S, lead[, .(district, fp_leader_2026 = candidate, fp_leader_class_2026 = kls)], by = "district")
# 2022 final two (from the 2022 by-booth two-candidate file) and winner
T22 <- fread("output/booths-vic2026-ref-2cp.csv"); T22[is.na(votes), votes := 0L]; T22[, district := fixn(district)]; T22[, kls := classify_party(party)]
t22 <- T22[, .(v = sum(votes)), by = .(district, kls)][order(district, -v)]
t22 <- t22[, .(winner_2022 = kls[1], runner_up_2022 = if (.N > 1) kls[2] else NA_character_, tcp_winner_pct_2022 = round(100 * v[1] / sum(v), 2)), by = district]
# THE 2022 WINNER COMES FROM THE DECLARED RESULTS, never from adding up a booth file (29 Nov, 9am: the by-booth 2CP file
# sums to Coalition 50.12 in Pakenham, which Labor won; ITG caught 55/29/4 against the real 56/28/4). Where the booth
# sum disagrees with the declared winner, the declared winner stands and the booth-sum figures are flipped.
dw <- fread("external/elections/vec-2022-vic-winners.csv"); dw[, district := fixn(seat)]
t22 <- merge(t22, dw[, .(district, declared = winner)], by = "district", all.x = TRUE); stopifnot(!anyNA(t22$declared), nrow(t22) == 88L)
flip <- t22$winner_2022 != t22$declared
if (any(flip)) cat("WS6  booth-sum 2022 winner differs from the declared winner, declared used:", paste(sprintf("%s (booth sum %s %.2f, declared %s)", t22$district[flip], t22$winner_2022[flip], t22$tcp_winner_pct_2022[flip], t22$declared[flip]), collapse = "; "), "
")
t22[flip, `:=`(runner_up_2022 = winner_2022, tcp_winner_pct_2022 = round(100 - tcp_winner_pct_2022, 2))][, winner_2022 := declared][, declared := NULL]
stopifnot(identical(as.vector(table(t22$winner_2022)[c("ALP", "GRN", "LNP")]), c(56L, 4L, 28L)))   # the 2022 result
S <- merge(S, t22, by = "district", all.x = TRUE)
# 2026 two-candidate count so far (VEC seat-level totals)
tj <- jsonlite::fromJSON("C:/night28/tcpcheck/tcp-seat-totals.json", simplifyVector = FALSE)
t26 <- rbindlist(lapply(names(tj$seats), function(s) { r <- tj$seats[[s]]; v <- c(r[[1]]$votes, r[[2]]$votes); o <- order(-v)
  data.table(district = s, tcp_leader_2026 = r[[o[1]]]$party_class, tcp_trailer_2026 = r[[o[2]]]$party_class, tcp_leader_pct_2026 = round(100 * v[o[1]] / sum(v), 2),
             tcp_votes_2026 = sum(v), tcp_leader_candidate_2026 = r[[o[1]]]$candidate) }))
t26[, district := fixn(district)]; S <- merge(S, t26, by = "district", all.x = TRUE)
# like-for-like two-candidate swing only where the same two classes are counted in both years
S[, tcp_same_pair := !is.na(tcp_leader_2026) & mapply(function(a1, b1, a2, b2) setequal(c(a1, b1), c(a2, b2)), winner_2022, runner_up_2022, tcp_leader_2026, tcp_trailer_2026)]
S[, tcp_swing_to_2022_winner := ifelse(tcp_same_pair, round(ifelse(tcp_leader_2026 == winner_2022, tcp_leader_pct_2026, 100 - tcp_leader_pct_2026) - tcp_winner_pct_2022, 2), NA_real_)]
# the model's current call
nf <- jsonlite::fromJSON("C:/night28/forecast-night.json", simplifyVector = FALSE)
m <- rbindlist(lapply(nf$seats, function(s) data.table(district = s$seat, model_favourite = s$favourite, model_favourite_prob = round(s$favourite_prob, 3),
  model_final_two = paste(s$final_two$leader, "v", s$final_two$other), model_leader_tcp_q50 = s$final_two$leader_tcp$q50, model_counted_pct_of_expected = s$counted_pct)))
m[, district := fixn(district)]; S <- merge(S, m, by = "district"); stopifnot(nrow(S) == 88L)
S[, changed_hands := model_favourite != winner_2022]
enr <- fread("external/reference/vec/2026/enrolment/enrolment-2026.csv"); enr[, district := fixn(district)]; S <- merge(S, enr, by = "district"); stopifnot(nrow(S) == 88L)
S[, counted_pct_of_enrolment := round(100 * formal_votes_2026 / enrolment, 1)]
# demographics
C <- fread(file.path(CUTS, "census-wide-vic2026.csv")); setnames(C, "seat", "district"); C[, district := fixn(district)]; stopifnot(setequal(C$district, S$district))
# plain seat type (my definition, from the Census columns; printed with its counts so it can be argued with)
C[, seat_type := fifelse(metro == 1 & dwelling_separate_house < 55, "Inner Melbourne",
                 fifelse(metro == 1, "Outer Melbourne", fifelse(ind_agriculture >= 6, "Rural", "Regional city or town")))]
S <- merge(S, C, by = "district"); stopifnot(nrow(S) == 88L)
S[, margin_band_2022 := cut(tcp_winner_pct_2022 - 50, c(-Inf, 4, 8, 12, 16, Inf), c("0-4", "4-8", "8-12", "12-16", "16+"))]
setcolorder(S, c("district", "region", "metro", "seat_type", "winner_2022", "model_favourite", "model_favourite_prob", "changed_hands"))
fwrite(S, file.path(out, "what-swung-seats-vic2026.csv"))
cat(sprintf("WS1  seats %d, columns %d, snapshot %s; 2026 formal votes %s (%.1f%% of enrolment), 2022 %s\n", nrow(S), ncol(S), basename(snap),
            format(sum(S$formal_votes_2026), big.mark = ","), 100 * sum(S$formal_votes_2026) / sum(S$enrolment), format(sum(S$formal_votes_2022), big.mark = ",")))
cat("WS2  seat types:"); print(S[, .N, by = seat_type]); cat("WS3  changed hands (model favourite v 2022 winner):", sum(S$changed_hands), "\n"); print(S[changed_hands == TRUE, .N, by = .(winner_2022, model_favourite)][order(-N)])
st <- function(c0) sprintf("%s %+.1f", c0, sum(S[[paste0("fp_", c0, "_2026")]] * S$formal_votes_2026) / sum(S$formal_votes_2026) - sum(S[[paste0("fp_", c0, "_2022")]] * S$formal_votes_2022) / sum(S$formal_votes_2022))
cat("WS4  statewide first-preference change so far (points, raw counted votes, NOT matched booths):", paste(vapply(tolower(CL), st, ""), collapse = ", "), "\n")
mst <- function(c0) sprintf("%s %+.1f", c0, sum(M[[paste0("m_", c0, "_2026")]] * M$mv_2026) / sum(M$mv_2026) - sum(M[[paste0("m_", c0, "_2022")]] * M$mv_2022) / sum(M$mv_2022))
cat("WS4b statewide MATCHED change (same booths and vote types both years):", paste(vapply(tolower(CL), mst, ""), collapse = ", "), "| matched votes 2026", format(sum(M$mv_2026), big.mark = ","), "
")
cat("WS4c matched share of each seat's 2026 votes: min", min(S$matched_share_of_2026_votes), "median", median(S$matched_share_of_2026_votes), "
")
cat("WS5  One Nation stood in", sum(S$stood_onp_2026), "seats in 2026 and", sum(S$stood_onp_2022), "in 2022; same-pair two-candidate seats:", sum(S$tcp_same_pair), "\n")
print(S[order(swing_alp)][1:5, .(district, seat_type, fp_alp_2022, fp_alp_2026, swing_alp, swing_lnp, swing_onp, counted_pct_of_enrolment)])
print(S[order(-swing_onp)][1:5, .(district, seat_type, fp_onp_2022, fp_onp_2026, swing_onp, swing_alp, swing_lnp)])
saveRDS(list(S = S, snap = basename(snap)), file.path(out, "seats.rds"))
