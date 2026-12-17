# PRE-ELECTION CARRY OF THE PREFERENCE-PAIR SHIFT (AUSPOL_FLOW_CARRY; docs/plans/prereg-flow-carry-2026-12-01.md,
# research in docs/plans/flows-baseline-shift-2026-11-30.md and scripts/flow_shift_history.R / flow_shift_carry.R).
#
# Victoria 2026 sent One Nation preferences ~80% to the Coalition against ~50% in history. Each pair of the four main
# parties (Labor, Coalition, Greens, One Nation) has a SHIFT per election: how far, on the logit scale, the share of an
# excluded candidate's votes reaching A rather than B ran from the baseline built on EARLIER elections. Shifts carry:
# about half of the same place's previous shift recurs, a little of the recent shifts elsewhere does too.
#
# This starts each election from
#     flow(A over B) = production flow + carried shift,   carried shift = b_same * same + b_recent * recent
#   same    the pair's shift at the previous election in the same jurisdiction (0 if none)
#   recent  vote-weighted mean of the pair's shifts at elections elsewhere in the 3 years before (0 if none)
# with b_same, b_recent fitted TIME-FORWARD: only rows (election x pair) dated before the target, each row's features
# built only from rows before it. The fit is a Bayesian weighted regression (prior N(0, 0.5^2) on each weight, residual
# spread estimated), so with few earlier rows the weights shrink to 0 and nothing moves: no minimum-rows cliff.
#
# Applied like the night model's shift (night_flow_shift_apply()): in every flow cell where both A and B survive, the
# part A and B get together is kept and its split moves by the shift; pairs applied in a fixed order. Reaches the shared
# conditional table, the superset table and every seat's own override; NOT the pooled fallback row (renormalised over
# whoever survives, so it has no fixed pair to move), whose use the simulator prints as its fallback rate.
#
# AUSPOL_FLOW_CARRY: "0" off (nothing here runs), "1" shifts measured against the pooled earlier-elections baseline (the
# research definition), "2" against a recency-weighted baseline at AUSPOL_FLOW_RATE_HL, the half-life the production
# flow rates use, so the shift measured is closer to what production flows miss (the carry is added to production
# flows, which already lean on recent elections; mode 1 risks counting the same movement twice).

.FC_PAIRS <- list(c("ALP", "GRN"), c("ALP", "LNP"), c("ALP", "ONP"), c("GRN", "LNP"), c("GRN", "ONP"), c("LNP", "ONP"))
.FC_FILES <- c("aec-fed-2001-transfers.csv", "aec-fed-transfers.csv", "ecq-qld-transfers.csv", "ecsa-2026-sa-transfers.csv",
               "nswec-2011-nsw-transfers.csv", "nswec-nsw-transfers.csv", "ntec-nt-transfers.csv", "vec-2006-vic-transfers.csv",
               "vec-2010-vic-transfers.csv", "vec-2014-vic-transfers.csv", "vec-2018-vic-transfers.csv", "vec-2022-vic-transfers.csv",
               "waec-wa-transfers.csv")
.FC_OPT_FILES <- c("vec-2026-vic-transfers.csv")

.fc_transfer_paths <- function(dir = election_data_path()) {
  req <- file.path(dir, .FC_FILES)
  opt <- file.path(dir, .FC_OPT_FILES)
  c(req, opt[file.exists(opt)])
}
.fc_cache <- new.env(parent = emptyenv())

# Polling day per label: election_dates(), fed2001 added (missing there; 10 Nov 2001), else 1 July of the label's year.
.fc_dates <- function(labels) {
  d <- election_dates()
  d <- c(d, fed2001 = as.Date("2001-11-10"))
  out <- suppressWarnings(as.Date(unname(d[labels])))
  yr <- suppressWarnings(as.integer(sub("^.*?([0-9]{4})$", "\\1", labels)))
  miss <- is.na(out) & !is.na(yr)
  out[miss] <- as.Date(sprintf("%d-07-01", yr[miss]))
  if (anyNA(out)) stop("FCA9! no polling day for: ", paste(unique(labels[is.na(out)]), collapse = ", "))
  out
}

#' Pair events from transfer rows
#'
#' One row per exclusion (election, seat, round) and pair (A, B sorted) where both A and B received votes and the
#' excluded class is neither. Survivors = classes that received anything (exhausted is not one), capped at 4.
#' @param tx data.table `election`, `seat`, `round`, `from`, `to`, `votes`.
#' @return data.table `election`, `seat`, `pair` ("A|B"), `x` (excluded class), `nb` (2, 3, 4), `a` (votes to A),
#'   `n` (votes to A or B), `lg` (logit of A's share, +0.5 smoothed).
#' @keywords internal
flow_carry_events <- function(tx) {
  tx <- data.table::as.data.table(tx)
  tx[, ev := paste(election, seat, round, sep = "|")]
  surv <- tx[!to %in% c("EXH", "EXHAUSTED", ""), list(ncls = data.table::uniqueN(to)), by = "ev"]
  out <- list()
  for (pr in .FC_PAIRS) {
    pa <- pr[1]; pb <- pr[2]
    e <- tx[, list(a = sum(votes[to == pa]), b = sum(votes[to == pb]), has_a = any(to == pa), has_b = any(to == pb),
                   x = from[1], election = election[1], seat = seat[1]), by = "ev"]
    e <- e[e$has_a & e$has_b & !e$x %in% c(pa, pb) & (e$a + e$b) > 0]
    e[, pair := paste(pa, pb, sep = "|")]
    out[[length(out) + 1L]] <- e
  }
  E <- merge(data.table::rbindlist(out), surv, by = "ev")
  E[, nb := pmin(ncls, 4L)]; E[, n := a + b]; E[, lg := stats::qlogis((a + 0.5) / (n + 1))]
  E[, list(election, seat, pair, x, nb, a, n, lg)]
}

#' Election x pair shifts against a time-forward baseline
#'
#' Baseline for an event at election E: the vote-weighted share to A in the same (pair, excluded class, survivor
#' count) cell over elections dated before E, each weighted `0.5^(age / hl)` (age in years to E's polling day;
#' `hl = 0` weights all equally). Events whose baseline holds under 200 (weighted) votes are dropped. Shift = vote-
#' weighted mean of event logit minus baseline logit, SE clustered on seat; rows on fewer than 3 seats dropped
#' (the research definitions, scripts/flow_shift_history.R).
#' @param E [flow_carry_events()] output.
#' @param hl Recency half-life in years (0 = none).
#' @return list(`S` = data.table `election`, `pair`, `shift`, `se`, `events`, `seats`, `votes`, `day`, `region`;
#'   `E` = events with `base`, `dev`).
#' @keywords internal
flow_carry_history <- function(E, hl = 0) {
  E <- data.table::copy(E)
  E[, day := .fc_dates(election)]
  cellv <- E[, list(A = sum(a), N = sum(n), day = day[1]), by = c("pair", "x", "nb", "election")]
  els <- unique(cellv[, c("election", "day")])
  bl <- data.table::rbindlist(lapply(seq_len(nrow(els)), function(i) {
    tday <- els$day[i]
    h <- cellv[cellv$day < tday]
    if (!nrow(h)) return(NULL)
    # the weight as a COLUMN: a free vector inside a grouped j would recycle against each group's rows
    h[, wt := if (is.finite(hl) && hl > 0) 0.5^(as.numeric(tday - day) / 365.25 / hl) else 1]
    h <- h[, list(base_A = sum(A * wt), base_n = sum(N * wt)), by = c("pair", "x", "nb")]
    h[, election := els$election[i]]
    h
  }))
  E <- merge(E, bl, by = c("pair", "x", "nb", "election"))
  E <- E[E$base_n >= 200]
  E[, base := stats::qlogis((base_A + 0.5) / (base_n + 1))]
  E[, dev := lg - base]
  S <- E[, {
    w <- n / sum(n); m <- sum(w * dev)
    sm <- .SD[, list(d = sum(n * (dev - m)) / sum(n), W = sum(n)), by = "seat"]
    se <- sqrt(sum((sm$W / sum(sm$W))^2 * sm$d^2)) * sqrt(nrow(sm) / max(1, nrow(sm) - 1))
    list(shift = m, se = se, events = .N, seats = data.table::uniqueN(seat), votes = sum(n), day = day[1])
  }, by = c("election", "pair")]
  S[, region := sub("[0-9]+$", "", election)]
  S <- S[S$seats >= 3]
  data.table::setorderv(S, c("pair", "day"))
  list(S = S, E = E, cellv = cellv, hl = hl)
}

#' Carry features for a set of (election, pair, day, region) rows from the history before each row
#' @param rows data.table with `pair`, `day`, `region`.
#' @param S History ([flow_carry_history()]$S).
#' @param window_days Elsewhere window (3 years).
#' @return `rows` with `same`, `has_same`, `recent`, `has_recent`.
#' @keywords internal
flow_carry_features <- function(rows, S, window_days = 3 * 365) {
  rows <- data.table::copy(rows)
  f <- lapply(seq_len(nrow(rows)), function(i) {
    rp <- rows$pair[i]; rd <- rows$day[i]; rr <- rows$region[i]
    past <- S[S$day < rd & S$pair == rp]
    ps <- past[past$region == rr]; po <- past[past$region != rr & past$day >= rd - window_days]
    c(same = if (nrow(ps)) ps$shift[which.max(ps$day)] else 0, has_same = as.numeric(nrow(ps) > 0),
      recent = if (nrow(po)) sum(po$shift * po$votes) / sum(po$votes) else 0, has_recent = as.numeric(nrow(po) > 0))
  })
  f <- do.call(rbind, f)
  if (is.null(f)) f <- matrix(numeric(0), 0, 4, dimnames = list(NULL, c("same", "has_same", "recent", "has_recent")))
  for (cc in colnames(f)) data.table::set(rows, j = cc, value = f[, cc])
  rows
}

#' Fit the carry weights by Bayesian weighted regression through the origin
#'
#' `shift ~ 0 + same + recent`, row weights `1 / (se^2 + s2)`, prior N(0, prior_sd^2) on each weight; `s2` (the
#' spread of shifts the features do not explain) re-estimated from the residuals three times, floored at 0.05^2.
#' @param X data.table with `shift`, `se`, `same`, `recent`.
#' @param prior_sd Prior sd of each weight (0.5).
#' @return list(`b` named c(same, recent), `n` rows, `s2`).
#' @keywords internal
flow_carry_fit <- function(X, prior_sd = 0.5) {
  if (is.null(X) || !nrow(X)) return(list(b = c(same = 0, recent = 0), n = 0L, s2 = NA_real_))
  M <- cbind(same = X$same, recent = X$recent); y <- X$shift; s2 <- 0.25^2
  for (it in 1:3) {
    w <- 1 / (X$se^2 + s2)
    A <- crossprod(M, M * w) + diag(1 / prior_sd^2, 2)
    b <- drop(solve(A, crossprod(M, y * w)))
    r <- y - drop(M %*% b)
    s2 <- max(0.05^2, mean(r^2) - mean(X$se^2))
  }
  list(b = stats::setNames(b, c("same", "recent")), n = nrow(X), s2 = s2)
}

.fc_history_cached <- function(hl) {
  D <- election_data_path()
  req_paths <- file.path(D, .FC_FILES)
  miss <- req_paths[!file.exists(req_paths)]
  if (length(miss)) stop("FCA9! AUSPOL_FLOW_CARRY: transfer file(s) missing: ", paste(basename(miss), collapse = ", "))
  paths <- .fc_transfer_paths(D)
  key <- paste(hl, paste(file.size(paths), collapse = ","), paste(as.numeric(file.mtime(paths)), collapse = ","))
  if (!is.null(.fc_cache[[key]])) return(.fc_cache[[key]])
  tx <- data.table::rbindlist(lapply(paths, function(f) data.table::fread(f, select = c("election", "seat", "round", "from", "to", "votes"),
                                                                         showProgress = FALSE)), use.names = TRUE)
  if (nrow(tx) < 30000) stop("FCA9! AUSPOL_FLOW_CARRY: only ", nrow(tx), " transfer rows read")
  h <- flow_carry_history(flow_carry_events(tx), hl = hl)
  assign(key, h, envir = .fc_cache)
  h
}

#' The carried shift per pair for an election, from elections before it only
#'
#' @param target_election Label, e.g. `"vic2022"`, `"nsw2027"`.
#' @param hl Baseline recency half-life (0 = pooled; see the file header).
#' @param history Optional precomputed [flow_carry_history()] output (tests); default reads the transfer files.
#' @param prior_level Named numeric, a stated level per pair (share to the first-named, e.g. `c("LNP|ONP" = 0.65)`), or
#'   NULL. Combined with the carry by precision; see [flow_carry_levels()] for how it is applied.
#' @param prior_sd Prior sd of a stated level, logit scale.
#' @return data.table `pair` ("A|B"), `a`, `b`, `shift` (toward `a`), `same`, `recent`, `b_same`, `b_recent`,
#'   `n_train` (election x pair rows the weights were fitted on), `seats` (1, for [night_flow_shift_apply()]),
#'   `hist_share` (final-two history share to `a`), `carry_shift`, `prior_shift` (NA without a stated level), `s2`.
#' @export
flow_carry_shifts <- function(target_election, hl = 0, history = NULL, prior_level = NULL, prior_sd = 0.33) {
  h <- if (is.null(history)) .fc_history_cached(hl) else history
  S <- h$S
  tday <- .fc_dates(target_election)
  prior <- S[S$day < tday]
  # training rows: every earlier election x pair, features from rows before each
  X <- if (nrow(prior)) flow_carry_features(prior, prior) else NULL
  fit <- flow_carry_fit(X)
  tg <- data.table::data.table(pair = vapply(.FC_PAIRS, paste, "", collapse = "|"), day = tday,
                               region = sub("[0-9]+$", "", target_election))
  tg <- flow_carry_features(tg, prior)
  tg[, a := sub("[|].*$", "", pair)]; tg[, b := sub("^.*[|]", "", pair)]
  tg[, shift := fit$b[["same"]] * same + fit$b[["recent"]] * recent]
  tg[, `:=`(b_same = fit$b[["same"]], b_recent = fit$b[["recent"]], n_train = fit$n, seats = 1L)]
  # HISTORY SHARE per pair at the target: votes to A over A+B in earlier final-two events of the pair, weighted as the
  # baseline is (recency half-life h$hl). The level the carry moves from, and the one a stated prior is measured against.
  # Final two only (nb == 2: the pair are the last two left), the quantity a stated level such as "65% of everyone
  # else's preferences to the Coalition in Coalition v One Nation contests" describes; earlier exclusions mix in
  # cells (Greens excluded with four left, ...) whose share is mostly composition.
  cv <- h$cellv[h$cellv$day < tday & h$cellv$nb == 2L]
  .hl <- h$hl
  cv[, wt := if (is.finite(.hl) && .hl > 0) 0.5^(as.numeric(tday - day) / 365.25 / .hl) else 1]
  hs <- cv[, list(hist_share = sum(A * wt) / sum(N * wt)), by = "pair"]
  tg <- merge(tg, hs, by = "pair", all.x = TRUE, sort = FALSE)
  tg[, `:=`(carry_shift = shift, prior_shift = NA_real_, s2 = fit$s2)]
  # A STATED STARTING LEVEL (Pete's call, CLAUDE.md "his value goes in as a starting value the data can move"):
  # prior on the pair's shift centred where the history share would reach `prior_level`, sd `prior_sd`; combined with
  # the carry (its own spread: the residual s2 of the carry fit) by precision. With no earlier rows the carry has no
  # spread estimate and the prior stands alone.
  if (length(prior_level)) {
    for (k in names(prior_level)) {
      i <- which(tg$pair == k)
      if (length(i) != 1L) stop("FCA9! prior given for unknown pair ", k)
      if (!is.finite(tg$hist_share[i])) next
      ps <- stats::qlogis(prior_level[[k]]) - stats::qlogis(tg$hist_share[i])
      tg$prior_shift[i] <- ps
      tg$shift[i] <- if (is.finite(fit$s2)) (tg$carry_shift[i] / fit$s2 + ps / prior_sd^2) / (1 / fit$s2 + 1 / prior_sd^2) else ps
    }
  }
  data.table::setorderv(tg, "pair")
  tg[, list(pair, a, b, shift, same, recent, b_same, b_recent, n_train, seats, hist_share, carry_shift, prior_shift, s2)]
}

# Stated starting levels from AUSPOL_FLOW_CARRY_PRIOR ("LNP|ONP=0.65,..."; "" = none).
.fc_prior_env <- function() {
  s <- trimws(Sys.getenv("AUSPOL_FLOW_CARRY_PRIOR", ""))
  if (!nzchar(s)) return(NULL)
  parts <- strsplit(s, ",", fixed = TRUE)[[1]]
  nm <- sub("=.*$", "", parts); v <- suppressWarnings(as.numeric(sub("^[^=]*=", "", parts)))
  if (anyNA(v) || any(v <= 0 | v >= 1) || !all(grepl("^[A-Z_]+[|][A-Z_]+$", nm)))
    stop("AUSPOL_FLOW_CARRY_PRIOR must look like \"LNP|ONP=0.65\" (share to the first-named, sorted pair), not ", s, call. = FALSE)
  stats::setNames(v, nm)
}

#' Composite final-two share for a pair in the flows a simulation will use, and the shift that moves it to a level
#'
#' Composite = over seats, the share of everyone else's votes reaching A when only A and B are left: seat s, class o
#' (every class but A and B) weighted by its first-preference share, at the seat's cell "o|A+B" (its own override,
#' else the shared conditional table, else the superset table), normalised to A over A+B. Seats weighted by
#' (others' share) x share(A) x share(B), so contests both are in carry the weight, with no cut-off.
#' CAVEAT (prereg-flow-carry-2026-12-01.md amendment 5): this composite takes every class's DIRECT split, while in a real
#' count most minor votes reach the final two inside Labor's bundle, so it is NOT the "share of everyone else's
#' preferences" a count reports, and a stated level aimed at it (AUSPOL_FLOW_CARRY_PRIOR) is not a test of that level.
#' Kept as a diagnostic (FCA3) of the flows used.
#' @param pair "A|B".
#' @param shares Seat x class matrix (percent or share).
#' @param ov Per-seat override list (or NULL).
#' @param matrix Flow matrix with `conditional`, `superset`.
#' @param level Target composite share (0-1), or NULL to report only.
#' @return list(`now` composite share, `d` logit shift reaching `level` (0 when no level or no cells), `seats` used).
#' @keywords internal
flow_carry_level_shift <- function(pair, shares, ov, matrix, level = NULL) {
  ab <- strsplit(pair, "|", fixed = TRUE)[[1]]; A <- ab[1]; B <- ab[2]
  sh <- as.matrix(shares)
  if (!all(c(A, B) %in% colnames(sh))) return(list(now = NA_real_, d = 0, seats = 0L))
  oth <- setdiff(colnames(sh), c(A, B)); key <- paste0(oth, "|", paste(sort(c(A, B)), collapse = "+"))
  named_ov <- !is.null(ov) && !is.null(names(ov)) && any(nzchar(names(ov)))
  cell <- function(i, k) {
    o <- if (is.null(ov)) NULL else if (named_ov) ov[[rownames(sh)[i]]] else ov[[i]]
    srcs <- list(o, matrix$conditional, matrix$superset)
    for (src in srcs) {
      v <- if (is.null(src)) NULL else src[[k]]
      if (is.numeric(v) && all(c(A, B) %in% names(v)) && (v[[A]] + v[[B]]) > 0) return(v[[A]] / (v[[A]] + v[[B]]))
    }
    NA_real_
  }
  W <- c(); L <- c()
  for (i in seq_len(nrow(sh))) {
    w <- sh[i, oth]; w[!is.finite(w)] <- 0
    sa <- sh[i, A]; sb <- sh[i, B]
    if (!is.finite(sa) || !is.finite(sb) || sa <= 0 || sb <= 0 || sum(w) <= 0) next
    h <- vapply(key, function(k) cell(i, k), 0)
    ok <- is.finite(h) & w > 0
    if (!any(ok)) next
    ws <- sum(w) * sa * sb
    W <- c(W, ws * w[ok] / sum(w[ok])); L <- c(L, stats::qlogis(pmin(pmax(h[ok], 1e-4), 1 - 1e-4)))
  }
  if (!length(W)) return(list(now = NA_real_, d = 0, seats = 0L))
  comp <- function(d) sum(W * stats::plogis(L + d)) / sum(W)
  now <- comp(0)
  d <- if (is.null(level) || !is.finite(level)) 0 else stats::uniroot(function(d) comp(d) - level, c(-8, 8), tol = 1e-9)$root
  list(now = now, d = d, seats = sum(vapply(seq_len(nrow(sh)), function(i) is.finite(sh[i, A]) && is.finite(sh[i, B]) && sh[i, A] > 0 && sh[i, B] > 0, TRUE)))
}

#' Replace the shift of every pair that carries a stated level by the shift moving the flows used to that level
#' @param est [flow_carry_shifts()] output (with `prior_shift`, `hist_share`).
#' @param shares,ov,matrix As [flow_carry_level_shift()].
#' @param pair_label Election label, for the log.
#' @return `est`, with `shift` replaced on those rows; prints FCA3 per pair.
#' @keywords internal
flow_carry_levels <- function(est, shares, ov, matrix, pair_label) {
  for (r in seq_len(nrow(est))) {
    stated <- is.finite(est$prior_shift[r])
    lev <- if (stated) stats::plogis(stats::qlogis(est$hist_share[r]) + est$shift[r]) else NULL
    ls <- flow_carry_level_shift(est$pair[r], shares, ov, matrix, lev)
    after <- if (stated) lev else if (is.finite(ls$now)) stats::plogis(stats::qlogis(ls$now) + est$shift[r]) else NA_real_
    cat(sprintf("FCA3 %s %s final-two share to %s, flows used: %.1f%% before, about %.1f%% after (history %.1f%%%s; shift %+.3f; %d seats with both)\n",
                pair_label, est$pair[r], est$a[r], 100 * ls$now, 100 * after, 100 * est$hist_share[r],
                if (stated) sprintf("; STATED LEVEL with carry %.1f%%", 100 * lev) else "", if (stated) ls$d else est$shift[r], ls$seats))
    if (stated) est$shift[r] <- ls$d
  }
  est
}

#' Apply carried shifts to one flow table (cells keyed "FROM|A+B+C")
#'
#' Zero or non-finite shifts are dropped first; with none left the table is returned untouched (byte-identical).
#' @param cells Named list of named numeric vectors, or NULL.
#' @param est [flow_carry_shifts()] output.
#' @return `cells`, moved; attribute `moved` (number of cells changed) only when something moved.
#' @export
flow_carry_apply <- function(cells, est) {
  if (is.null(cells) || !length(cells) || is.null(est) || !nrow(est)) return(cells)
  est <- est[is.finite(est$shift) & est$shift != 0]
  if (!nrow(est)) return(cells)
  night_flow_shift_apply(cells, est)
}

#' Apply carried shifts to a per-seat override list (one flow table or NULL per seat), keeping its attributes
#' @param ov List of per-seat cell lists, or NULL.
#' @param est [flow_carry_shifts()] output.
#' @return `ov`, moved; attribute `moved` = cells moved over all seats.
#' @export
flow_carry_apply_ov <- function(ov, est) {
  if (is.null(ov)) return(ov)
  n <- 0L
  o2 <- lapply(ov, function(x) {
    y <- flow_carry_apply(x, est)
    if (is.null(y)) return(y)
    m <- attr(y, "moved"); if (!is.null(m)) { n <<- n + as.integer(m); attr(y, "moved") <- NULL }
    y
  })
  attributes(o2) <- attributes(ov)
  attr(o2, "moved") <- n
  o2
}

#' The AUSPOL_FLOW_CARRY mode's baseline half-life, or NULL when off
#' @return NULL ("0"), 0 ("1"), or AUSPOL_FLOW_RATE_HL ("2").
#' @keywords internal
flow_carry_mode_hl <- function() {
  m <- Sys.getenv("AUSPOL_FLOW_CARRY", "2")
  if (!m %in% c("0", "1", "2")) stop("AUSPOL_FLOW_CARRY must be \"0\", \"1\" or \"2\", not ", m, call. = FALSE)
  if (m == "0") return(NULL)
  if (m == "1") return(0)
  hl <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_FLOW_RATE_HL", "2")))
  if (!is.finite(hl) || hl < 0) stop("AUSPOL_FLOW_CARRY=2 needs a numeric AUSPOL_FLOW_RATE_HL")
  hl
}

#' Shifts for an election under the current AUSPOL_FLOW_CARRY mode, printed (FCA1), or NULL when off
#' @param target_election Label.
#' @param code Log code.
#' @return [flow_carry_shifts()] output or NULL.
#' @keywords internal
flow_carry_for <- function(target_election, code = "FCA1") {
  hl <- flow_carry_mode_hl()
  if (is.null(hl)) return(NULL)
  psd <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_FLOW_CARRY_PRIOR_SD", "0.33")))
  if (!is.finite(psd) || psd <= 0) stop("AUSPOL_FLOW_CARRY_PRIOR_SD must be a positive number")
  est <- flow_carry_shifts(target_election, hl = hl, prior_level = .fc_prior_env(), prior_sd = psd)
  cat(sprintf("%s flow carry for %s (AUSPOL_FLOW_CARRY=%s, baseline half-life %s; weights same %.3f recent %.3f on %d earlier rows; prior %s): %s\n",
              code, target_election, Sys.getenv("AUSPOL_FLOW_CARRY"), if (hl > 0) sprintf("%.2f y", hl) else "none (pooled)",
              est$b_same[1], est$b_recent[1], est$n_train[1],
              if (nzchar(Sys.getenv("AUSPOL_FLOW_CARRY_PRIOR"))) sprintf("%s sd %.2f", Sys.getenv("AUSPOL_FLOW_CARRY_PRIOR"), psd) else "none",
              paste(sprintf("%s %+.3f (history %.1f%% -> %.1f%%)", est$pair, est$shift, 100 * est$hist_share,
                            100 * stats::plogis(stats::qlogis(est$hist_share) + est$shift)), collapse = ", ")))
  est
}

#' Apply the carry to a simulate_seat_contests() argument list (every harness's final call, via seat_state_sim())
#'
#' Off (AUSPOL_FLOW_CARRY unset or "0"): `args` returned as given. On: arguments named, the carried shifts applied to
#' `matrix$conditional`, `matrix$superset` and every seat's `conditional_override`; prints FCA1 and FCA2.
#' @param pair Election label.
#' @param args Argument list.
#' @return Argument list.
#' @keywords internal
flow_carry_args <- function(pair, args) {
  if (is.null(flow_carry_mode_hl())) return(args)
  est <- flow_carry_for(pair)
  args <- seat_state_named_args(args)
  est <- flow_carry_levels(est, args$shares, args$conditional_override, args$matrix, pair)
  m <- args$matrix
  c1 <- flow_carry_apply(m$conditional, est); s1 <- flow_carry_apply(m$superset, est)
  nc <- attr(c1, "moved"); ns <- attr(s1, "moved")
  if (!is.null(nc)) attr(c1, "moved") <- NULL
  if (!is.null(ns)) attr(s1, "moved") <- NULL
  if (!is.null(m)) { m$conditional <- c1; m$superset <- s1; args$matrix <- m }
  no <- 0L
  if (!is.null(args$conditional_override)) {
    args$conditional_override <- flow_carry_apply_ov(args$conditional_override, est)
    no <- attr(args$conditional_override, "moved"); attr(args$conditional_override, "moved") <- NULL
  }
  cat(sprintf("FCA2 flow carry applied for %s: cells moved, shared table %d, superset %d, per-seat overrides %d\n",
              pair, if (is.null(nc)) 0L else nc, if (is.null(ns)) 0L else ns, no))
  args
}
