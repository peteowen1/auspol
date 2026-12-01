# REAL-NIGHT REPLAY of Victoria 2022 from the VEC's archived hourly feed snapshots (the 2022 sample pack,
# external/reference/vec/2026/feed-docs/inner22/). Each snapshot goes through the live runner's own conversion
# (vec_feed_read_lh -> night_booth_table, expected votes from the previous election's turnout) and
# night_run_update(), so this measures the live path, not a simulated count.
#
#   Rscript scripts/night_replay_vec.R --state=<night-state-vic2022.rds> --setup=<folder holding the 2022
#       Candidates and PollingLocations XML, flat> [--feed=external/reference/vec/2026/feed-docs/inner22]
#       [--out=<dir>] [--label=fixes] [--surge-fade=1] [--tcp-center=median] [--tcp-flow-floor=0.01] [--last-day=20221127]
#       [--stamps=<comma list of snapshot stamps to run, default all>] [--resume=1] [--stop-after=<n steps, testing>]
#       [--proj-sd=old|fitted]   (projection sd: old = the rehearsal table, default; fitted = scripts/fit_night_projection_sd.R)
#       [--same-class=0|1] [--flow-pool=0|1] [--tcp-by-type=0|1] [--tcp-cand=0|1]   (lane B, off by default; prereg-night-lane-b-2026-11-27)
# Every step rewrites <out>/vic2022-<label>-*.partial.csv; --resume=1 picks up a killed run (night_replay_checkpoint.R).
#
# Defaults are the live runner's (since 2026-10-31); the before-fixes arm is
# --surge-fade=0 --tcp-center=mean --tcp-flow-floor=0.01. Snapshots are HOURLY (6:03pm, then 7pm to 2am), so a call
# time here is "by this hour". Times are the snapshot stamps, Melbourne time (AEDT, same as Sydney).
# Writes <out>/vic2022-<label>-summary.csv and -seats.csv. Check codes NRV1-NRV4.
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); devtools::load_all(Sys.getenv("AUSPOL_CODE_DIR", "."), quiet = TRUE) })
cat(sprintf("NRCODE code from %s (data from %s)\n", normalizePath(Sys.getenv("AUSPOL_CODE_DIR", ".")), normalizePath(".")))   # AUSPOL_CODE_DIR: run a branch's code against this checkout's data
a <- commandArgs(trailingOnly = TRUE)
flag <- function(name, default = NULL) { h <- grep(paste0("^--", name, "="), a, value = TRUE); if (length(h)) sub("^[^=]*=", "", h[1]) else default }
need <- function(n) { v <- flag(n); if (is.null(v)) stop("NRV1! --", n, "= is required"); v }
st <- readRDS(need("state")); setup <- need("setup")
feed_dir <- flag("feed", "external/reference/vec/2026/feed-docs/inner22")
out_dir <- flag("out", file.path("output", "night-feed", "replay")); dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
label <- flag("label", "fixes"); last_day <- flag("last-day", "20221127")
surge_fade <- !identical(flag("surge-fade", "1"), "0"); tcp_center <- flag("tcp-center", "median")
tcp_floor <- as.numeric(flag("tcp-flow-floor", "0.01")); own_fp <- identical(flag("tcp-own-fp", "0"), "1")
pair_r <- flag("pair-r", NULL); if (!is.null(pair_r)) pair_r <- as.numeric(pair_r)   # prereg-night-pair-trust-2026-11-11
cand_ref <- local({ v <- flag("cand-ref", "0"); if (v == "1") TRUE else if (v %in% c("move", "copy")) v else if (v == "0") FALSE else stop("--cand-ref must be 0, 1, move or copy") })   # prereg-night-candidate-ref(-copy)-2026-11-11
proj_sd <- flag("proj-sd", "old"); if (!proj_sd %in% c("old", "fitted", "max")) stop("--proj-sd must be old, fitted or max")   # scripts/fit_night_projection_sd.R
# lane A (docs/plans/prereg-night-lane-a-2026-11-27.md): --booth-reg=<k> [--booth-reg-all=1] --type-pool=<k> --rep-sd=<a>,<b>
# lane D (docs/plans/prereg-night-lane-d-2026-11-28.md): --type-sd=<on|off|k> --proj-tails=<normal|t>
lane_a <- night_lane_a_args(flag("booth-reg"), flag("booth-reg-all"), flag("type-pool"), flag("rep-sd"), flag("type-sd"), flag("proj-tails"), flag("booth-knn"))
cat(sprintf("NRV1D lane D: type-sd %s, proj-tails %s\n", flag("type-sd", "off"), flag("proj-tails", "normal")))
cat(sprintf("NRV1A lane A: %s\n", if (is.null(lane_a)) "off" else paste(names(lane_a), vapply(lane_a, function(x) paste(x, collapse = ","), ""), sep = "=", collapse = " ")))
cls_split_on <- identical(flag("class-split", "0"), "1")   # prereg-night-class-split-2026-11-14
pair_cal <- flag("pair-cal", NULL); if (!is.null(pair_cal)) pair_cal <- as.numeric(strsplit(pair_cal, ",")[[1]])   # c(alpha,beta), prereg-night-pair-cal-2026-11-11
pair_lbl <- sprintf("vic%d", st$to)
cls_split <- if (cls_split_on) night_class_split_params(pair_lbl) else NULL
# lane B (prereg-night-lane-b-2026-11-27), all off by default: --same-class=1 (B1), --flow-pool=1 (B2), --tcp-by-type=1 (B3)
same_class <- if (identical(flag("same-class", "0"), "1")) night_same_class_params(pair_lbl) else FALSE
flow_pool <- identical(flag("flow-pool", "0"), "1"); tcp_by_type <- identical(flag("tcp-by-type", "0"), "1"); tcp_cand <- identical(flag("tcp-cand", "0"), "1")   # --tcp-cand=1 (B1c)
if (cls_split_on) cat(sprintf("NRCS night class split: %s\n", if (is.null(cls_split)) "NO parameters (class_split_fit gave none): off" else sprintf("sd0 %.3f, f %s", cls_split$sd0, paste(names(cls_split$f), sprintf("%.3f", cls_split$f), collapse = " "))))
ref <- fread(sprintf("output/booths-vic%d.csv", st$from), showProgress = FALSE)
turn <- fread(sprintf("output/council-district-stats-%d.csv", st$from), showProgress = FALSE)

files <- list.files(feed_dir, pattern = "verboselh_[0-9]{8}_[0-9]{6}\\.xml$", recursive = TRUE, full.names = TRUE, ignore.case = TRUE)
stamp <- sub(".*verboselh_([0-9]{8}_[0-9]{6})\\.xml$", "\\1", basename(files), ignore.case = TRUE)
keep <- substr(stamp, 1, 8) <= last_day
only <- flag("stamps"); if (!is.null(only)) keep <- keep & stamp %in% strsplit(only, ",")[[1]]   # e.g. --stamps=20221126_200005,20221126_220008
files <- files[keep][order(stamp[keep])]; stamp <- sort(stamp[keep])
if (!length(files)) stop("NRV1! no verboselh snapshots in ", feed_dir)
pl <- night_polling_places(setup); lk <- night_party_lookup(setup)
if (is.null(lk)) stop("NRV1! no Candidates XML in ", setup, " (the folder must hold it directly, not in a subfolder)")
P <- fread("output/published-predictions.csv"); keep_p <- P$pair == pair_lbl; P <- P[keep_p]
win <- P[P$won == TRUE, list(seat, party)]
seats <- rownames(st$shares)
# Every input's district names into the model's seats, as night_cycle() does on the live night: booths-vic2018.csv
# spells 25 of 87 districts its own way ("Albertpark", "South Westcoast"), so before 12 Nov 2026 those seats'
# early, postal and absent votes had no reference in every vic2022 replay.
nm0 <- unique(ref$district); ref$district <- .night_seat_names(ref$district, seats)
if (!is.null(pl) && "district" %in% names(pl)) pl$district <- .night_seat_names(pl$district, seats)
if ("district" %in% names(turn)) turn$district <- .night_seat_names(turn$district, seats)
replay_booths <- fread(sprintf("output/booths-vic%d.csv", st$to), showProgress = FALSE)   # the replayed election's own booths: its place list
replay_booths$district <- .night_seat_names(replay_booths$district, seats)
# lane E (docs/plans/prereg-night-booth-history-2026-12-01.md), off by default: --booth-hist=<dir of
# scripts/night_booth_history_prep.R tables> --booth-rho=<rho-wide.csv> (slopes of target vic<to>, time-forward)
booth_hist <- NULL
if (!is.null(flag("booth-hist"))) {
  rw <- fread(need("booth-rho"), showProgress = FALSE); rw <- rw[rw$target == pair_lbl]
  if (!nrow(rw)) stop("NRV1! no booth-history slopes for ", pair_lbl)
  hy <- c(st$from - 4L, st$from - 8L)
  hf <- file.path(flag("booth-hist"), sprintf("vic%d.csv", hy)); hf <- hf[file.exists(hf)]
  rr <- as.data.frame(rw[, list(cls, lag1, l2_e1, l2_e2)]); if (identical(flag("booth-h3-only", "0"), "1")) rr[, c("lag1", "l2_e1", "l2_e2")] <- 0
  bsc <- as.numeric(flag("booth-rho-scale", "1")); if (!is.finite(bsc) || bsc < 0) stop("--booth-rho-scale must be a number >= 0")
  rr[, c("lag1", "l2_e1", "l2_e2")] <- rr[, c("lag1", "l2_e1", "l2_e2")] * bsc   # H1s (amendment 2): the shrunk booth weight
  rt <- NULL; if (!is.null(flag("booth-rho-type"))) { t0 <- fread(flag("booth-rho-type")); t0 <- t0[t0$target == pair_lbl]; rt <- stats::setNames(t0$rho, t0$booth_type) }
  cat(sprintf("NRV1E H3 type slopes %s; booth slopes %s\n", if (is.null(rt)) "off" else paste(names(rt), round(rt, 3), collapse = " "), if (identical(flag("booth-h3-only", "0"), "1")) "ZEROED" else "on"))
  booth_hist <- night_booth_history(ref, lapply(hf, fread, showProgress = FALSE), rr, rho_type = rt)
  cat(sprintf("NRV1E lane E booth history from %s: coverage one %.3f, two %.3f\n", paste(basename(hf), collapse = ","),
              attr(booth_hist, "coverage")[["one"]], attr(booth_hist, "coverage")[["two"]]))
} else cat("NRV1E lane E booth history: off\n")
cat(sprintf("NRV5 reference districts renamed to seat names: %d of %d; matching no seat: %s\n",
            sum(!nm0 %in% seats), length(nm0), paste(setdiff(unique(ref$district), seats), collapse = ", ")))
cat(sprintf("NRV1 %s: %d seats in state, %d snapshots %s to %s, %d sims; label %s (surge-fade %s, tcp-center %s, tcp-flow-floor %s); %d winners to score\n",
            pair_lbl, length(seats), length(files), stamp[1], stamp[length(stamp)], nrow(st$swd), label, surge_fade, tcp_center, tcp_floor, nrow(win))); cat(sprintf("NRV1 tcp-own-fp %s, cand-ref %s, proj-sd %s, pair-r %s, pair-cal %s\n", own_fp, cand_ref, proj_sd, if (is.null(pair_r)) "off" else format(pair_r), if (is.null(pair_cal)) "off" else paste(format(pair_cal), collapse = ",")))
cat(sprintf("NRV1 lane B: same-class %s, flow-pool %s, tcp-by-type %s, tcp-cand %s\n", if (isFALSE(same_class)) "off" else paste("g", paste(names(same_class), sprintf("%.3f", same_class), collapse = " ")), flow_pool, tcp_by_type, tcp_cand))

source("scripts/night_replay_checkpoint.R")   # per-step partial files; --resume=1 skips the times already done
ck_prefix <- sprintf("%s-%s", pair_lbl, label); ck_kinds <- c("summary", "seats", "tcp")
ck <- ckpt_load(out_dir, ck_prefix, ck_kinds, resume = identical(flag("resume", "0"), "1"))
summ <- ck$rows$summary; seat_rows <- ck$rows$seats; tcp_rows_out <- ck$rows$tcp
for (k in seq_along(files)) {
  tm <- sprintf("%s:%s", substr(stamp[k], 10, 11), substr(stamp[k], 12, 13))
  if (substr(stamp[k], 1, 8) > "20221126") tm <- sprintf("%d:%s", 24L + as.integer(substr(stamp[k], 10, 11)), substr(stamp[k], 12, 13))
  if (tm %in% ck$done) next
  feed <- vec_feed_read_lh(files[k])
  feed$contests$district <- .night_seat_names(feed$contests$district, seats)
  # The place list is the replayed election's own ordinary booths (night_places_from_booths()), the role places-2026.csv
  # plays live: the 2022 set-up list has no Classification, so it made NO placeholders and the uncounted ordinary booths
  # were never projected (Mildura, 27 Nov 2026).
  pl_k <- night_places_from_booths(replay_booths, feed$contests)
  conv <-suppressMessages(night_booth_table(feed, lk, pl_k))
  cat(sprintf("NRV6 %s: %d placeholder booths (uncounted ordinary booths to project)\n", tm, conv$n_placeholder_booths))
  if (tm == "19:00" && conv$n_placeholder_booths == 0L) stop("NRV6! no placeholder booths at 7pm: the uncounted ordinary booths would not be projected")
  enr <-stats::setNames(feed$contests$enrolment, sub(" District$", "", feed$contests$district))
  expected <- night_expected_votes(enr, night_turnout_table(turn, ref), "night")
  r <- night_run_update(st, conv, ref, gap_k = 5, total = "expected", expected = expected, use_tcp = TRUE,
                        surge_fade = surge_fade, tcp_center = tcp_center, tcp_flow_floor = tcp_floor, tcp_own_fp = own_fp, tcp_pair_r = pair_r, tcp_pair_cal = pair_cal, cand_ref = cand_ref, class_split = cls_split, proj_sd = proj_sd, lane_a = lane_a,
                        same_class = same_class, flow_pool = flow_pool, tcp_by_type = tcp_by_type, tcp_cand = tcp_cand, booth_hist = booth_hist)
  tot <- r$sim$totals; alp <- tot[, "ALP"]; oth <- tot[, setdiff(colnames(tot), "ALP"), drop = FALSE]
  wp <- as.data.table(r$sim$win_prob)
  sc <- merge(win, wp, by = c("seat", "party"), all.x = TRUE); sc[is.na(prob), prob := 0]
  cnt <- r$nu$counted[seats]; cnt[is.na(cnt)] <- 0
  s <- data.table(time = tm, stamp = stamp[k], seats_updated = r$n_updated, mean_counted = round(100 * mean(cnt), 1), tcp_seats = r$n_tcp,
                  alp_exp = round(mean(alp), 2), alp_lo = unname(quantile(alp, 0.05)), alp_hi = unname(quantile(alp, 0.95)),
                  p_alp_majority = round(mean(alp >= 45), 4), p_alp_largest = round(mean(alp > apply(oth, 1, max)), 4),
                  log_loss = round(mean(-log(pmax(sc$prob, 1e-6))), 4), right = sum(sc$prob > 0.5), n = nrow(sc))
  summ[[length(summ) + 1]] <- s; wp[, `:=`(time = tm, counted = round(unname(cnt[seat]), 4))]; seat_rows[[length(seat_rows) + 1]] <- wp   # counted: the seat's share counted (the page's "called" rule needs 10%)
  nt <- attr(r$sim, "night_tcp"); if (!is.null(nt) && nrow(nt)) tcp_rows_out[[length(tcp_rows_out) + 1]] <- data.table::as.data.table(nt)[, time := tm]   # per-seat pair share, prior/posterior (pair_r v2 trace)
  cat(sprintf("NRV2 %s seats updated %d (mean counted %.1f%%, 2CP %d) | ALP %.1f (%g-%g) P(maj) %.3f P(largest) %.3f | log loss %.4f, right %d/%d\n",
              s$time, s$seats_updated, s$mean_counted, s$tcp_seats, s$alp_exp, s$alp_lo, s$alp_hi, s$p_alp_majority, s$p_alp_largest,
              s$log_loss, s$right, s$n))
  ckpt_save(out_dir, ck_prefix, list(summary = summ, seats = seat_rows, tcp = tcp_rows_out))
  if (!is.null(flag("stop-after")) && length(summ) >= as.integer(flag("stop-after"))) { cat("NRV5 --stop-after reached: stopping with partial files only (a kill, for testing --resume)\n"); quit(save = "no", status = 0) }
}
S <- rbindlist(summ); fwrite(S, file.path(out_dir, sprintf("%s-%s-summary.csv", pair_lbl, label)))
W <- rbindlist(seat_rows, fill = TRUE); fwrite(W, file.path(out_dir, sprintf("%s-%s-seats.csv", pair_lbl, label)))
if (length(tcp_rows_out)) fwrite(rbindlist(tcp_rows_out, fill = TRUE), file.path(out_dir, sprintf("%s-%s-tcp.csv", pair_lbl, label)))
ckpt_clear(out_dir, ck_prefix, ck_kinds)
if (nrow(S) && all(S$n == 0)) stop("NRV3! no winners scored: vic2022 rows missing from output/published-predictions.csv")
call_at <- function(p) { i <- which(vapply(seq_along(p), function(j) all(p[j:length(p)] >= 0.99), logical(1))); if (length(i)) S$time[min(i)] else "never" }
last <- W[W$time == S$time[nrow(S)]]; sc <- merge(win, last, by = c("seat", "party"), all.x = TRUE); sc[is.na(prob), prob := 0]
wrong <- sc[sc$prob <= 0.5]
cat(sprintf("NRV4 %s %s: Labor majority called (>= 0.99 and stays) at %s | Labor largest at %s | wrong at %s: %s\n",
            pair_lbl, label, call_at(S$p_alp_majority), call_at(S$p_alp_largest), S$time[nrow(S)],
            if (nrow(wrong)) paste(sprintf("%s %s %.2f", wrong$seat, wrong$party, wrong$prob), collapse = "; ") else "none"))
