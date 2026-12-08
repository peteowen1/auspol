# NSW 2023 OPV live election-night rehearsal (prep for NSW 2027, 13 March 2027).
#
# Replays real 93-seat NSW 2023 booth-level first preferences (output/booths/nsw2023-booth-fp.csv)
# and booth-level 2CP counts (output/booths/nsw2023-booth-tcp.csv, built by
# scripts/build_nsw2023_booth_tcp.py) across progressive count fractions (15%, 35%, 60%, 85%, 100%)
# through the live-night OPV pipeline:
#   - night_booth_update() using nsw2019 booth reference
#   - night_tcp_obs(..., opv = TRUE) measuring live exhaustion & conditional flow
#   - night_all_pair_flows_est(..., opv = TRUE) learning all finalist pairs (ALP|LNP, IND|LNP, ALP|IND, ALP|GRN)
#
# Usage:
#   Rscript scripts/night_replay_nswec.R

options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
suppressMessages(library(data.table))

fp_f <- out_path("booths", "nsw2023-booth-fp.csv")
tcp_f <- out_path("booths", "nsw2023-booth-tcp.csv")
ref_f <- out_path("booths", "nsw2019-booth-fp.csv")
stopifnot(file.exists(fp_f), file.exists(tcp_f), file.exists(ref_f))

fp <- fread(fp_f, showProgress = FALSE)
tcp <- fread(tcp_f, showProgress = FALSE)
ref <- fread(ref_f, showProgress = FALSE)

# Standardize column names to night_booth_update / night_tcp_obs contract
if (!"booth_type" %in% names(fp) && "vote_type" %in% names(fp)) fp[, booth_type := tolower(vote_type)]
if (!"booth_type" %in% names(ref) && "vote_type" %in% names(ref)) ref[, booth_type := tolower(vote_type)]
if (!"party" %in% names(fp) && "party_raw" %in% names(fp)) fp[, party := party_raw]
if (!"party" %in% names(ref) && "party_raw" %in% names(ref)) ref[, party := party_raw]
if (!"party_raw" %in% names(tcp) && "party" %in% names(tcp)) tcp[, party_raw := party]
if (!"vote_type" %in% names(tcp) && "booth_type" %in% names(tcp)) tcp[, vote_type := booth_type]

# Build ground-truth 2023 final 2CP winner & share per seat
tcp[, cls := classify_party(party_raw)]
truth <- tcp[, .(v = sum(votes, na.rm = TRUE)), by = .(district, cls)][order(district, -v)]
truth_top <- truth[, {
  if (.N >= 2L) .(a = cls[1], b = cls[2], va = as.numeric(v[1]), vb = as.numeric(v[2]), share_a = as.numeric(v[1]) / as.numeric(v[1] + v[2]))
  else .(a = cls[1], b = NA_character_, va = as.numeric(v[1]), vb = 0, share_a = 1)
}, by = district]

# Build a clean prior share matrix from nsw2019 reference (swung to 2023 statewide approx or flat prior)
ref[, cls := classify_party(party)]
p19 <- ref[, .(v = sum(votes, na.rm = TRUE)), by = .(district, cls)]
p19[, pct := 100 * v / sum(v), by = district]
seats <- sort(unique(truth_top$district))
clss <- c("ALP", "LNP", "GRN", "ONP", "IND", "OTH")
prior_m <- matrix(0, nrow = length(seats), ncol = length(clss), dimnames = list(seats, clss))
for (i in seq_len(nrow(p19))) {
  s <- p19$district[i]; cc <- p19$cls[i]
  if (s %in% seats && cc %in% clss) prior_m[s, cc] <- p19$pct[i]
}
rs <- rowSums(prior_m); prior_m[rs == 0, c("ALP", "LNP")] <- 50
prior_m <- 100 * prior_m / rowSums(prior_m)
prior_sd <- matrix(5, nrow = length(seats), ncol = length(clss), dimnames = list(seats, clss))

# Order ordinary booths deterministically by size (small-to-large, mimicking real election night)
fp[, unit := fifelse(booth_type == "ordinary", booth, booth_type)]
units_tbl <- fp[, .(tv = sum(votes, na.rm = TRUE), is_ord = booth_type[1] == "ordinary"), by = .(district, unit)]
setorder(units_tbl, district, -is_ord, tv)
units_tbl[, cum_frac := cumsum(tv) / sum(tv), by = district]

cat(sprintf("NSW2023 OPV LIVE REHEARSAL | %d seats | %s FP rows | %s 2CP rows\n",
            length(seats), format(nrow(fp), big.mark = ","), format(nrow(tcp), big.mark = ",")))
cat(sprintf("%-6s | %5s | %7s | %8s | %8s | %8s | %s\n",
            "Frac", "Seats", "2CP MAE", "Call Acc", "Med Exh", "Pairs", "All-pair rows"))
cat(strrep("-", 78), "\n")

for (frac in c(0.15, 0.35, 0.60, 0.85, 1.00)) {
  rep_u <- units_tbl[cum_frac <= frac | (frac == 1.00), .(district, unit)]
  # Ensure every seat has at least 1 reported unit at frac=0.15
  first_u <- units_tbl[, .SD[1L], by = district][, .(district, unit)]
  rep_u <- unique(rbind(rep_u, first_u))

  live_sub <- copy(fp)
  live_sub[, is_rep := paste(district, unit) %in% paste(rep_u$district, rep_u$unit)]
  live_sub[is_rep == FALSE, votes := 0]
  live_sub[, c("unit", "is_rep") := NULL]

  tcp_sub <- copy(tcp)
  tcp_sub[, unit := fifelse(vote_type == "ordinary", booth, vote_type)]
  tcp_sub <- tcp_sub[paste(district, unit) %in% paste(rep_u$district, rep_u$unit)]
  tcp_sub[, unit := NULL]

  nu <- night_booth_update(prior_m, prior_sd, 1, live_sub, ref, reported = rep_u, total = "table")
  obs <- night_tcp_obs(tcp_sub, live_sub, nu$units, nu$shares, opv = TRUE)
  ap <- night_all_pair_flows_est(tcp_sub, live_sub, nu$units, opv = TRUE)

  # Compare obs$share_a (OPV flow-projected 2CP share) vs actual 2023 final 2CP share
  m <- merge(obs, truth_top, by.x = "seat", by.y = "district", suffixes = c(".obs", ".truth"))
  # Align direction to truth's winner `a.truth`
  m[, pred_a := fifelse(a.obs == a.truth, share_a.obs, fifelse(b.obs == a.truth, 1 - share_a.obs, NA_real_))]
  ok <- m[is.finite(pred_a)]
  mae <- 100 * mean(abs(ok$pred_a - ok$share_a.truth))
  acc <- mean((ok$pred_a >= 0.5) == (ok$share_a.truth >= 0.5))
  med_exh <- 100 * stats::median(obs$exhaust[is.finite(obs$exhaust)], na.rm = TRUE)
  n_pairs <- length(unique(ap$pair))
  cat(sprintf("%5.0f%% | %5d | %6.2fpp | %7.1f%% | %7.1f%% | %8d | %d (%s)\n",
              100 * frac, nrow(ok), mae, 100 * acc, med_exh, n_pairs, nrow(ap),
              paste(sort(unique(ap$pair)), collapse = ",")))
}
