# WHAT DID THE SEAT-STEP DRIFT COST? (Pete, 29 Nov 2026)
# The final forecast's 88 seats averaged Labor 22.42, Coalition 31.01, One Nation 20.35 against its own statewide level
# of 21.66, 31.75, 21.19 (build log SMN1 / FJ7). This reruns the pre-election seat simulation from the saved state with
# every seat shifted by the same amount per class so the seats average the level again, and compares with the forecast
# as published. It is NOT a refit with the trees served the blended level (that needs the 27 Nov inputs rebuilt); it
# measures what removing the whole drift, by a uniform shift, is worth.
#   Rscript scripts/night_side/what_swung/counterfactual_drift.R [sims]
options(auspol.root = normalizePath(".")); suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
a <- commandArgs(TRUE); sims <- if (length(a) >= 1) as.integer(a[1]) else 20000L
st <- readRDS("C:/night28/night-state-vic-2026.rds"); S <- readRDS("C:/night28/swung/seats.rds")$S
CL <- colnames(st$shares); nk <- function(x) gsub("[^a-z]", "", tolower(x)); seats <- rownames(st$shares)
S <- S[match(nk(seats), nk(S$district))]; stopifnot(!anyNA(S$district), nrow(S) == 88L)
actual <- sapply(CL, function(c0) S[[paste0("fp_", tolower(c0), "_2022")]] + S[[paste0("mswing_", tolower(c0))]]); rownames(actual) <- seats
actual[actual < 0] <- 0; actual <- 100 * actual / rowSums(actual)
# the level the seats were built on (build log: FP0 and LL3, final forecast run 46042377943)
level <- c(ALP = 21.66, LNP = 31.75, GRN = 14.53, ONP = 21.19, IND = 3.53, OTH_RIGHT = 4.29, OTH = 3.05)[CL]; stopifnot(!anyNA(level), abs(sum(level) - 100) < 0.05)
now_mean <- colMeans(st$shares); delta <- level - now_mean
cat("CD0 seats' plain mean as published:", paste(sprintf("%s %.2f", CL, now_mean), collapse = ", "), "\n")
cat("CD0 level:                         ", paste(sprintf("%s %.2f", CL, level), collapse = ", "), "\n")
cat("CD0 shift applied to every seat:   ", paste(sprintf("%s %+.2f", CL, delta), collapse = ", "), "\n")
shift <- function(M) { X <- sweep(M, 2, delta, "+"); X[M == 0] <- 0; X[X < 0] <- 0; 100 * X / rowSums(X) }
fixed <- shift(st$shares); cat("CD1 seats' plain mean after the shift:", paste(sprintf("%s %.2f", CL, colMeans(fixed)), collapse = ", "), "\n")
w <- S$formal_votes_2022
rm5 <- function(M) { five <- function(X) cbind(ALP = X[, "ALP"], LNP = X[, "LNP"], GRN = X[, "GRN"], ONP = X[, "ONP"], REST = rowSums(X[, setdiff(CL, c("ALP", "LNP", "GRN", "ONP")), drop = FALSE]))
  P <- five(M); A <- five(actual); c(weighted = sqrt(sum(A * (P - A)^2) / sum(A)), lean_alp = weighted.mean(P[, "ALP"] - A[, "ALP"], w), lean_lnp = weighted.mean(P[, "LNP"] - A[, "LNP"], w),
                                    lean_onp = weighted.mean(P[, "ONP"] - A[, "ONP"], w)) }
cat("\nCD2 seat first-preference accuracy against the result so far (weighted RMSE over five classes, points; lower is better; lean = forecast minus result):\n")
print(round(rbind(`as published` = rm5(st$shares), `drift removed` = rm5(fixed)), 2))
run <- function(shares) simulate_seat_contests(seat_cluster = st[["seat_cluster"]], cluster_rho = st[["cluster_rho"]],
  level_sd = st$level_sd, sd_override = st$sdo, level_mult = st$level_mult, shares, st$fm, party_sd = st$psd, statewide_draws = swd0,
  seat_sd = st$seat_sd, n_sims = sims, breakout_p = st$bo$p, breakout_q = st$bo$q, coalition_split = st$coalition_split, error_q = st$error_q,
  smooth = st$smooth, seed = st$seed, party_cor = st$party_cor, shrink = st$shrink, conditional_override = st$htv_ov,
  conditional_override_sd = attr(st$htv_ov, "sd"), fallback_smooth = st$fb_smooth, shrink_k = st$shrink_k, flow_sd = st$flow_sd,
  surge_h = st$surge_h, surge_party = st$surge_party, surge_from_zero = st$surge_from_zero, surge_mu = st$surge_mu, surge_sd = st$surge_sd, keep_fp = TRUE)
swd0 <- st$swd[seq_len(min(sims, nrow(st$swd))), , drop = FALSE]; if (nrow(swd0) < sims) sims <- nrow(swd0)
# the statewide draws are absolute levels centred on the level itself; the level does not change here, so they are left alone
cat("CD1b statewide draws, column means (should sit on the level, not on the drifted seat means):", paste(sprintf("%s %.2f", colnames(st$swd), colMeans(st$swd)), collapse = ", "), "
")
tally <- function(W) { tb <- sapply(c("LNP", "ALP", "ONP", "GRN", "IND"), function(p) rowSums(W == p, na.rm = TRUE)); c(colMeans(tb), `LNP 45+` = mean(tb[, "LNP"] >= 45)) }
nf <- jsonlite::fromJSON("C:/night28/forecast-night.json", simplifyVector = FALSE); now <- setNames(vapply(nf$seats, function(s) s$favourite, ""), nk(vapply(nf$seats, function(s) s$seat, "")))[nk(seats)]
out <- list(); fav <- list(); pw <- list()
for (nm in c("as published", "drift removed")) { sim <- run(if (nm == "as published") st$shares else fixed); W <- sim$tcp_winner
  out[[nm]] <- tally(W); fav[[nm]] <- apply(W, 2, function(v) names(which.max(table(v))))
  pw[[nm]] <- vapply(seq_len(ncol(W)), function(j) mean(W[, j] == now[j], na.rm = TRUE), 0) }
cat("\nCD3 expected seats (", sims, "runs each; LNP 45+ = share of runs with a Coalition majority):\n"); print(round(do.call(rbind, out), 2))
cat("\nCD4 favourites that match the party ahead now (of 88):", paste(sprintf("%s %d", names(fav), vapply(fav, function(f) sum(f == now), 0L)), collapse = "; "), "\n")
ll <- function(p) -mean(log(pmax(p, 1e-6)))
cat("CD5 seat log loss against the party ahead now (lower is better; a provisional target, several seats are close):", paste(sprintf("%s %.4f", names(pw), vapply(pw, ll, 0)), collapse = "; "), "\n")
ch <- which(fav[[1]] != fav[[2]]); cat("CD6 seats whose favourite changes:", if (length(ch)) paste(sprintf("%s %s->%s (ahead now %s)", seats[ch], fav[[1]][ch], fav[[2]][ch], now[ch]), collapse = "; ") else "none", "\n")
fwrite(data.table(scenario = names(out), round(do.call(rbind, out), 2)), "C:/night28/swung/what-swung-counterfactual-drift-vic2026.csv")
