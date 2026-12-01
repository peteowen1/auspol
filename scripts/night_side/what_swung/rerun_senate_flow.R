# OUR FINAL PRE-ELECTION FORECAST, RE-RUN WITH TODAY'S FIX (Pete, 1 Dec 2026): "Ours, re-run with fixes (after the fact)".
# The one change that moves the pre-election forecast is AUSPOL_ONP_FLOW_SENATE=1 (shipped 1 Dec, 4c478501): every
# per-seat Coalition v One Nation flow split starts from the 2025 federal Senate ballots (R/onp_flow_senate.R) and then
# moves toward past contests. Everything else (primaries, uncertainty, seeds, draws) is the published polling-day state.
#   Rscript scripts/night_side/what_swung/rerun_senate_flow.R
# Reads the UNTOUCHED polling-day state (C:/night28/replay70/orig/night-state-vic-2026.rds, saved 27 Nov 17:39 UTC; the
# copy in C:/night28/ has since been edited for a what-if). Rebuilds the per-seat flow cells the way fit_seats_full.R does
# (xgb_flow_conditional_override_for() then htv_flow_override(); flow carry was off), once with the switch at 0 and once
# at 1, and simulates both with the forecast's own settings at its own size (100,000 runs on swd_all, seed 42).
# Identity checks: switch 0 must reproduce the saved cells (RR1) and the published seat probabilities (RR3).
# Writes: docs/benchmarks/vic2026/rerun-2026-12-01/ours-rerun-calls.csv (district, call_class, prob; prob > 0 rows, as
# ours-calls.csv) and ours-rerun-tcp-pairs.csv (the fit_seats_full.R TCP2 table: seat, a, b, p_pair, a_tcp_q05/q50/q95).
options(auspol.root = normalizePath(".")); suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
source("scripts/published_flags.R")
st <- readRDS("C:/night28/replay70/orig/night-state-vic-2026.rds")
cat("RR0 state saved_at", st$saved_at, "| swd_all rows", nrow(st$swd_all), "| seed", st$seed, "| card mix", !is.null(st$htv_card), "\n")
stopifnot(identical(st$saved_at, "2026-11-27T17:39:44+0000"), is.null(st$htv_card), nrow(st$swd_all) == 100000L)
seats <- rownames(st$shares)
build <- function(sw) {
  Sys.setenv(AUSPOL_ONP_FLOW_SENATE = sw); apply_published_flags()
  cat("RR0 AUSPOL_ONP_FLOW_SENATE =", Sys.getenv("AUSPOL_ONP_FLOW_SENATE"), "| AUSPOL_ONP_FLOW_CAL =", Sys.getenv("AUSPOL_ONP_FLOW_CAL"),
      "| AUSPOL_FLOW_CARRY =", Sys.getenv("AUSPOL_FLOW_CARRY"), "| AUSPOL_HTV_FINAL3 =", Sys.getenv("AUSPOL_HTV_FINAL3"), "\n")
  ov <- xgb_flow_conditional_override_for(st$shares, "vic2026", "vic2022", "vic")
  htv_flow_override(ov, st$fm, "vic2026", seats)
}
flat <- function(ov) { d <- rbindlist(lapply(names(ov), function(s) if (!is.null(ov[[s]])) rbindlist(lapply(names(ov[[s]]), function(k)
  data.table(seat = s, cell = k, to = names(ov[[s]][[k]]), v = unname(ov[[s]][[k]])))))); setkeyv(d, c("seat", "cell", "to")); d }
ov0 <- build("0"); ov1 <- build("1")
F0 <- flat(ov0); FS <- flat(st$htv_ov); F1 <- flat(ov1)
m <- merge(FS, F0, by = c("seat", "cell", "to"), all = TRUE, suffixes = c(".pub", ".re"))
cat(sprintf("RR1 identity, switch 0 against the published cells: %d cells published, %d rebuilt, %d unmatched, max abs diff %.3g points; identical() %s\n",
            nrow(FS), nrow(F0), sum(is.na(m$v.pub) | is.na(m$v.re)), max(abs(m$v.pub - m$v.re), na.rm = TRUE), identical(unclass(ov0), unclass(st$htv_ov))))
m1 <- merge(F0, F1, by = c("seat", "cell", "to"), suffixes = c(".0", ".1"))
cat(sprintf("RR2 switch 1 moved %d of %d cell values (by > 1e-9) in %d keys\n", sum(abs(m1$v.1 - m1$v.0) > 1e-9), nrow(m1),
            uniqueN(m1[abs(v.1 - v.0) > 1e-9, paste(seat, cell)])))
lab <- function(F) { x <- F[F$cell == "ALP|LNP+ONP" & F$to == "LNP"]$v; sprintf("n %d, median %.1f%%, range %.1f-%.1f", length(x), median(x), min(x), max(x)) }
cat("RR2 Labor-excluded Coalition v One Nation cell (ALP|LNP+ONP, share to the Coalition): published", lab(FS), "| re-run", lab(F1), "\n")
print(m1[abs(v.1 - v.0) > 1e-9 & seat == seats[1]])
run <- function(ov) simulate_seat_contests(seat_cluster = st[["seat_cluster"]], cluster_rho = st[["cluster_rho"]],
  level_sd = st$level_sd, sd_override = st$sdo, level_mult = st$level_mult, st$shares, st$fm, party_sd = st$psd, statewide_draws = st$swd_all,
  seat_sd = st$seat_sd, n_sims = nrow(st$swd_all), breakout_p = st$bo$p, breakout_q = st$bo$q, coalition_split = st$coalition_split, error_q = st$error_q,
  smooth = st$smooth, seed = st$seed, party_cor = st$party_cor, shrink = st$shrink, conditional_override = ov,
  conditional_override_sd = attr(ov, "sd"), fallback_smooth = st$fb_smooth, shrink_k = st$shrink_k, flow_sd = st$flow_sd,
  surge_h = st$surge_h, surge_party = st$surge_party, surge_from_zero = st$surge_from_zero, surge_mu = st$surge_mu, surge_sd = st$surge_sd, keep_fp = FALSE)
pairs_of <- function(sim) rbindlist(lapply(seq_len(ncol(sim$tcp_winner)), function(j) {   # fit_seats_full.R TCP2, same rules
  w <- sim$tcp_winner[, j]; r <- sim$tcp_runnerup[, j]; sh2 <- sim$tcp_share[, j]
  ok <- !is.na(w) & !is.na(r) & is.finite(sh2); if (!any(ok)) return(NULL)
  pair <- ifelse(w < r, paste(w, r, sep = "|"), paste(r, w, sep = "|"))
  tb <- table(pair[ok]); tb <- tb[order(-as.numeric(tb), names(tb))]
  tb <- tb[as.numeric(tb) / length(w) >= 0.01 | names(tb) == names(tb)[1]]
  rbindlist(lapply(names(tb), function(pr) {
    k <- ok & pair == pr; ab <- strsplit(pr, "|", fixed = TRUE)[[1]]
    lead <- ab[which.max(c(sum(w[k] == ab[1]), sum(w[k] == ab[2])))]; other <- ab[-match(lead, ab)]
    q <- stats::quantile(100 * ifelse(w[k] == lead, sh2[k], 1 - sh2[k]), c(0.05, 0.5, 0.95), names = FALSE)
    if (identical(lead, other)) q[] <- NA_real_
    data.table(seat = colnames(sim$tcp_winner)[j], a = lead, b = other, p_pair = round(mean(k), 4),
               a_tcp_q05 = round(q[1], 2), a_tcp_q50 = round(q[2], 2), a_tcp_q95 = round(q[3], 2)) })) }))
res <- list()
for (sw in c("0", "1")) { t0 <- proc.time()[["elapsed"]]; sim <- run(if (sw == "0") st$htv_ov else ov1)
  res[[sw]] <- list(wp = as.data.table(sim$win_prob), pairs = pairs_of(sim), totals = colMeans(sim$totals))
  rm(sim); gc(verbose = FALSE); cat(sprintf("RR3 switch %s simulated in %.0f s\n", sw, proc.time()[["elapsed"]] - t0)) }
nk <- function(x) gsub("[^a-z]", "", tolower(x))
pub <- fread("docs/benchmarks/vic2026/2026-11-28/ours-calls.csv")
w0 <- res[["0"]]$wp[prob > 0]; w0[, district := pub$district[match(nk(seat), nk(pub$district))]]
stopifnot(!anyNA(w0$district), uniqueN(w0$district) == 88L)
cmp <- merge(pub, w0[, .(district, call_class = party, prob0 = prob)], by = c("district", "call_class"), all = TRUE)
cat(sprintf("RR3 identity, switch 0 against the published seat probabilities (ours-calls.csv): %d rows, %d unmatched, max abs diff %.3g\n",
            nrow(cmp), sum(is.na(cmp$prob) | is.na(cmp$prob0)), max(abs(cmp$prob - cmp$prob0), na.rm = TRUE)))
fz <- jsonlite::fromJSON("C:/night28/forecast-vic2026-final.json", simplifyVector = FALSE)$seats
pq <- rbindlist(lapply(fz, function(s) rbindlist(lapply(s$final_twos, function(t) data.table(seat = s$seat, a = t$a, b = t$b, p_pub = t$p_pair,
  q50_pub = if (is.null(t$a_tcp)) NA_real_ else t$a_tcp$q50)))))
p0 <- merge(pq, res[["0"]]$pairs, by = c("seat", "a", "b"), all = TRUE)
cat(sprintf("RR4 identity, switch 0 final-two pairs against the published file: %d pairs published, %d rebuilt, %d unmatched, max abs diff p_pair %.3g, a_tcp q50 %.3g\n",
            nrow(pq), nrow(res[["0"]]$pairs), sum(is.na(p0$p_pub) | is.na(p0$p_pair)), max(abs(p0$p_pub - p0$p_pair), na.rm = TRUE),
            max(abs(p0$q50_pub - p0$a_tcp_q50), na.rm = TRUE)))
cat("RR5 expected seats, published re-run (switch 0):", paste(sprintf("%s %.1f", names(res[["0"]]$totals), res[["0"]]$totals), collapse = ", "), "\n")
cat("RR5 expected seats, with the Senate anchor (1):  ", paste(sprintf("%s %.1f", names(res[["1"]]$totals), res[["1"]]$totals), collapse = ", "), "\n")
w1 <- res[["1"]]$wp[prob > 0]; w1[, district := pub$district[match(nk(seat), nk(pub$district))]]
fav <- function(w) w[order(-prob)][!duplicated(district)][, .(district, party, prob)]
ch <- merge(fav(w0), fav(w1), by = "district", suffixes = c(".0", ".1"))
cat("RR6 seats whose favourite changed:\n"); print(ch[party.0 != party.1])
OUT <- "docs/benchmarks/vic2026/rerun-2026-12-01"; dir.create(OUT, showWarnings = FALSE, recursive = TRUE)
fwrite(w1[order(district, party),.(district, call_class = party, prob)], file.path(OUT, "ours-rerun-calls.csv"))
fwrite(res[["1"]]$pairs, file.path(OUT, "ours-rerun-tcp-pairs.csv"))
cat("RR7 wrote", file.path(OUT, "ours-rerun-calls.csv"), nrow(w1), "rows;", file.path(OUT, "ours-rerun-tcp-pairs.csv"), nrow(res[["1"]]$pairs), "pairs\n")
