# VICTORIA 2026 AFTER THE FACT for AUSPOL_ONP_FLOW_SENATE_COND and AUSPOL_ONP_FLOW_TCP_HIST
# (docs/plans/prereg-onp-flow-vic-conditioned-2026-12-01.md), copied from rerun_senate_gap.R (same polling-day state,
# same flow-cell build, same simulation settings, gap "0" throughout).
#   Rscript scripts/night_side/what_swung/rerun_onp_cond.R [n_sims] [arms]
# Arms "COND:TCP:SHARED": "0:0:0" = the shipped config (Senate anchor alone), "0:0:1" the anchor also in the shared
# tables (prereg amendment 1), "1:0:x" conditioned rate, "x:1:x" composites (must equal the same arm with TCP 0 exactly:
# vic2026's own composites are the target's and may never reach its history).
# For each: the Labor-excluded Coalition v One Nation cell (ALP|LNP+ONP, median over seats), the multi-survivor
# Greens-excluded cell with Labor alive (GRN|ALP+LNP+ONP), a deterministic count of the published primaries in the 14
# seats the count decided Coalition v One Nation, and the simulation's median Coalition two-candidate share in that
# pair, mean over the 14. Count: 60.6 (tcp-seat-totals.json). Writes nothing outside C:/night28/swung/. Codes RC*.
args <- commandArgs(TRUE)
NS <- if (length(args) >= 1) as.integer(args[1]) else 100000L
ARMS <- if (length(args) >= 2) strsplit(args[2], ",")[[1]] else c("0:0:0", "0:0:1", "1:0:0", "1:0:1", "0:1:0", "1:1:1")
options(auspol.root = normalizePath(".")); suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
source("scripts/published_flags.R")
st <- readRDS("C:/night28/replay70/orig/night-state-vic-2026.rds")
stopifnot(identical(st$saved_at, "2026-11-27T17:39:44+0000"), is.null(st$htv_card), nrow(st$swd_all) == 100000L)
seats <- rownames(st$shares)
S14 <- c("Bass", "Eildon", "Euroa", "Gippsland East", "Gippsland South", "Lowan", "Mildura", "Morwell", "Murray Plains",
         "Narracan", "Ovens Valley", "Pakenham", "Shepparton", "South-West Coast")
nk <- function(x) gsub("[^a-z]", "", tolower(x))
stopifnot(all(nk(S14) %in% nk(seats)))
TT <- jsonlite::fromJSON(election_data_path("vic2026-tcp-inputs/tcp-seat-totals.json"), simplifyVector = FALSE)$seats   # frozen copy (built 1 Dec 5:52pm)
cnt <- vapply(S14, function(s) { t <- TT[[s]]; cl <- vapply(t, function(z) z$party_class, ""); t[[which(cl == "LNP")]]$pct }, 0)
cat(sprintf("RC0 count: mean Coalition share in the 14 Coalition v One Nation seats %.1f\n", mean(cnt)))
build <- function(gp) {
  ct <- c(strsplit(gp, ":", fixed = TRUE)[[1]], "0", "0")[1:3]
  Sys.setenv(AUSPOL_ONP_FLOW_SENATE_SHARED = ct[3]); Sys.setenv(AUSPOL_ONP_FLOW_SENATE = "1", AUSPOL_ONP_FLOW_SENATE_GAP = "0", AUSPOL_ONP_FLOW_SENATE_COND = ct[1],
             AUSPOL_ONP_FLOW_TCP_HIST = ct[2]); apply_published_flags()
  cat("RC0 AUSPOL_ONP_FLOW_SENATE =", Sys.getenv("AUSPOL_ONP_FLOW_SENATE"), "| _GAP =", Sys.getenv("AUSPOL_ONP_FLOW_SENATE_GAP"),
      "| _COND =", Sys.getenv("AUSPOL_ONP_FLOW_SENATE_COND"), "| AUSPOL_ONP_FLOW_TCP_HIST =", Sys.getenv("AUSPOL_ONP_FLOW_TCP_HIST"),
      "| AUSPOL_ONP_FLOW_CAL =", Sys.getenv("AUSPOL_ONP_FLOW_CAL"), "\n")
  lg <- utils::capture.output(ov <- xgb_flow_conditional_override_for(st$shares, "vic2026", "vic2022", "vic"))
  cat(grep("^OFS1|^OSC|^OTC|^ONC1|^OSH", lg, value = TRUE), sep = "\n")
  if (ct[1] == "1" && !any(grepl("^OSC1 ", lg))) stop("conditioned arm did not apply (no OSC1 line)")
  if (ct[2] == "1" && !any(grepl("^OTC1 ", lg))) stop("composite arm did not run (no OTC1 line)")
  # AUSPOL_ONP_FLOW_SENATE_SHARED: the shared tables the simulation falls back to, anchored (as in fit_seats_full.R)
  oas <- if (ct[3] == "1") onp_anchor_setup("vic2026") else NULL
  FM <<- if (ct[3] == "1") onp_anchor_matrix(st$fm, "vic2026", colnames(st$shares), s = oas) else st$fm
  sh <- function(k) { v <- FM$conditional[[k]]; src <- "table"; if (is.null(v)) { v <- FM$superset[[k]]; src <- "superset" }
    if (is.null(v)) { v <- FM$pooled[[sub("[|].*", "", k)]]; src <- "pooled" }
    sprintf("%s %.1f%% (%s)", k, 100 * v[["LNP"]] / (v[["LNP"]] + v[["ONP"]]), src) }
  cat("RC5 shared-table cells, Coalition share of Coalition + One Nation:", paste(vapply(c("GRN|LNP+ONP", "IND|LNP+ONP", "OTH|LNP+ONP", "OTH_RIGHT|LNP+ONP", "ALP|LNP+ONP", "ALP|GRN+LNP+ONP"), sh, ""), collapse = "; "), "\n")
  ov <- htv_flow_override(ov, st$fm, "vic2026", seats)
  if (ct[3] == "1") ov <- onp_anchor_ov(ov, oas, "vic2026")   # as fit_seats_full.R: copies of the unanchored table re-anchored
  ov
}
FM <- NULL
grn_cell <- function(ov) { x <- unlist(lapply(ov, function(o) { v <- o[["GRN|ALP+LNP+ONP"]]; if (is.null(v)) NULL else v[["LNP"]] / (v[["LNP"]] + v[["ONP"]]) }))
  if (!length(x)) return("none") else sprintf("n %d, median %.1f%%", length(x), 100 * median(x)) }
lab_cell <- function(ov) { x <- unlist(lapply(ov, function(o) { v <- o[["ALP|LNP+ONP"]]; if (is.null(v)) NULL else v[["LNP"]] / (v[["LNP"]] + v[["ONP"]]) }))
  sprintf("n %d, median %.1f%%, range %.1f-%.1f", length(x), 100 * median(x), 100 * min(x), 100 * max(x)) }
det <- function(ov) vapply(S14, function(s) {   # one count of the published primaries (means), no simulation
  j <- match(nk(s), nk(seats)); v <- st$shares[j, ]; v <- v[v > 0]
  cond <- FM$conditional; ss <- FM$superset; miss <- setdiff(names(ss), names(cond)); cond[miss] <- ss[miss]; o <- ov[[j]]; if (!is.null(o)) cond[names(o)] <- o
  d <- distribute_preferences(v, conditional = cond, pooled = st$fm$pooled, smooth = st$smooth)
  if (!setequal(d$final_two, c("LNP", "ONP"))) return(NA_real_)
  100 * d$final_shares[["LNP"]] / sum(d$final_shares) }, 0)
run <- function(ov) simulate_seat_contests(seat_cluster = st[["seat_cluster"]], cluster_rho = st[["cluster_rho"]],
  level_sd = st$level_sd, sd_override = st$sdo, level_mult = st$level_mult, st$shares, FM, party_sd = st$psd,
  statewide_draws = st$swd_all[seq_len(NS), , drop = FALSE],
  seat_sd = st$seat_sd, n_sims = NS, breakout_p = st$bo$p, breakout_q = st$bo$q, coalition_split = st$coalition_split, error_q = st$error_q,
  smooth = st$smooth, seed = st$seed, party_cor = st$party_cor, shrink = st$shrink, conditional_override = ov,
  conditional_override_sd = attr(ov, "sd"), fallback_smooth = st$fb_smooth, shrink_k = st$shrink_k, flow_sd = st$flow_sd,
  surge_h = st$surge_h, surge_party = st$surge_party, surge_from_zero = st$surge_from_zero, surge_mu = st$surge_mu, surge_sd = st$surge_sd, keep_fp = FALSE)
lnp_onp_q50 <- function(sim) vapply(S14, function(s) {
  j <- match(nk(s), nk(colnames(sim$tcp_winner)))
  w <- sim$tcp_winner[, j]; r <- sim$tcp_runnerup[, j]; sh2 <- sim$tcp_share[, j]
  k <- !is.na(w) & !is.na(r) & is.finite(sh2) & ((w == "LNP" & r == "ONP") | (w == "ONP" & r == "LNP"))
  if (!any(k)) return(NA_real_)
  stats::median(100 * ifelse(w[k] == "LNP", sh2[k], 1 - sh2[k])) }, 0)
out <- list()
ovs <- list(); FMs <- list()
for (gp in ARMS) {
  ov <- build(gp); ovs[[gp]] <- ov; FMs[[gp]] <- FM
  # LEAK PROOF: vic2026's own composites must not reach vic2026, so the composite arm equals its partner exactly
  ct <- c(strsplit(gp, ":", fixed = TRUE)[[1]], "0", "0")[1:3]; partner <- paste(ct[1], "0", ct[3], sep = ":")
  if (ct[2] == "1" && !is.null(ovs[[partner]])) {
    same <- identical(ovs[[partner]], ov) && identical(FMs[[partner]], FM)
    cat(sprintf("RC4 arm %s per-seat flow cells identical to arm %s: %s\n", gp, partner, same))
    if (!same) stop("RC4! the composite arm changed vic2026's own flows: a leak")
    out[[gp]] <- data.table::copy(out[[partner]])[, arm := gp]
    next
  }
  dd <- det(ov)
  t0 <- proc.time()[["elapsed"]]; sim <- run(ov); q <- lnp_onp_q50(sim); wp <- as.data.table(sim$win_prob); rm(sim); gc(verbose = FALSE)
  pl <- vapply(S14, function(s) { w <- wp[nk(wp$seat) == nk(s) & wp$party == "LNP"]$prob; if (length(w)) w[1] else 0 }, 0)
  cat(sprintf("RC1 arm %-6s: Labor-excluded cell %s | Greens-excluded, Labor alive %s | deterministic count of published primaries, 14 seats: mean Coalition %.1f (%d seats Coalition v One Nation) | simulated median Coalition TCP in that pair, mean over 14: %.1f | mean Coalition win prob %.3f | %.0f s\n",
              gp, lab_cell(ov), grn_cell(ov), mean(dd, na.rm = TRUE), sum(!is.na(dd)), mean(q, na.rm = TRUE), mean(pl), proc.time()[["elapsed"]] - t0))
  out[[gp]] <- data.table(arm = gp, seat = S14, count = cnt, det = dd, sim_q50 = q, p_lnp = pl)
}
O <- rbindlist(out)
print(dcast(O, seat + count ~ arm, value.var = "sim_q50"))
cat("RC2 Coalition win probability by seat (the Coalition won all 14):\n"); print(dcast(O, seat ~ arm, value.var = "p_lnp"))
fwrite(O, "C:/night28/swung/rerun-onp-cond-vic2026.csv")
cat("RC3 wrote C:/night28/swung/rerun-onp-cond-vic2026.csv\n")
