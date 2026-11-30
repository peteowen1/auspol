# Lane F (plans/more-flow-data-2026-12-01.md): vote-type information in the PRE-ELECTION forecast.
# Pre-registration: docs/plans/prereg-vote-type-2026-12-01.md. Answers its three questions:
#   Q1 how each party's primary differs by vote type (early in person, postal, absent vs ordinary),
#      by seat, and how stable the seat-specific gap is from one election to the next;
#   Q2 whether vote-type traits knowable before polling day predict the published model's miss
#      (time-forward, against a within-election shuffle), plus an ORACLE block of this election's
#      counted mix that is NOT knowable and only bounds what a perfect pre-poll count could add;
#   Q3 whether pre-polling-day early-vote counts (AEC daily pre-poll 2016-25, Antony Green's
#      2022 Victorian tracking) say anything about the result.
#
# Run:  Rscript scripts/vote_type_screen.R [--dryrun] [--perm=200] [--out=DIR]
# Reads only (never writes under output/): output/booths/*-booth-fp.csv, output/candidacies.csv,
# output/early-vote/panel-party.csv (federal early in person), output/published-predictions.csv,
# output/early-vote/fed-prepoll-daily-features.csv, external/reference/antonygreen-vic2022-early/.
# --out writes the tables as CSV to DIR (default: none).
#
# TARGET   miss = actual - ours, primary points, from output/published-predictions.csv (13 Nov 2026
#          vintage, BEFORE the Labor early-share correction shipped on 24 Nov). For Labor the shipped
#          correction's input (last election's early share, z within election) is in the BASELINE of
#          every fit, so a Labor gain is a gain beyond it.
# FIT      per party class: OLS of the within-election-centred miss on the within-election z-scored
#          features, fitted on elections held strictly BEFORE the one scored; each coefficient shrunk
#          by b^2 / (b^2 + se^2), se clustered on election with the G/(G-1) factor (the shipped
#          early-share recipe, R/demographic_residual.R). No tuned constant.
# PLACEBO  the block's features permuted jointly between seats within each election.
# Log-line codes: VTS1..VTS9 (grepped R/ and scripts/ for "VTS" before choosing: none).
suppressPackageStartupMessages(library(data.table))
args <- commandArgs(trailingOnly = TRUE)
DRY <- "--dryrun" %in% args
N_PERM <- as.integer(sub("^--perm=", "", c(grep("^--perm=", args, value = TRUE), "--perm=200")[1]))
OUT <- sub("^--out=", "", grep("^--out=", args, value = TRUE))
set.seed(20261201)
TARGETS <- c("ALP", "LNP", "GRN", "IND", "ONP", "OTH_RIGHT")
MIN_TYPE <- 300   # a seat-type gap needs at least this many formal votes of the type (as the 30 Oct review)

MONTH <- c(fed2004 = 10, fed2007 = 11, fed2010 = 8, fed2013 = 9, fed2016 = 7, fed2019 = 5, fed2022 = 5,
           fed2025 = 5, nsw = 3, vic = 11, sa = 3, wa = 3, wa2008 = 9, wa2001 = 2, qld2012 = 3,
           qld2015 = 1, qld2017 = 11, qld2020 = 10, qld2024 = 10, nt = 8)
when_of <- function(el) {
  j <- sub("[0-9]+$", "", el); y <- as.integer(sub("^[a-z]+", "", el))
  m <- ifelse(el %in% names(MONTH), MONTH[el], MONTH[j])
  y + as.numeric(m) / 12
}

# ---- vote-type labels -------------------------------------------------------------------------
# absent wins over early ("absent early", "prepoll absent", "early voting - absent declaration": out-of-
# district votes); postal wins over early ("Early Votes (by Post)").
norm_type <- function(vt) {
  v <- tolower(vt)
  out <- rep("other", length(v))
  out[grepl("early|prepoll|pre-poll", v)] <- "early"
  out[grepl("postal|by post", v)] <- "postal"
  out[grepl("absent", v)] <- "absent"
  out[v == "ordinary"] <- "ordinary"
  out
}
# elections whose booth file separates only ordinary from "declaration": no usable split
NO_SPLIT <- c("sa2018", "sa2022", "nsw2011")

cand <- fread("output/candidacies.csv", encoding = "UTF-8")
files <- list.files("output/booths", pattern = "-booth-fp\\.csv$", full.names = TRUE)
st <- rbindlist(lapply(files, function(f) {
  b <- fread(f, encoding = "UTF-8", colClasses = list(character = c("district", "booth", "vote_type", "candidate", "party_raw")))
  b[, .(votes = sum(votes, na.rm = TRUE)), by = .(election, seat = district, name = candidate, vote_type)]
}))
st <- st[!(election %in% NO_SPLIT) & !grepl("^fed", election)]
st[, type := norm_type(vote_type)]
lab <- st[, .(votes = sum(votes)), by = .(election, vote_type, type)][order(election, -votes)]
cat("VTS1 raw vote-type label -> normalised type, by election (votes):\n")
for (e in unique(lab$election)) cat("  ", e, ": ", paste(lab[election == e, sprintf("%s=%s(%.0f)", vote_type, type, votes)], collapse = "; "), "\n", sep = "")
kc <- unique(cand[!grepl("^fed", election), .(election, seat, name, party)], by = c("election", "seat", "name"))
st <- merge(st, kc, by = c("election", "seat", "name"), all.x = TRUE)
cov <- st[, .(pct = round(100 * sum(votes[!is.na(party)]) / sum(votes), 1)), by = election]
bad <- cov[pct < 97, election]
if (length(bad)) cat("VTS1! under 97% of booth votes matched to a party class, DROPPED:", paste(bad, collapse = " "), "\n")
st <- st[!(election %in% bad)]
st[is.na(party), party := "UNMATCHED"]
st_pt <- st[, .(votes = sum(votes)), by = .(election, seat, party, type)]

# federal: absent / provisional / declaration pre-poll / postal are candidate-file columns from 2004;
# in-person pre-poll centre votes sit inside "ordinary" there, and the early-vote panel splits them
# out from the polling-place files for 2010 on.
fc <- cand[grepl("^fed", election)]
fc_l <- fc[, .(ordinary = sum(ordinary, na.rm = TRUE), absent = sum(absent, na.rm = TRUE),
               postal = sum(postal, na.rm = TRUE),
               other = sum(provisional, na.rm = TRUE) + sum(prepoll, na.rm = TRUE)),
           by = .(election, seat, party)]
fed_pt <- melt(fc_l, id.vars = c("election", "seat", "party"), variable.name = "type", value.name = "votes",
               variable.factor = FALSE)
ev <- fread("output/early-vote/panel-party.csv", encoding = "UTF-8")[grepl("^fed", election)]
ev_e <- ev[type == "early", .(early = sum(votes)), by = .(election, seat, party)]
# move the panel's early in-person votes out of the candidate file's ordinary column
fed_pt <- merge(fed_pt, ev_e, by = c("election", "seat", "party"), all.x = TRUE)
fed_pt[is.na(early), early := 0]
chk <- fed_pt[type == "ordinary", .(neg = sum(votes - early < 0)), by = election]
if (any(chk$neg > 0)) { cat("VTS1! federal early > ordinary in some rows:\n"); print(chk) }
fed_pt[type == "ordinary", votes := votes - early]
fed_pt <- rbind(fed_pt[, .(election, seat, party, type, votes)],
                unique(fed_pt[early > 0, .(election, seat, party, type = "early", votes = early)]))
pt <- rbind(fed_pt, st_pt)[votes > 0]

seat <- dcast(pt[, .(votes = sum(votes)), by = .(election, seat, type)], election + seat ~ type,
              value.var = "votes", fill = 0)
for (cc in c("early", "postal", "absent", "other", "ordinary")) if (!cc %in% names(seat)) seat[, (cc) := 0]
seat[, tot := early + postal + absent + other + ordinary]
seat <- seat[early + postal + absent > 0]   # an "all votes" seat (vic2014, vic2018 Ripon) has no split
# an election only "has" a type if the commission separates it: under 2% statewide means it sits in ordinary
has <- seat[, .(has_early = sum(early) / sum(tot) > 0.02, has_postal = sum(postal) / sum(tot) > 0.02,
                has_absent = sum(absent) / sum(tot) > 0.01), by = election]
seat <- merge(seat, has, by = "election")
seat[, `:=`(early_sh = fifelse(has_early, 100 * early / tot, NA_real_),
            postal_sh = fifelse(has_postal, 100 * postal / tot, NA_real_),
            absent_sh = fifelse(has_absent, 100 * absent / tot, NA_real_))]
cat("\nVTS2 seat panel: share of formal votes by type (% ; NA = not separated by the commission):\n")
print(seat[, .(seats = .N, early = round(100 * sum(early) / sum(tot), 1), postal = round(100 * sum(postal) / sum(tot), 1),
               absent = round(100 * sum(absent) / sum(tot), 1), other = round(100 * sum(other) / sum(tot), 1),
               has_early = has_early[1], has_postal = has_postal[1], has_absent = has_absent[1]),
           by = election][order(election)], nrows = 100)
# (keys built outside the brackets: pt has a column called seat, which would shadow the table)
seat_keys <- seat[, .(election, seat)]
seat_ids <- seat[, paste(election, seat)]
seat_els <- unique(seat$election)
pt <- pt[seat_keys, on = c("election", "seat"), nomatch = NULL]
pt <- merge(pt, has, by = "election")
pt <- pt[!(type == "early" & !has_early) & !(type == "postal" & !has_postal) & !(type == "absent" & !has_absent)]

# ---- Q1: party gap by vote type --------------------------------------------------------------
# gap = party's share of that type's formal votes minus its share of ordinary votes, points
tt <- pt[, .(tv = sum(votes)), by = .(election, seat, type)]
pp <- merge(pt[party %in% TARGETS | party == "OTH"], tt, by = c("election", "seat", "type"))
pp[, sh := 100 * votes / tv]
ordp <- pp[type == "ordinary", .(election, seat, party, sh_ord = sh, tv_ord = tv)]
# a class absent from the seat's ordinary count but present in a type gets share 0 there; keep only
# classes that stood (present in ordinary)
gp <- merge(pp[type %in% c("early", "postal", "absent")], ordp, by = c("election", "seat", "party"))
gp <- gp[tv >= MIN_TYPE & tv_ord >= MIN_TYPE]
gp[, gap := sh - sh_ord]
gp[, el_gap := 100 * sum(votes) / sum(tv) - 100 * sum(sh_ord * tv_ord / 100) / sum(tv_ord), by = .(election, party, type)]
gp[, ss := gap - el_gap]   # seat-specific: election-wide gap removed
gp[, juris := sub("[0-9]+$", "", election)]
els <- unique(cand[, .(election)])[, `:=`(juris = sub("[0-9]+$", "", election), when = when_of(election))]
setorder(els, juris, when); els[, prev_el := shift(election), by = juris]
q1a <- unique(gp[, .(election, juris, party, type, el_gap = round(el_gap, 2))])
cat("\nVTS3 Q1a election-wide gap, points: a party's share among that vote type MINUS its share among ordinary votes\n",
    "(positive = the party does better in that type). Columns are elections in date order; blank = not separated.\n", sep = "")
q1w <- dcast(q1a[, .(juris, party, type, election, el_gap)], juris + party + type ~ election, value.var = "el_gap")
print(q1w, nrows = 300)
prevg <- gp[, .(election, seat, party, type, ss_prev = ss, gap_prev = gap)]
pr <- merge(gp, els[, .(election, prev_el)], by = "election")
pr <- merge(pr, prevg, by.x = c("prev_el", "seat", "party", "type"), by.y = c("election", "seat", "party", "type"))
q1b <- pr[, .(pairs = .N, elections = uniqueN(election), sd_ss = round(sd(ss), 2),
              cor_ss = round(cor(ss, ss_prev), 3), slope_ss = round(sum(ss * ss_prev) / sum(ss_prev^2), 3),
              cor_total = round(cor(gap, gap_prev), 3)), by = .(juris, party, type)][order(type, party, juris)]
cat("\nVTS4 Q1b stability of the SEAT-SPECIFIC gap (gap minus the election-wide gap) from one election to the next,\n",
    "same seat name and party class. cor_ss: 1 = identical lean each time, 0 = no carry-over; slope_ss = how much of last\n",
    "time's lean to carry (the shrink factor). sd_ss = spread of the seat-specific gap across seats, points.\n",
    "Seat names are matched across redistributions without boundary adjustment.\n", sep = "")
print(q1b, nrows = 300)
q1c <- pr[, .(pairs = .N, cor_ss = round(cor(ss, ss_prev), 3), slope_ss = round(sum(ss * ss_prev) / sum(ss_prev^2), 3)),
          by = .(party, type)][order(type, party)]
cat("\nVTS4 Q1c the same pooled over jurisdictions:\n"); print(q1c)
nm <- merge(seat[, .(election, seat)], els[, .(election, prev_el)], by = "election")
nm <- nm[!is.na(prev_el) & prev_el %in% seat_els]
nm[, matched := paste(prev_el, seat) %in% seat_ids]
cat("\nVTS4 seat names matched to the previous election (redistributions break the rest):\n")
print(nm[, .(seats = .N, matched = sum(matched)), by = election][order(election)], nrows = 100)

# ---- features for Q2 ---------------------------------------------------------------------------
# PRE-ELECTION (knowable before polling day): the previous election's mix by seat, and the party's own
# previous lean by type in the seat. ORACLE: this election's counted mix and its change since last time.
prv <- seat[, .(prev_el = election, seat, p_early = early_sh, p_postal = postal_sh, p_absent = absent_sh)]
lean <- dcast(gp[, .(prev_el = election, seat, party, type = paste0("lean_", type), gap)],
              prev_el + seat + party ~ type, value.var = "gap")
for (cc in c("lean_early", "lean_postal", "lean_absent")) if (!cc %in% names(lean)) lean[, (cc) := NA_real_]
pred <- fread("output/published-predictions.csv", encoding = "UTF-8")
pred <- pred[, .(ours = sum(ours), actual = sum(actual)), by = .(election = pair, seat, party)]
pred[, miss := actual - ours]
D <- merge(pred[party %in% TARGETS], els[, .(election, prev_el, when)], by = "election")
D <- merge(D, prv, by = c("prev_el", "seat"), all.x = TRUE)
D <- merge(D, lean, by = c("prev_el", "seat", "party"), all.x = TRUE)
D <- merge(D, seat[, .(election, seat, n_early = early_sh, n_postal = postal_sh, n_absent = absent_sh)],
           by = c("election", "seat"), all.x = TRUE)
D[, `:=`(d_early = n_early - p_early, d_postal = n_postal - p_postal, d_absent = n_absent - p_absent)]
PRE <- c("p_early", "p_postal", "p_absent", "lean_early", "lean_postal", "lean_absent")
ORA <- c("n_early", "n_postal", "n_absent", "d_early", "d_postal", "d_absent")
# z within election and party; a missing value (type not separated, party did not stand) becomes 0 = "no information"
zs <- function(v) { s <- sd(v, na.rm = TRUE); if (!is.finite(s) || s == 0) return(rep(0, length(v)))
  z <- (v - mean(v, na.rm = TRUE)) / s; z[!is.finite(z)] <- 0; z }
for (cc in c(PRE, ORA)) D[, (paste0("z_", cc)) := zs(get(cc)), by = .(election, party)]
D[, has_pre := !is.na(p_early) | !is.na(p_postal) | !is.na(p_absent)]
D[, r := miss - mean(miss), by = .(election, party)]

avail <- D[party == "ALP", .(seats = .N, with_prev = sum(has_pre), prev_el = prev_el[1],
                              f_prev_early = sum(!is.na(p_early)), f_prev_postal = sum(!is.na(p_postal)),
                              f_prev_absent = sum(!is.na(p_absent)), f_now_early = sum(!is.na(n_early))),
           by = election][order(election)]
cat("\nVTS5 elections in the published backtest and which features they carry (seats with a value):\n")
print(avail, nrows = 100)

# ---- time-forward shrunk OLS ------------------------------------------------------------------
fit_shrunk <- function(X, y, g) {
  XtX <- crossprod(X); if (qr(XtX)$rank < ncol(X)) return(rep(0, ncol(X)))
  A <- solve(XtX); b <- drop(A %*% crossprod(X, y)); e <- drop(y - X %*% b)
  G <- length(unique(g))
  meat <- Reduce(`+`, lapply(split(seq_along(y), g), function(i) { s <- crossprod(X[i, , drop = FALSE], e[i]); s %*% t(s) }))
  V <- A %*% meat %*% A * G / (G - 1)
  se2 <- pmax(diag(V), 0)
  b * b^2 / (b^2 + se2 + 1e-12)
}
centre <- function(M, el) { for (k in seq_len(ncol(M))) M[, k] <- M[, k] - ave(M[, k], el); M }
# per-election change in squared miss, arm (base + block) and base alone, both against the raw miss
tf <- function(d, base_cols, block_cols) {
  ue <- unique(d[, .(election, when)])[order(when)]
  y <- d$r; el <- d$election
  Xb <- if (length(base_cols)) centre(as.matrix(d[, ..base_cols]), el) else NULL
  Xa <- centre(as.matrix(d[, c(base_cols, block_cols), with = FALSE]), el)
  rbindlist(lapply(seq_len(nrow(ue)), function(i) {
    tr <- d$when < ue$when[i]; te <- el == ue$election[i]
    if (length(unique(el[tr])) < 2 || sum(tr) < 100) return(NULL)
    ba <- fit_shrunk(Xa[tr, , drop = FALSE], y[tr], el[tr])
    pa <- drop(Xa[te, , drop = FALSE] %*% ba)
    pb <- if (is.null(Xb)) rep(0, sum(te)) else drop(Xb[te, , drop = FALSE] %*% fit_shrunk(Xb[tr, , drop = FALSE], y[tr], el[tr]))
    data.table(election = ue$election[i], n = sum(te), raw = mean(y[te]^2),
               base = mean((y[te] - pb)^2), arm = mean((y[te] - pa)^2))
  }))
}
shuffle_block <- function(d, blk) {
  d <- copy(d)
  idx <- d[, .(i = .I, j = .I[sample.int(.N)]), by = election]
  shuffled <- d[idx$j, blk, with = FALSE]
  d[idx$i, (blk) := shuffled]
  d
}
score_block <- function(tg, base_cols, block_cols, rows = NULL, label, n_perm = N_PERM) {
  d <- D[party == tg & has_pre]
  if (!is.null(rows)) d <- d[rows(d)]
  if (nrow(d) < 200) return(NULL)
  per <- tf(d, base_cols, block_cols)
  if (is.null(per) || nrow(per) < 3) return(NULL)
  per[, dd := arm - base]
  pl <- lapply(seq_len(n_perm), function(k) tf(shuffle_block(d, block_cols), base_cols, block_cols)[, .(election, pd = arm - base)])
  plm <- rbindlist(pl)[, .(pd_mean = mean(pd)), by = election]
  per <- merge(per, plm, by = "election")
  obs <- mean(per$dd); pl_means <- vapply(pl, function(x) mean(x$pd), numeric(1))
  vs <- per$dd - per$pd_mean
  out <- data.table(block = label, party = tg, features = length(block_cols), seats = sum(per$n),
                    tested_el = nrow(per), better_el = sum(per$dd < 0), rmse_base = round(sqrt(mean(per$base)), 3),
                    d_mse = round(obs, 4), pct = round(100 * obs / mean(per$base), 2),
                    vs_placebo = round(mean(vs), 4), se = round(sd(vs) / sqrt(nrow(per)), 4),
                    placebo_p = round((1 + sum(pl_means <= obs)) / (1 + n_perm), 3))
  # the gate (prereg-vote-type-2026-12-01.md). 1 SE, not 2: the dry run showed 2 SE refuses the one known
  # real effect (Labor's previous early share, shipped 24 Nov), so it could only ever refuse.
  out[, pass := d_mse < 0 & vs_placebo < -se & placebo_p < 0.05 & better_el > tested_el / 2 & pct <= -0.5]
  attr(out, "per") <- per
  out
}
base_for <- function(tg) if (tg == "ALP") "z_p_early" else character(0)

if (DRY) {
  # known answers: last election's early share on Labor's miss (24 Nov: -2.4%, placebo p 0) must PASS;
  # the same column shuffled once between seats must FAIL
  D[, z_p_early_shuf := z_p_early]
  D[, z_p_early_shuf := z_p_early_shuf[sample.int(.N)], by = .(election, party)]
  r1 <- score_block("ALP", character(0), "z_p_early", label = "known: prev early share")
  r2 <- score_block("ALP", character(0), "z_p_early_shuf", label = "known: shuffled column")
  cat("\nVTS6 DRY RUN of the gate on known answers (first should pass, second fail):\n")
  print(rbind(r1, r2))
  quit(save = "no")
}

if ("--checks" %in% args) {
  # Addendum checks (after the result, so diagnostics, never a pass): can the joint fit hear a known effect at gate size?
  cat("\nVTS10 CHECKS. (a) Labor, NO baseline, all six pre features including last election's early share (the known effect):\n")
  print(score_block("ALP", character(0), paste0("z_", PRE), label = "known effect inside 6 columns"))
  cat("VTS10 (b) oracle features alone and the oracle block alone (no pre features), every party:\n")
  ob <- rbindlist(lapply(TARGETS, function(tg) rbind(
    score_block(tg, base_for(tg), paste0("z_", ORA), label = "ORACLE block alone (6)"),
    rbindlist(lapply(paste0("z_", ORA), function(f) score_block(tg, base_for(tg), f, label = f, n_perm = 100))))))
  print(ob[order(d_mse)], nrows = 100)
  cat("VTS10 (c) the three single-feature passes at 200 shuffles:\n")
  print(rbind(score_block("IND", character(0), "z_p_postal", label = "z_p_postal"),
              score_block("IND", character(0), "z_p_absent", label = "z_p_absent"),
              score_block("OTH_RIGHT", character(0), "z_p_absent", label = "z_p_absent")))
  cat("VTS10 (d) joint pre block, independents: training elections and kept share b^2/(b^2+se^2) per coefficient:\n")
  d <- D[party == "IND" & has_pre]; cols <- paste0("z_", PRE)
  X <- centre(as.matrix(d[, cols, with = FALSE]), d$election)
  for (e in unique(d[order(when)]$election)) {
    tr <- d$when < d[election == e]$when[1]
    if (length(unique(d$election[tr])) < 2 || sum(tr) < 100) next
    Xt <- X[tr, , drop = FALSE]; y <- d$r[tr]; g <- d$election[tr]
    A <- solve(crossprod(Xt)); b <- drop(A %*% crossprod(Xt, y)); res <- drop(y - Xt %*% b); G <- length(unique(g))
    meat <- Reduce(`+`, lapply(split(seq_along(y), g), function(i) { s <- crossprod(Xt[i, , drop = FALSE], res[i]); s %*% t(s) }))
    se2 <- pmax(diag(A %*% meat %*% A * G / (G - 1)), 0)
    cat(sprintf("  %s: %d training elections; kept %s\n", e, G, paste(sprintf("%s %.2f", sub("z_", "", cols), b^2 / (b^2 + se2)), collapse = ", ")))
  }
  quit(save = "no")
}

# ---- Q2: the pre-registered family ------------------------------------------------------------
cat(sprintf("\nVTS6 Q2 screen, %d shuffles per test. d_mse = change in squared miss (points^2) from the block, fitted on\n", N_PERM),
    "earlier elections only; NEGATIVE IS BETTER. pct = that as %% of the baseline squared miss. vs_placebo = d_mse minus\n",
    "the shuffled block's d_mse, per election, averaged; se across elections. placebo_p = share of shuffles at least as\n",
    "good. pass = all five pre-registered conditions. Labor's baseline already holds last election's early share.\n", sep = "")
q2 <- rbindlist(lapply(TARGETS, function(tg) {
  pre_cols <- setdiff(paste0("z_", PRE), base_for(tg))
  rbind(score_block(tg, base_for(tg), pre_cols, label = "PRE (all 6 pre-election)"),
        score_block(tg, base_for(tg), c(pre_cols, paste0("z_", ORA)), label = "ORACLE (pre + 6 counted)"))
}))
print(q2)
fam <- q2[grepl("^PRE", block)]
cat(sprintf("VTS7 family: %d pre-election tests (one joint block per party); expected passes by chance about %.1f; observed %d\n",
            nrow(fam), 0.05 * nrow(fam), sum(fam$pass)))
cat("VTS7 each feature alone (diagnostic, not the gate), pre-election features, Labor with its baseline:\n")
single <- rbindlist(lapply(TARGETS, function(tg) rbindlist(lapply(setdiff(paste0("z_", PRE), base_for(tg)), function(f)
  score_block(tg, base_for(tg), f, label = f, n_perm = 50)))))
print(single[order(d_mse)], nrows = 100)
cat("Per-election detail, PRE block:\n")
for (tg in TARGETS) { x <- q2[party == tg & grepl("^PRE", block)]; if (nrow(x)) {
  p <- attr(score_block(tg, base_for(tg), setdiff(paste0("z_", PRE), base_for(tg)), label = "x", n_perm = 1), "per")
  cat(tg, ": ", paste(sprintf("%s %+.3f", p$election, p$dd), collapse = "  "), "\n", sep = "") } }

# ---- Q3: counts available before polling day --------------------------------------------------
cat("\nVTS8 Q3a AEC daily pre-poll issued counts (fed2016-25). Within-election correlation of each feature with the\n",
    "miss, by party. n = seat-elections. About 2/sqrt(n) is the smallest correlation this can see (2 SE).\n",
    "late3 = share of pre-poll issued in the final 3 days; first_half = share in the first half of the period; last_day =\n",
    "share on the final day; issued_rate = issued / formal votes; d_late3 = change in late3 since the last election.\n", sep = "")
fd <- fread("output/early-vote/fed-prepoll-daily-features.csv", encoding = "UTF-8")
F3 <- merge(D[grepl("^fed", election), .(election, seat, party, r, when)], fd, by = c("election", "seat"))
feats3 <- c("late3", "first_half", "last_day", "issued_rate", "d_late3")
q3a <- rbindlist(lapply(feats3, function(f) rbindlist(lapply(TARGETS, function(tg) {
  x <- F3[party == tg & is.finite(get(f))]
  x[, fz := get(f) - mean(get(f)), by = election]
  per <- x[, .(rr = cor(fz, r)), by = election]
  data.table(feature = f, party = tg, n = nrow(x), elections = uniqueN(x$election), pooled_r = round(cor(x$fz, x$r), 3),
             mde = round(2 / sqrt(nrow(x)), 3),
             by_election = paste(sprintf("%s %+.2f", sub("fed", "", per$election), per$rr), collapse = " "))
}))))
print(q3a, nrows = 100)
# Antony Green's 2022 Victorian tracking: pre-poll and postal returned as % of enrolment by district,
# Datawrapper versions published during the campaign (the last version is the latest before polling day)
ag_dir <- "external/reference/antonygreen-vic2022-early/datawrapper"
agf <- list.files(ag_dir, pattern = "^QydzN-v[0-9]+\\.csv$", full.names = TRUE)
agf <- agf[order(as.integer(sub(".*-v([0-9]+)\\.csv$", "\\1", agf)))]
ag <- fread(agf[length(agf)], encoding = "UTF-8")
setnames(ag, c("seat", "total_pct", "postal_pct", "prepoll_pct"))
cat(sprintf("\nVTS9 Q3b vic2022 pre-polling-day tracking (%s, %d districts): within-election correlation with the vic2022 miss.\n",
            basename(agf[length(agf)]), nrow(ag)),
    "One election, so no time-forward fit is possible: in-sample only, and 2/sqrt(87) = 0.21 is the smallest it can see.\n", sep = "")
V3 <- merge(D[election == "vic2022", .(seat, party, r, z_p_early)], ag, by = "seat")
q3b <- rbindlist(lapply(c("prepoll_pct", "postal_pct", "total_pct"), function(f) rbindlist(lapply(TARGETS, function(tg) {
  x <- V3[party == tg & is.finite(get(f))]
  if (nrow(x) < 30) return(NULL)
  # partial out last election's early share, which the model already holds for Labor
  res_f <- resid(lm(get(f) ~ z_p_early, data = x))
  data.table(feature = f, party = tg, n = nrow(x), r = round(cor(x[[f]], x$r), 3),
             r_beyond_prev_early = round(cor(res_f, x$r), 3))
}))))
print(q3b, nrows = 100)
cat(sprintf("Matched %d of %d tracking districts to the vic2022 backtest.\n", uniqueN(V3$seat), nrow(ag)))

if (length(OUT)) {
  dir.create(OUT, showWarnings = FALSE, recursive = TRUE)
  fwrite(q1w, file.path(OUT, "q1a-election-gap.csv")); fwrite(q1b, file.path(OUT, "q1b-stability.csv"))
  fwrite(q2, file.path(OUT, "q2-screen.csv")); fwrite(single, file.path(OUT, "q2-single.csv"))
  fwrite(q3a, file.path(OUT, "q3a-fed-daily.csv")); fwrite(q3b, file.path(OUT, "q3b-vic2022-tracking.csv"))
  cat("VTS9 tables written to", OUT, "\n")
}
