# WHAT IF WE HAD HAD THE PRIMARIES RIGHT? (Pete, 29 Nov 2026)
# Reruns the pre-election seat simulation from the saved pre-election state (the same call the night runner makes before
# any votes are counted), changing ONE thing at a time:
#   A  as published                              (should reproduce the published forecast)
#   B  statewide level corrected                 (every seat shifted by the same amount per party, so the 88 seats add up
#                                                 to the result so far; our seat pattern, our flows, our uncertainty)
#   C  each seat's primaries set to the result   (2022 result + that seat's like-for-like swing; our flows)
#   +flow  the same with the Coalition v One Nation preference flow set to what was counted (FLOW, default 0.807):
#          in runs whose final two are those two, the Coalition's share = its primary + FLOW x everyone else's.
# Seats are counted from each run's count winner (tcp_winner), the same way for every row.
options(auspol.root = normalizePath(".")); suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
a <- commandArgs(TRUE); sims <- if (length(a) >= 1) as.integer(a[1]) else 20000L; FLOW <- if (length(a) >= 2) as.numeric(a[2]) else 0.807
TAG <- if (length(a) >= 3) a[3] else ""   # a tag keeps a side run (another flow, fewer sims) from overwriting the main table
st <- readRDS("C:/night28/night-state-vic-2026.rds"); S <- readRDS("C:/night28/swung/seats.rds")$S
CL <- colnames(st$shares); nk <- function(x) gsub("[^a-z]", "", tolower(x)); seats <- rownames(st$shares)
S <- S[match(nk(seats), nk(S$district))]; stopifnot(!anyNA(S$district), nrow(S) == 88L)
actual <- sapply(CL, function(c0) S[[paste0("fp_", tolower(c0), "_2022")]] + S[[paste0("mswing_", tolower(c0))]]); rownames(actual) <- seats
actual[actual < 0] <- 0; actual <- 100 * actual / rowSums(actual)
w <- S$formal_votes_2022; lvl <- function(M) colSums(M * w) / sum(w)
delta <- lvl(actual) - lvl(st$shares)
cat("CF0 pre-election seats added up:", paste(sprintf("%s %.1f", CL, lvl(st$shares)), collapse = ", "), "\n")
cat("CF0 result so far:              ", paste(sprintf("%s %.1f", CL, lvl(actual)), collapse = ", "), "\n")
cat("CF0 shift applied in B:         ", paste(sprintf("%s %+.1f", CL, delta), collapse = ", "), "\n")
cat("CF0 statewide draws (swd) column means:", paste(sprintf("%.2f", colMeans(st$swd)), collapse = ", "), " (near 0 = deviations; near the level = absolute)\n")
swd_abs <- any(abs(colMeans(st$swd)) > 5)
shiftB <- function(M) { X <- sweep(M, 2, delta, "+"); X[M == 0] <- 0; X[X < 0] <- 0; 100 * X / rowSums(X) }   # a class that is not standing stays at 0
run <- function(shares, swd) simulate_seat_contests(seat_cluster = st[["seat_cluster"]], cluster_rho = st[["cluster_rho"]],
  level_sd = st$level_sd, sd_override = st$sdo, level_mult = st$level_mult, shares, st$fm, party_sd = st$psd, statewide_draws = swd,
  seat_sd = st$seat_sd, n_sims = sims, breakout_p = st$bo$p, breakout_q = st$bo$q, coalition_split = st$coalition_split, error_q = st$error_q,
  smooth = st$smooth, seed = st$seed, party_cor = st$party_cor, shrink = st$shrink, conditional_override = st$htv_ov,
  conditional_override_sd = attr(st$htv_ov, "sd"), fallback_smooth = st$fb_smooth, shrink_k = st$shrink_k, flow_sd = st$flow_sd,
  surge_h = st$surge_h, surge_party = st$surge_party, surge_from_zero = st$surge_from_zero, surge_mu = st$surge_mu, surge_sd = st$surge_sd, keep_fp = TRUE)
swd0 <- st$swd[seq_len(min(sims, nrow(st$swd))), , drop = FALSE]; if (nrow(swd0) < sims) sims <- nrow(swd0)
tally <- function(W) { tb <- sapply(c("LNP", "ALP", "ONP", "GRN", "IND"), function(p) rowSums(W == p, na.rm = TRUE))
  c(colMeans(tb), `LNP 45+` = mean(tb[, "LNP"] >= 45), LNP_q05 = unname(quantile(tb[, "LNP"], 0.05)), LNP_q95 = unname(quantile(tb[, "LNP"], 0.95))) }
flowfix <- function(sim) { W <- sim$tcp_winner; R <- sim$tcp_runnerup
  for (j in seq_len(ncol(W))) { hit <- which((W[, j] == "LNP" & R[, j] == "ONP") | (W[, j] == "ONP" & R[, j] == "LNP")); if (!length(hit)) next
    l <- sim$fp_draws[hit, j, "LNP"]; o <- sim$fp_draws[hit, j, "ONP"]; W[hit, j] <- ifelse(l + FLOW * (100 - l - o) > 50, "LNP", "ONP") }
  W }
out <- list(); fav <- list()
sc <- list(`A  as published` = list(st$shares, swd0), `B  statewide level corrected` = list(shiftB(st$shares), if (swd_abs) sweep(swd0, 2, delta, "+") else swd0),
           `C  each seat's primaries set to the result` = list(actual, if (swd_abs) sweep(swd0, 2, delta, "+") else swd0))
for (nm in names(sc)) { t0 <- proc.time()[["elapsed"]]; sim <- run(sc[[nm]][[1]], sc[[nm]][[2]])
  if (nm == names(sc)[1]) cat(sprintf("CF1 check, A from the simulation's own totals: %s (published: LNP 44.7, ALP 20.7, ONP 15.8, GRN 6.5)\n", paste(sprintf("%s %.1f", colnames(sim$totals), colMeans(sim$totals)), collapse = ", ")))
  out[[nm]] <- tally(sim$tcp_winner); Wf <- flowfix(sim); out[[paste0(sub("^(.)  ", "\\1+ ", nm), ", and the counted preference flow")]] <- tally(Wf)
  fav[[nm]] <- apply(sim$tcp_winner, 2, function(v) names(which.max(table(v)))); fav[[paste0(nm, "+flow")]] <- apply(Wf, 2, function(v) names(which.max(table(v))))
  cat(sprintf("CF2 %s done in %.0f s\n", nm, proc.time()[["elapsed"]] - t0)) }
T <- round(do.call(rbind, out), 1); cat("\nCF3 expected seats (", sims, "runs each; LNP 45+ = share of runs with a Coalition majority; q05-q95 = the Coalition's 90% range):\n"); print(T)
nf <- jsonlite::fromJSON("C:/night28/forecast-night.json", simplifyVector = FALSE); now <- setNames(vapply(nf$seats, function(s) s$favourite, ""), nk(vapply(nf$seats, function(s) s$seat, "")))[nk(seats)]
cat("\nCF4 seats where each version's favourite equals the party ahead now (of 88):\n"); print(sapply(fav, function(f) sum(f == now)))
fwrite(data.table(scenario = rownames(T), T), paste0("C:/night28/swung/what-swung-counterfactual-vic2026", TAG, ".csv"))
saveRDS(list(T = T, fav = fav, delta = delta, sims = sims, flow = FLOW), paste0("C:/night28/swung/counterfactual", TAG, ".rds"))
