# Lane B of docs/plans/more-flow-data-2026-12-01.md, step 3: the pre-registered score
# (docs/plans/prereg-flow-census-2026-12-01.md).
#
# For every target election: fit the booth flow model on booths from elections held strictly BEFORE it, with the
# Census slopes (C) and without (B), and build today's shipped flows (T) the way scripts/score_flows_oracle.R does.
# Then, for each seat with a counted pair, predict the pair's two-candidate share from the seat's ACTUAL primaries
# and score it against the count. Only the flows are tested.
#
# Reads AUSPOL_FLOW_CENSUS_DIR/fc-*.csv (scripts/flow_census_booths.R) and, for T, output/ (read only).
# Writes ONLY to AUSPOL_FLOW_CENSUS_DIR: fc-seat-scores.csv, fc-fits.rds, fc-booth-scores.csv.
# Run: powershell.exe -Command 'Rscript "scripts/flow_census_score.R"'  [AUSPOL_FC_TARGETS=vic2022,fed2025]
#      AUSPOL_FC_TRAIN_FROM=2015 drops training elections before that year (the 2021-Census-distance sensitivity).
options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
suppressPackageStartupMessages(library(data.table))
source("scripts/published_flags.R"); invisible(apply_published_flags())
OUT <- Sys.getenv("AUSPOL_FLOW_CENSUS_DIR", "")
if (!nzchar(OUT) || grepl("(^|/)output(/|$)", normalizePath(OUT, winslash = "/", mustWork = FALSE))) stop("bad AUSPOL_FLOW_CENSUS_DIR")
TAG <- Sys.getenv("AUSPOL_FC_TAG", "main")
TRAIN_FROM <- as.integer(Sys.getenv("AUSPOL_FC_TRAIN_FROM", "0"))
NO_T <- identical(Sys.getenv("AUSPOL_FC_NO_T", "0"), "1")
LAMBDA_GRID <- c(1, 10, 100, 1000)
LAM <- c(a = 10, u = 10, v = 10)
SMOOTH <- 0.15
FEAT <- names(FLOW_CENSUS_FEATURES)
t0 <- Sys.time()

V <- fread(file.path(OUT, "fc-votes.csv"), showProgress = FALSE)
B <- fread(file.path(OUT, "fc-booths.csv"), showProgress = FALSE)
P <- fread(file.path(OUT, "fc-pairs.csv"), showProgress = FALSE)
# fwrite writes an NA pairing (a same-class or unordered pair) as an empty field, which reads back as "", not NA:
# without this a Liberal-v-National seat slipped through the !is.na(pairing) filter and broke T for fed2016.
P[!nzchar(pairing), pairing := NA_character_]
dates <- election_dates()
stopifnot(all(unique(P$election) %in% names(dates)))
edate <- as.Date(dates[P$election]); names(edate) <- P$election

# ------------------------------------------------------------------ booth table (fitting unit)
W <- dcast(V, election + state + district + booth + vote_type ~ role, value.var = "votes", fun.aggregate = sum, fill = 0)
classes <- setdiff(names(W), c("election", "state", "district", "booth", "vote_type", "L", "R", "tcp_L", "tcp_R"))
cat(sprintf("FCZ0 excluded classes seen: %s\n", paste(classes, collapse = ", ")))
W[, T := tcp_L + tcp_R]
W[, fpT := L + R + rowSums(.SD), .SDcols = classes]
W <- merge(W, P[, list(election, district, pairing)], by = c("election", "district"))
W <- merge(W, B[, c("election", "district", "booth", "vote_type", "local", "joined", FEAT), with = FALSE],
           by = c("election", "district", "booth", "vote_type"), all.x = TRUE)

# Seat totals over every vote type the files carry (federal: ordinary polling places only).
S <- W[, c(list(T = sum(T), fpT = sum(fpT), L = sum(L), R = sum(R)), lapply(.SD, sum)),
       by = list(election, state, district, pairing), .SDcols = classes]
S[, gap := abs(fpT - T) / T]
cat(sprintf("FCZ1 seats: %d; first-preference total differs from two-candidate total by >1%%: %d (dropped)\n",
            nrow(S), sum(S$gap > 0.01 | !is.finite(S$gap))))
print(S[, list(seats = .N, gap_over_1pct = sum(!(is.finite(gap) & gap <= 0.01)), no_pairing = sum(is.na(pairing))),
        by = election])
S <- S[is.finite(gap) & gap <= 0.01 & !is.na(pairing)]
S[, excl := rowSums(.SD), .SDcols = classes]
S <- S[excl > 0]

FB <- W[local %in% TRUE & joined %in% TRUE & !is.na(pairing) & T > 0 & abs(fpT - T) / T <= 0.02]
cat(sprintf("FCZ2 fitting booths (local, Census-joined, counted pair, totals agree within 2%%): %d of %d local booths\n",
            nrow(FB), sum(W$local %in% TRUE)))
FB[, se := paste(election, district)]

booth_long <- function(bt) {
  bt <- copy(bt); bt[, bid := seq_len(.N)]
  lg <- melt(bt[, c("bid", "T", classes), with = FALSE], id.vars = c("bid", "T"), variable.name = "k",
             value.name = "v", variable.factor = FALSE)
  lg <- lg[v > 0][, list(bid, k, x = v / T)]
  list(b = bt[, list(bid, election, se, pairing, T, y = tcp_L / T, pL = L / T)], long = lg, raw = bt)
}

fit_on <- function(train_e, lam_beta, census) {
  bt <- FB[election %in% train_e]
  d <- booth_long(bt)
  Zr <- as.matrix(bt[, FEAT, with = FALSE])
  ctr <- colMeans(Zr); scl <- apply(Zr, 2, stats::sd)
  Z <- sweep(sweep(Zr, 2, ctr), 2, scl, "/")
  fit <- flow_census_fit(d$b, d$long, if (census) Z else NULL, lambda = c(LAM, beta = lam_beta), census = census)
  fit$ctr <- ctr; fit$scl <- scl; fit$train <- train_e
  fit$pair_n <- bt[, list(n = uniqueN(se)), by = pairing]
  fit
}

booth_pred <- function(fit, bt) {
  d <- booth_long(bt)
  Z <- sweep(sweep(as.matrix(bt[, FEAT, with = FALSE]), 2, fit$ctr), 2, fit$scl, "/")
  fv <- flow_census_predict(fit, d$b$pairing[d$long$bid], d$long$k, if (isTRUE(fit$census)) Z[d$long$bid, , drop = FALSE] else NULL)
  set(d$long, j = "fallback", value = attr(fv, "fallback"))
  set(d$long, j = "f", value = as.vector(fv))
  yhat <- d$b$pL + .fc_sum(d$long$x * d$long$f, d$long$bid, nrow(d$b))
  list(yhat = yhat, y = d$b$y, w = d$b$T, long = d$long, raw = d$raw)
}

# Seat flows: each class's flow is the vote-weighted mean of its booths' flows; a class with no fitted booth in the
# seat (or a seat with none) takes the flow at the training-mean profile.
seat_pred <- function(fit, e) {
  bt <- FB[election == e]
  S_e <- S[election == e]
  out <- copy(S_e)
  ks <- classes
  fl <- matrix(NA_real_, nrow(S_e), length(ks), dimnames = list(NULL, ks))
  nbooth <- integer(nrow(S_e)); nfb <- 0L
  if (nrow(bt)) {
    bp <- booth_pred(fit, bt)
    bl <- bp$long; bl[, district := bp$raw$district[bid]]; bl[, wv := x * bp$raw$T[bid]]
    sf <- bl[, list(f = sum(wv * f) / sum(wv)), by = list(district, k)]
    for (i in seq_len(nrow(sf))) {
      r <- match(sf$district[i], S_e$district); if (!is.na(r)) fl[r, sf$k[i]] <- sf$f[i]
    }
    nbooth <- as.integer(table(factor(bp$raw$district, levels = S_e$district)))
  }
  Z0 <- matrix(0, 1, length(FEAT), dimnames = list(NULL, FEAT))
  for (r in seq_len(nrow(S_e))) for (k in ks) {
    if (S_e[[k]][r] > 0 && is.na(fl[r, k])) {
      fl[r, k] <- flow_census_predict(fit, S_e$pairing[r], k, if (isTRUE(fit$census)) Z0 else NULL)
      nfb <- nfb + 1L
    }
  }
  fl[is.na(fl)] <- 0
  Xm <- as.matrix(S_e[, ks, with = FALSE])
  out[, pred_L := (L + rowSums(Xm * fl)) / T]
  out[, n_booth_fit := nbooth]
  attr(out, "class_fallbacks") <- nfb
  out
}

# ------------------------------------------------------------------ T: today's shipped flows
TRX <- NULL; SDX <- NULL
today_pred <- function(e) {
  if (NO_T) return(NULL)
  if (is.null(TRX)) {
    TRX <<- unique(fread("output/xgb-flows-v1-features.csv", showProgress = FALSE,
                         select = c("election", "seat", "round", "from", "to", "votes")))
    SDX <<- fread("output/pooled-sharedetail.csv", showProgress = FALSE)
  }
  if (!e %in% SDX$pair) return(NULL)
  region <- sub("[0-9]+$", "", e)
  j <- names(dates)[startsWith(names(dates), region) & grepl("^[a-z]+[0-9]{4}$", names(dates))]
  j <- j[as.Date(dates[j]) < as.Date(dates[[e]])]
  pe <- if (length(j)) j[which.max(as.Date(dates[j]))] else NA_character_
  M <- dcast(SDX[SDX$pair == e], seat ~ party, value.var = "actual_share", fill = 0)
  shares <- as.matrix(M[, -1]); rownames(shares) <- M$seat
  past <- TRX[elections_before(TRX$election, e)]
  fm <- build_flow_matrix(past, min_n = 3L)
  ov <- NULL
  lg <- utils::capture.output(ov <- xgb_flow_conditional_override_for(shares, e, pe, region))
  if (!any(grepl("time-forward flow features", lg))) {
    cat(sprintf("FCT! %s: shipped per-seat flow trees did not confirm (no time-forward line); T = pooled matrix only\n", e))
    ov <- NULL
  }
  nov <- if (is.null(ov)) character(0) else normalise_seat(names(ov))
  S_e <- S[election == e]
  P_e <- P[election == e]
  res <- numeric(nrow(S_e))
  for (r in seq_len(nrow(S_e))) {
    pr <- P_e[district == S_e$district[r]]
    cond <- fm$conditional
    i <- match(normalise_seat(S_e$district[r]), nov)
    if (!is.na(i) && !is.null(ov[[i]])) cond[names(ov[[i]])] <- ov[[i]]
    v <- c(S_e$L[r], S_e$R[r]); names(v) <- c(pr$left, pr$right)
    for (k in classes) {
      x <- S_e[[k]][r]; if (x <= 0) next
      if (k %in% names(v)) v[k] <- v[k] + x else v[k] <- x   # same class as a counted candidate: merged, as production's classes are
    }
    keep <- c(pr$left, pr$right)
    while (length(v) > 2L) {
      cand <- setdiff(names(v), keep)
      from <- cand[which.min(v[cand])]
      pot <- v[[from]]; v <- v[setdiff(names(v), from)]; surv <- names(v)
      row <- cond[[paste0(from, "|", paste(sort(surv), collapse = "+"))]]
      if (is.null(row)) row <- fm$pooled[[from]]
      w <- stats::setNames(rep(0, length(surv)), surv)
      if (!is.null(row)) { rr <- row[intersect(names(row), surv)]; if (length(rr)) w[names(rr)] <- pmax(0, rr) }
      p <- if (sum(w) <= 0) rep(1 / length(surv), length(surv)) else (1 - SMOOTH) * w / sum(w) + SMOOTH / length(surv)
      v[surv] <- v[surv] + pot * p
    }
    res[r] <- v[[pr$left]] / sum(v)
  }
  attr(res, "override") <- !is.null(ov)
  res
}

# ------------------------------------------------------------------ targets
all_e <- names(sort(edate[!duplicated(names(edate))]))
targets <- all_e[-1]
.tg <- Sys.getenv("AUSPOL_FC_TARGETS", "")
if (nzchar(.tg)) targets <- intersect(targets, strsplit(.tg, ",")[[1]])
yr_of <- function(e) as.integer(sub("^[a-z]+", "", e))
seat_rows <- list(); booth_rows <- list(); fits <- list()
for (e in targets) {
  train <- all_e[edate[all_e] < edate[[e]] & yr_of(all_e) >= TRAIN_FROM]
  train <- intersect(train, unique(FB$election))
  if (length(train) < 1L) { cat(sprintf("FCZ3 %s: no training election, skipped\n", e)); next }
  # lambda_beta by time-forward validation inside the training set: hold out its most recent election
  hold <- train[which.max(edate[train])]; inner <- setdiff(train, hold)
  tune <- sapply(LAMBDA_GRID, function(lb) {
    if (length(inner) < 1L) return(NA_real_)
    ft <- fit_on(inner, lb, TRUE)
    bp <- booth_pred(ft, FB[election == hold])
    sum(bp$w * (bp$yhat - bp$y)^2) / sum(bp$w)
  })
  lb <- if (all(is.na(tune))) 10 else LAMBDA_GRID[which.min(tune)]
  fC <- fit_on(train, lb, TRUE)
  fB <- fit_on(train, 0, FALSE)
  fits[[e]] <- list(C = fC, B = fB, tune = tune, lambda_beta = lb)
  sC <- seat_pred(fC, e); sB <- seat_pred(fB, e)
  tp <- tryCatch(today_pred(e), error = function(err) { cat(sprintf("FCT! %s: T failed: %s\n", e, conditionMessage(err))); NULL })
  sr <- sC[, list(election, state, district, pairing, T, L, excl, n_booth_fit, pred_C = pred_L)]
  sr[, pred_B := sB$pred_L]
  sr[, pred_T := if (is.null(tp)) NA_real_ else as.numeric(tp)]
  sr[, T_override := if (is.null(tp)) NA else attr(tp, "override")]
  act <- W[election == e, list(tcpL = sum(tcp_L)), by = district]
  sr <- merge(sr, act, by = "district")
  sr[, actual := tcpL / T]
  sr[, pair_train_seats := fC$pair_n$n[match(pairing, fC$pair_n$pairing)]]
  sr[is.na(pair_train_seats), pair_train_seats := 0L]
  sr[, `:=`(lambda_beta = lb, n_train = length(train), train_booths = fC$n_booth)]
  seat_rows[[e]] <- sr
  if (nrow(FB[election == e])) {
    bc <- booth_pred(fC, FB[election == e]); bb <- booth_pred(fB, FB[election == e])
    booth_rows[[e]] <- data.table(election = e, w = bc$w, y = bc$y, C = bc$yhat, B = bb$yhat)
  }
  cat(sprintf("FCZ4 %-8s train %d elections (%d booths, %d feat) lambda_beta=%g [tune %s] | seats %d | MAE C %.2f B %.2f T %s | %.0fs\n",
              e, length(train), fC$n_booth, length(fC$features), lb, paste(signif(tune, 3), collapse = "/"),
              nrow(sr), 100 * mean(abs(sr$pred_C - sr$actual)), 100 * mean(abs(sr$pred_B - sr$actual)),
              if (all(is.na(sr$pred_T))) "n/a" else sprintf("%.2f", 100 * mean(abs(sr$pred_T - sr$actual))),
              as.numeric(difftime(Sys.time(), t0, units = "secs"))))
}
SR <- rbindlist(seat_rows); BR <- rbindlist(booth_rows)
fwrite(SR, file.path(OUT, sprintf("fc-seat-scores-%s.csv", TAG)))
fwrite(BR, file.path(OUT, sprintf("fc-booth-scores-%s.csv", TAG)))
saveRDS(fits, file.path(OUT, sprintf("fc-fits-%s.rds", TAG)))
cat(sprintf("FCZ5 wrote %d seat rows over %d elections (%s)\n", nrow(SR), uniqueN(SR$election), TAG))
