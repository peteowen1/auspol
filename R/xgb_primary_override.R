#' Substitute the XGBoost challenger's primary predictions into a shares matrix
#'
#' The backtest counterpart of [xgb_primary_predict_live()]. Loads a
#' predictions file -- since 2026-09-18 the POINT-IN-TIME models' output
#' (`output/xgb-primary-asat-predictions.csv`, `scripts/fit_xgb_primary_asat.R`:
#' one model per election, trained only on elections whose polling day
#' precedes it, same recipe and base_margin mode as the production model) --
#' and overwrites every (seat, party) cell of `shares` that file covers for
#' `pair_label`, renormalising each seat's row back to 100. Cells the file
#' doesn't cover (should not happen for a class the shares matrix carries;
#' logged if it does) keep the harness's own value. `AUSPOL_XGB_PRIMARY_OOF`
#' names a different file; the leave-one-pair-out cache
#' `scripts/fit_xgb_primary_v6.R` still writes is the diagnostic alternative.
#'
#' @param shares Numeric matrix, seats x parties, summing to ~100 per row.
#' @param pair_label The target election label, matching the `pair` column
#'   in the oof-predictions file.
#' @param enabled Logical; defaults to `AUSPOL_XGB_PRIMARY` env var == "1".
#' @return The overridden matrix, or `shares` unchanged if not enabled.
#'
#' Two switches, both off by default and neither a model change.
#' `AUSPOL_XGB_BASE_RECORD=1` (set by `scripts/rebuild_forecasts.sh` stage 1,
#' where this function is disabled) writes the `shares` it is handed to
#' `output/xgb-base-ref/<pair>.csv`. `AUSPOL_XGB_BASE_DELTA=1` (stage 6 style
#' runs) compares this run's `shares` with that file and re-predicts only the
#' cells that moved with the frozen as-at trees (`xgb_base_delta_apply()`), so
#' a targeted `base_pred` fix is measured without retraining anything.
#' @export
xgb_primary_override <- function(shares, pair_label, enabled = NULL) {
  if (is.null(enabled)) enabled <- identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "1"), "1")
  if (!isTRUE(enabled)) {
    # A base built with a post-xgb fix switched on must not become the training
    # base or the base-delta reference: the as-at trees would train on the fix and
    # the stage-6 delta would read zero. rebuild_forecasts.sh pins stage 1 to
    # every post-xgb switch off; anything else that produces this base has to as
    # well. post_xgb_switches() is the ONE list of them (AUSPOL_REENTRY,
    # AUSPOL_NEW_IND_SHRINK): add the next such switch there.
    .post <- post_xgb_switches()
    .post_txt <- paste0(names(.post), "=", .post, collapse = ", ")
    if (identical(Sys.getenv("AUSPOL_XGB_BASE_RECORD", "0"), "1")) {
      if (length(.post))
        stop(sprintf("AUSPOL_XGB_BASE_RECORD=1 with %s: the reference would already contain that fix. Set %s for stage 1.",
                     .post_txt, paste0(names(.post), "=0", collapse = ", ")),
             call. = FALSE)
      xgb_base_ref_write(shares, pair_label)
    } else if (length(.post)) {
      cat(sprintf("XG9!! %s: base built with %s and the xgb override off -- if this run feeds xgb TRAINING (stage 1), the trees will learn the fix; stage 1 must run with %s\n",
                  pair_label, .post_txt, paste0(names(.post), "=0", collapse = " ")))
    }
    return(shares)
  }
  # DEFAULT TO v6, because v6 is what AUSPOL_XGB_PRIMARY_LIVE ships. The
  # unversioned filename is v1's (scripts/fit_xgb_primary_cv.R writes it), so
  # until 2026-09-11 every backtest arm run under this flag measured v1 while
  # the live forecast ran v6 -- the two numbers were never about the same
  # model. Both files carry the same 22 pairs and 13,314 (seat, party) rows;
  # v6's is a column superset. AUSPOL_XGB_PRIMARY_OOF names a different file.
  f <- Sys.getenv("AUSPOL_XGB_PRIMARY_OOF", out_path("xgb-primary-asat-predictions.csv"))
  if (!file.exists(f)) {
    cat(sprintf("XG1! %s missing; AUSPOL_XGB_PRIMARY ignored\n", f))
    return(shares)
  }
  cat(sprintf("XG1  reading %s\n", f))
  # STALENESS CHECK. This file is a CACHE, written once by
  # scripts/fit_xgb_primary_v6.R and read here every time -- nothing
  # forces a rerun of the writer when the code it depends on changes.
  # Found the hard way 2026-09-18: reran backtest_candidate_nsw.R twice
  # after fixing personal_prior_vote(), both times reading THIS file
  # unchanged, so the fix never reached the published number until the
  # cache was rebuilt explicitly -- a wasted rerun that looked identical
  # to a working one. Loud, not fatal: a stale cache is often fine (most
  # code changes don't touch what feeds this model), so this warns rather
  # than blocks, but it warns EVERY TIME the cache is older than a file
  # that could plausibly have changed its content.
  .oof_deps <- c("R/candidate_returns.R", "R/dev_slope.R", "R/salience_screen.R",
                 "scripts/fit_xgb_primary_v6.R", "scripts/fit_xgb_primary_asat.R", out_path("candidacies.csv"))
  .oof_deps <- .oof_deps[file.exists(.oof_deps)]
  if (length(.oof_deps)) {
    .stale <- .oof_deps[file.mtime(.oof_deps) > file.mtime(f)]
    if (length(.stale)) {
      cat(sprintf("XG1! %s is OLDER than %s -- if you changed feature-building or personal-vote logic, this cache will NOT reflect it until you rerun scripts/fit_xgb_primary_v6.R\n",
                  f, paste(.stale, collapse = ", ")))
    }
  }
  X <- data.table::fread(f, showProgress = FALSE)
  X <- X[X$pair == pair_label]
  if (!nrow(X)) {
    cat(sprintf("XG1! no xgb predictions for %s; shares unchanged\n", pair_label))
    return(shares)
  }
  # MEASUREMENT MODE (AUSPOL_XGB_BASE_DELTA=1): see xgb_base_delta_apply().
  if (identical(Sys.getenv("AUSPOL_XGB_BASE_DELTA", "1"), "1")) {
    X <- xgb_base_delta_apply(shares, X, pair_label, f)
  }
  out <- shares
  n_hit <- 0L; n_miss <- 0L
  for (p in colnames(out)) {
    xp <- X[X$party == p]
    # setNames(...)[rownames(out)] silently keeps only the FIRST match per
    # seat if xp has duplicate (seat) rows -- an arbitrary pick among
    # duplicates, not an error. Guard rather than trust the input file is
    # one row per cell: a one-candidate-to-many-rows join upstream (the
    # exact shape found in docs/reviews/xgb-primary-flag-bugfixes-2026-09-10.md)
    # would otherwise feed this silently.
    dup <- xp[duplicated(xp$seat) | duplicated(xp$seat, fromLast = TRUE)]
    if (nrow(dup)) {
      stop(sprintf("xgb_primary_override(): %d duplicate seat row(s) for party %s, pair %s -- %s is not one row per (seat, party) cell",
                    nrow(dup), p, pair_label, f))
    }
    v <- stats::setNames(xp$xgb_pred, xp$seat)[rownames(out)]
    hit <- !is.na(v)
    out[hit, p] <- pmax(0, v[hit])
    n_hit <- n_hit + sum(hit); n_miss <- n_miss + sum(!hit)
  }
  out <- grn_tree_shrink_apply(out, shares, pair_label)   # AUSPOL_GRN_TREE_SHRINK, off by default
  out <- 100 * out / rowSums(out)
  cat(sprintf("XG1  xgb primary override ON for %s: %d cells replaced, %d kept (no xgb prediction)\n",
              pair_label, n_hit, n_miss))
  out
}

#' Predict LIVE primary shares with the final XGBoost model (not a backtest)
#'
#' Builds the same v6 feature columns `scripts/fit_xgb_primary_v6.R` builds
#' for the historical backtest, from the CURRENT forecast's own inputs, and
#' predicts with the model `scripts/fit_xgb_primary_v6_final.R` trained on
#' all 22 historical pairs (`output/xgb-primary-v6-final.model` /
#' `-v6-final-cols.json`). Same reference result as the backtest v6 arm:
#' pooled seat log loss 0.3403 -> ~0.3071 leave-one-pair-out, the best of
#' v1-v6 (`docs/reviews/xgb-primary-v5-seat-features-2026-09-10.md` for v5;
#' v6 adds the salience/emergence features -- jump, governed, permit,
#' surge_h, is_recipient -- on top of v5's set, built specifically because
#' v5's live smoke test found a severe side effect: Victoria's statewide
#' IND/OTH_RIGHT predicted share collapsed ~10x/~180x across 87 seats, 55 of
#' 87 predicting both classes exactly zero. v6 fixes this on the vic2022
#' backtest proxy (IND/OTH_RIGHT sums INCREASE slightly rather than
#' collapsing) -- but see the IMPORTANT CAVEAT below.
#'
#' **IMPORTANT CAVEAT, read before trusting this today**: the salience/surge
#' features (jump/governed/permit/surge_h/is_recipient) need a salience
#' corpus for the TARGET election. RETIRED 2026-10-27: the path below wrote
#' raw search level as `jump`, ~1000x the backtest scale, and its rows were
#' removed; `scripts/build_vic2026_salience_jump.R` is the comparable builder
#' (links from ~3 Nov). History of the retired path follows. A PARTIAL one existed for vic2026 --
#' `scripts/fetch_candidates_vic2026_prenomination.R` (Wikipedia, pre-
#' nomination, necessarily incomplete/unofficial) and
#' `scripts/fetch_seat_salience_vic2026_live.R` (real Google Trends data for
#' the IND/ONP/OTH_RIGHT candidates it found) feed into
#' `scripts/build_vic2026_salience_corpus.R`, which is what actually writes
#' into `output/salience-v6.csv` in the schema `governed_population()` reads
#' -- run that script (idempotent, safe to rerun) after either fetcher finds
#' new candidates. **This is a real, separate step, not automatic** -- an
#' earlier claim that it "activates with no further code change" once
#' nominations close was wrong: the two fetch scripts and the file this
#' function reads were never connected until `build_vic2026_salience_corpus.R`
#' was built. Coverage today: 46 of 88 seats, IND/ONP/OTH_RIGHT only -- most
#' seats and all other classes still run on safe defaults (jump=0,
#' governed=0, permit=1 protect, surge_h=0, is_recipient=0). Re-run all three
#' scripts in sequence after 9 Nov nominations close and a fuller candidate
#' list exists, to extend coverage -- that part, and only that part, needs no
#' further code change.
#'
#' **Ship decision**: Pete's explicit, contemporaneous instruction this
#' session was to ship whichever variant has the best pooled seat log loss
#' and iterate on regressions afterward, rather than waiting for every named
#' case to clear. Known, named, NOT fixed by this: SA2026 One Nation remains
#' broken (log loss 0.4536, essentially unchanged from v5's 0.4537 -- adding
#' salience features did not help this specific case, since `is_recipient`
#' still never fires for SA2026 ONP, a separate, already-documented
#' surge-hazard misattribution bug) -- this is a deliberate, informed
#' tradeoff, not an oversight. `AUSPOL_XGB_PRIMARY_LIVE` in
#' `published_flags.R` is the switch; set it back to "0" to revert to the
#' shipped-only model with no other change needed.
#'
#' @param shares The just-computed shipped-model shares matrix (seats x
#'   parties, summing to 100/row) -- becomes the `base_pred` feature.
#' @param mat22 Seat-level 2022 class shares matrix, same shape as `shares`.
#' @param a22 Named numeric vector, 2022 STATEWIDE class shares.
#' @param state_mean Named numeric vector, the forecast's statewide class
#'   shares this cycle.
#' @param level_split The same statewide with the others bucket split by
#'   [bucket_split_ratio()], as the training rows' `level_pred` is; used for
#'   `level_pred` only. `NULL` keeps `state_mean` (classes it lacks get 0).
#' @param returns `candidate_returns()` output, or `NULL` before vic2026
#'   nominations close (then same/same_mp default FALSE for every seat).
#' @param own_prev `personal_prior_vote()` output, or `NULL` before vic2026
#'   nominations close (then `own_prev_pcv` is NA for every row, routed by
#'   xgb's native missing-value handling, same as the backtest's treatment
#'   of thin/absent cells).
#' @param region Single string; must be one of the six regions the final
#'   model was trained on ("fed","nsw","qld","sa","vic","wa").
#' @param year Target election year, used for `load_seats(year, region)` and
#'   for identifying this election's own rows in `output/candidacies.csv`
#'   (`historic_elected`/`ballot_position`, both absent pre-nomination).
#'   `ballot_position` stays NA, which IS the same missing-value routing the
#'   model saw in training (60.6% missing there). `historic_elected` is NOT --
#'   it is never missing in training, only ever 0 or 1 -- so on a state
#'   election it defaults to 0, the value all 21 state training elections
#'   carry. This line previously claimed both were "fine, same missing-value
#'   routing"; that was an assumption written as a reassurance and never
#'   tested, and it cost the live forecast 45% of its predicted vote. See the
#'   note at the assignment.
#' @param prev_year Prior election year, for the corresponding prior-year
#'   candidacy row counts.
#' @param enabled Logical; defaults to `AUSPOL_XGB_PRIMARY_LIVE` env var == "1".
#' @return The overridden shares matrix, or `shares` unchanged if not
#'   enabled or the saved model/cols files are missing.
#' @export
xgb_primary_predict_live <- function(shares, mat22, a22, state_mean, returns,
                                      own_prev = NULL, region = "vic",
                                      year = 2026L, prev_year = 2022L,
                                      enabled = NULL, level_split = NULL) {
  if (is.null(enabled)) enabled <- identical(Sys.getenv("AUSPOL_XGB_PRIMARY_LIVE", "1"), "1")
  if (!isTRUE(enabled)) return(shares)
  model_f <- out_path("xgb-primary-v6-final.model")
  cols_f  <- out_path("xgb-primary-v6-final-cols.json")
  if (!file.exists(model_f) || !file.exists(cols_f)) {
    cat(sprintf("XG4! %s / %s missing -- run scripts/fit_xgb_primary_v6_final.R; shares unchanged\n", model_f, cols_f))
    return(shares)
  }
  model <- xgboost::xgb.load(model_f)
  # Seed ensemble (AUSPOL_XGB_ENSEMBLE): further members listed beside the main
  # (its log line is XG4c: run_all.R passes only codes with an a-c suffix to the
  # Actions log, so "XG4e" was silently filtered on the first daily run)
  # model; their raw predictions are averaged below. No manifest = one model.
  .ens_f <- out_path("xgb-primary-v6-final-ensemble.json")
  .extra <- list()
  if (file.exists(.ens_f)) {
    .mem <- jsonlite::fromJSON(readLines(.ens_f, warn = FALSE))
    for (.f in setdiff(.mem, basename(model_f))) {
      if (!file.exists(out_path(.f))) stop("xgb_primary_predict_live(): ensemble member ", .f, " listed but missing")
      .extra[[.f]] <- xgboost::xgb.load(out_path(.f))
    }
  }
  feat_cols <- jsonlite::fromJSON(readLines(cols_f))

  MAJ <- c("ALP", "LNP", "NAT")
  target_election <- sprintf("%s%d", region, year)
  prev_election    <- sprintf("%s%d", region, prev_year)
  cf <- out_path("candidacies.csv")
  n_prev <- NULL; agg_now <- NULL
  if (file.exists(cf)) {
    C <- data.table::fread(cf, showProgress = FALSE)
    n_prev <- C[C$election == prev_election][, .N, by = list(seat, party)]
    # candidacy-level, aggregated to (seat, party), TARGET election only --
    # will be empty pre-nomination (same shape as the backtest's own
    # target-election aggregation in fit_xgb_primary_v5.R). `swing`
    # DELIBERATELY excluded -- it is the target election's own outcome, and
    # using it here would be the same leakage the v5 fitting script refused.
    cand_now <- C[C$election == target_election]
    if (nrow(cand_now)) {
      cand_now[, historic_elected_l := toupper(as.character(historic_elected)) %in% c("Y", "TRUE", "1")]
      agg_now <- cand_now[, list(
        historic_elected_any = any(historic_elected_l, na.rm = TRUE),
        ballot_pos_min = suppressWarnings(min(as.numeric(ballot_position), na.rm = TRUE))
      ), by = list(seat, party)]
      agg_now[!is.finite(ballot_pos_min), ballot_pos_min := NA_real_]
    }
  }

  seats <- rownames(shares); parties <- colnames(shares)
  rows <- data.table::CJ(seat = seats, party = parties, sorted = FALSE)
  rows[, base_pred      := mapply(function(s, p) shares[s, p], seat, party)]
  # MUST MATCH fit_xgb_primary_v6.R's own AUSPOL_XGB_SEATPREV_NAFILL fill,
  # exactly the same env var and exactly the same default -- xgboost's
  # native NA handling means a party with no prior-election vote for this
  # seat is either "missing, route down the learned branch" or "a literal
  # 0", and training and serving must agree on which. Found by review
  # 2026-09-17 when the switch's default flipped in fit_xgb_primary_v6.R but
  # this serving path still hardcoded 0 -- currently harmless only because
  # output/xgb-primary-v6-final.model predates the flip; the next retrain
  # would silently reintroduce the train/serve mismatch the switch exists to
  # remove.
  .seatprev_nafill <- identical(Sys.getenv("AUSPOL_XGB_SEATPREV_NAFILL", "1"), "1")
  .seatprev_absent <- if (.seatprev_nafill) NA_real_ else 0
  rows[, seat_prev_pcv  := mapply(function(s, p) if (p %in% colnames(mat22)) mat22[s, p] else .seatprev_absent, seat, party)]
  rows[, level_prev  := vapply(party, function(p) if (p %in% names(a22)) unname(a22[[p]]) else 0, numeric(1))]
  lvl <- if (is.null(level_split)) state_mean else level_split
  rows[, level_pred  := vapply(party, function(p) if (p %in% names(lvl)) unname(lvl[[p]]) else 0, numeric(1))]
  # `level_pred` above is `state_mean` -- the forecast's OWN projected statewide,
  # never a result, because the election has not happened. That was already true
  # before 2026-09-11 and is why the published forecast never leaked on this
  # feature; what changed that day is that the model is now TRAINED on a
  # prediction too (AUSPOL_LEVEL_MODE="pred"), so training and serving finally
  # agree. Before, it learned to trust a feature that was exact in training and
  # approximate in production.
  #
  # `level_from_polls` says whether that statewide came from real polling. A
  # live forecast always has polls -- it could not have produced state_mean
  # otherwise -- so it is 1 here. In the training data it is 0 for the one pair
  # (wa2021, until its trend became fittable on 2026-10-13; the stored training
  # rows still carry 0 there until they are rebuilt). Both models carry the same
  # feature set; a column present in one and absent in the other is exactly the
  # mismatch being removed.
  rows[, level_from_polls := 1L]
  rows[, dev_prev    := seat_prev_pcv - level_prev]
  # AUSPOL_XGB_RATIO_FEATS: the same two columns, same formula, as fit_xgb_primary_v6.R builds for training
  # (prereg-growth-ratio-features-2026-10-18.md). Only when on, as there.
  if (identical(Sys.getenv("AUSPOL_XGB_RATIO_FEATS", "0"), "1")) {
    rows[, growth_ratio := (level_pred + 0.5) / (level_prev + 0.5)]
    rows[, ratio_dev := (growth_ratio - 1) * dev_prev]
  }
  # KEY-MATCHED, NOT merge()-THEN-POSITIONAL, throughout this function.
  # data.table::merge() defaults to sort=TRUE, which returns its result
  # re-sorted by the join key -- NOT in `rows`'s original CJ(sorted=FALSE)
  # order. Assigning `rows[, col := m$col]` afterward is a POSITIONAL
  # assignment, so it silently spliced every relational feature (n_cand_prev,
  # same/same_mp, own_prev_pcv, the load_seats() block, historic_elected/
  # ballot_position, and the salience features below) onto the WRONG
  # seat/party row for every prediction -- found by review before this ever
  # ran live, reproduced directly (not just read) by the reviewing agent.
  # match() on an explicit key, subsetting by position, has no such ordering
  # assumption -- the same safe pattern already used for surge_h/is_recipient
  # further down in this function, now applied everywhere.
  key_now <- paste(rows$seat, rows$party)

  rows[, n_cand_prev := 0L]
  if (!is.null(n_prev)) {
    idx <- match(key_now, paste(n_prev$seat, n_prev$party))
    rows[, n_cand_prev := ifelse(is.na(idx), 0L, n_prev$N[idx])]
  }
  rows[, n_cand_now := 1L]   # unknown pre-nomination; matches the backtest fallback
  # AUSPOL_LIVE_N_CAND ("1" = on, SHIPPED 2026-11-15 on Pete's "Ship it" after the walk; "0" = the old constant): once the nomination
  # list is FINAL (nom_live_on(): the list the zeroing trusts), n_cand_now is the number of candidates of the
  # class in the seat, as every training row carries it (fit_xgb_primary_v6.R: `.N` by seat and party, 1 where
  # the class has no row). Until then the constant 1 above stays: a provisional list under-counts. Found
  # 15 Nov 2026: 110 of vic2026's 616 seat-classes had more than one candidate and all were served as 1.
  .lnc <- Sys.getenv("AUSPOL_LIVE_N_CAND", "1")
  if (!.lnc %in% c("0", "1")) stop("AUSPOL_LIVE_N_CAND must be \"0\" or \"1\", not ", .lnc)
  if (identical(.lnc, "1")) {
    if (file.exists(cf) && exists("cand_now", inherits = FALSE) && nrow(cand_now) && nom_live_on(target_election)) {
      .ncn <- cand_now[, list(n_now = .N), by = list(seat, party)]
      .ix <- match(key_now, paste(.ncn$seat, .ncn$party))
      .val <- ifelse(is.na(.ix), 1L, .ncn$n_now[.ix])
      rows[, n_cand_now := .val]
      cat(sprintf("XNC1 n_cand_now from the final list for %s: %d of %d seat-classes have a candidacy row, %d with more than one candidate (max %d)\n",
                  target_election, sum(!is.na(.ix)), nrow(rows), sum(.val > 1L), max(.val)))
    } else cat(sprintf("XNC1! AUSPOL_LIVE_N_CAND=1 but %s has no final nomination list (AUSPOL_NOM_LIVE) -- n_cand_now stays 1 for every row\n",
                       target_election))
  }
  # AUSPOL_XGB_CONTEST: who stands, from the confirmed nomination list (AUSPOL_NOM_LIVE=1, the list the zeroing
  # uses). Before it loads, every class is assumed to stand everywhere (stands_i 1, level_contested = level_pred),
  # which is what the live forecast assumes today. prereg-contest-features-2026-10-20.md.
  if (identical(Sys.getenv("AUSPOL_XGB_CONTEST", "0"), "1")) {
    nom <- if (nom_live_on(target_election))
      live_nominations(seats, election = target_election, prior = prev_election)$target else NULL
    if (is.null(nom) || !nrow(nom)) {
      rows[, stands_i := 1L]
      rows[, level_contested := level_pred]
      cat(sprintf("XCT2 %s: contest features ON, no confirmed nomination list: every class assumed to stand in every seat\n",
                  target_election))
    } else {
      ns <- normalise_seat(nom$seat)
      cf <- contest_features(rep(target_election, nrow(rows)), normalise_seat(rows$seat), rows$party, rows$level_pred,
                             paste(target_election, ns, nom$party), rep(target_election, nrow(nom)), ns)
      rows[, stands_i := cf$stands_i]
      rows[, level_contested := cf$level_contested]
      cat(sprintf("XCT2 %s: contest features ON from the nomination list: %d of %d seat-classes stand (%d seats with no candidacy treated as standing)\n",
                  target_election, sum(cf$stands_i), nrow(rows), attr(cf, "unknown_seats")))
    }
  }
  rows[, same_i := 0L]; rows[, same_mp_i := 0L]
  if (!is.null(returns)) {
    R <- data.table::as.data.table(returns)
    idx <- match(key_now, paste(R$seat, R$party))
    rows[, same_i := ifelse(is.na(idx), 0L, as.integer(R$same[idx]))]
    if ("same_mp" %in% names(R)) rows[, same_mp_i := ifelse(is.na(idx), 0L, as.integer(R$same_mp[idx]))]
  }
  rows[, is_major_i := as.integer(party %in% MAJ)]

  # own_prev_pcv: the identity-matched candidate's own prior share, from
  # personal_prior_vote() -- distinct from the seat/class-level `seat_prev_pcv` above.
  rows[, own_prev_pcv := NA_real_]
  if (!is.null(own_prev)) {
    OP <- data.table::as.data.table(own_prev)
    if (all(c("seat", "party", "own_prev_pcv") %in% names(OP))) {
      idx <- match(key_now, paste(OP$seat, OP$party))
      rows[, own_prev_pcv := OP$own_prev_pcv[idx]]
    }
  }

  # seat-level, from load_seats() -- absent entirely for WA (no seat-notes
  # file exists there; NA is correct, xgb routes it natively, same as the
  # backtest's treatment of this exact gap).
  rows[, `:=`(margin = NA_real_, fed_swing = NA_real_, retirement_i = NA_integer_,
              soph_cand_i = NA_integer_, soph_party_i = NA_integer_,
              prev_swing = NA_real_, is_incumbent_party_i = NA_integer_)]
  sf <- tryCatch(data.table::as.data.table(load_seats(year, region)), error = function(e) NULL)
  if (!is.null(sf) && nrow(sf)) {
    # The anchor's incumbent field distinguishes LIB/NAT/LNP where
    # classify_party() buckets all three as "LNP" -- same mapping the v5
    # fitting script uses, so retirement/soph_cand/soph_party (which
    # describe the INCUMBENT's situation) attach to the right row.
    sf[, incumbent_class := ifelse(incumbent %in% c("LIB", "NAT", "LNP"), "LNP", incumbent)]
    idx <- match(rows$seat, sf$seat)
    rows[, margin := sf$margin[idx]]
    # AUSPOL_SEAT_CONTEXT_MARGIN=all: the same estimated two-party margin the
    # training features carry (scripts/build_seat_context.R), one source for
    # every election. plans/prereg-seat-context-complete-2026-09-28.md.
    if (identical(Sys.getenv("AUSPOL_SEAT_CONTEXT_MARGIN", "0"), "all")) {
      .tf <- out_path("seat-tpp-estimates.csv")
      if (!file.exists(.tf)) stop("AUSPOL_SEAT_CONTEXT_MARGIN=all needs ", .tf, " (scripts/build_seat_context.R)")
      .tp <- data.table::fread(.tf, showProgress = FALSE)
      .prev_lab <- paste0(region, prev_year)
      .tp <- .tp[.tp$election == .prev_lab]
      .est <- .tp$tpp[match(normalise_seat(rows$seat), .tp$s)] - 50
      rows[is.finite(.est), margin := .est[is.finite(.est)]]
      cat(sprintf("SC9  %s: margin from our %s two-party estimate for %d of %d rows\n",
                  paste0(region, year), .prev_lab, sum(is.finite(.est)), nrow(rows)))
    }
    rows[, fed_swing := sf$fed_swing[idx]]
    rows[, retirement_i := as.integer(sf$retirement[idx])]
    rows[, soph_cand_i := as.integer(sf$soph_cand[idx])]
    rows[, soph_party_i := as.integer(sf$soph_party[idx])]
    rows[, prev_swing := sf$prev_swing[idx]]
    rows[, is_incumbent_party_i := as.integer(rows$party == sf$incumbent_class[idx])]
  } else {
    cat(sprintf("XG4! load_seats(%d, %s) unavailable -- seat-file features NA for every row\n", year, region))
  }

  # SEAT_OUTPERF, PORTED FROM fit_xgb_primary_v6.R -- shipped there 2026-09-16
  # (831d693) and never wired here, so the live-serving model has been
  # missing it since the day it shipped. Found 2026-09-17 while reviewing the
  # base_margin fork's output: v6_final.R trains on 40 features against
  # v6.R's own list, and seat_outperf was the undocumented difference (the
  # other, x_notional_adj, is a deliberate federal-only exclusion, commented
  # at v6_final.R's feat_cols). Live for vic2026 today: 20 seats currently
  # have a retiring major-party incumbent, exactly the condition this
  # feature is gated to.
  #
  # `seat_outperf = seat_prev_pcv - level_prev` is identical to the training
  # side's `seat_prev_pcv - .state_prev_level`: both are the party's PRIOR
  # election's seat share minus that SAME prior election's statewide share
  # (level_prev here is built from a22, the prior-election state shares --
  # see the comment above where it's set).
  #
  # GATE: training uses `retire_derived` (a name-matched signal built by
  # scripts/build_retirement_derived.py specifically because the seat file's
  # own `retirement` column is unreliable on OLDER pairs -- eleven of the
  # twenty-three training pairs have it hardcoded to 0). That does not apply
  # here: this is the live target election, load_seats() is the anchor's
  # CURRENT clone, and `retirement_i`/`is_incumbent_party_i` are already
  # built two blocks above from that same file. Using them directly is lower
  # risk than extending build_retirement_derived.py's hardcoded election-pair
  # map for an unconcluded election it was never designed to cover.
  # Which side lost its member, the same helper the training scripts use
  # (AUSPOL_XGB_DEPARTED_SIDE; plans/prereg-departed-member-sides-2026-09-28.md).
  add_departed_side(rows, "seat")
  rows[, seat_outperf := seat_prev_pcv - level_prev]
  .outperf_gate <- !is.na(rows$retirement_i) & !is.na(rows$is_incumbent_party_i) &
                   rows$retirement_i == 1L & rows$is_incumbent_party_i == 1L
  rows[, seat_outperf := ifelse(.outperf_gate, seat_outperf, NA_real_)]
  cat(sprintf("XG8  seat_outperf gated (NA-filled elsewhere): %d of %d rows carry a real value\n",
              sum(.outperf_gate), nrow(rows)))

  # `historic_elected_i` DEFAULTS TO 0 FOR A STATE ELECTION, NOT NA.
  #
  # It is built from the AEC's HistoricElected column, which exists only in
  # FEDERAL files -- scripts/build_candidacies.R falls to `else NA` for every
  # state commission, and the downstream %in% c("Y","TRUE","1") maps that to
  # FALSE. So all 21 state elections in the training corpus carry a constant
  # 0, and the model has never seen this feature missing on a state row.
  #
  # Handing it NA is therefore not "the same missing-value routing" the old
  # comment claimed. It is a value the model has no experience of, and
  # xgboost sends every such row down a default branch calibrated for nothing:
  # measured 2026-09-14, the live Victorian rows summed to a median of 54.3
  # where the same model's out-of-fold predictions sum to 91-105 on all 23
  # backtest pairs. Renormalising each seat back to 100 then HID it -- shares
  # summing to 100, plausible-looking concentration -- while the Coalition sat
  # at 6% in Melton and One Nation was handed 43% by the rescale. Setting this
  # to 0 restored the median row sum to 98.7.
  #
  # 0 is not a fallback here, it is the correct value: it is what every state
  # election in the training data carries. A FEDERAL live forecast must keep
  # NA, because there the feature is real and a missing value means unknown.
  #
  # This is a stopgap for the live path only. The underlying defect is that
  # the feature is never computed for state elections at all -- 21 elections
  # recording zero returning members, which is false about the world and makes
  # the column a federal/state label inside the model. Backfilling it from
  # candidacies.csv is queued in docs/NEXT-STEPS.md.
  # Computed OUTSIDE the brackets and named differently from the argument.
  # `rows` has no `region` column today, so a bare `region` in `j` does resolve
  # to the function argument -- but that is a property of the current column
  # set, not of the code, and adding a `region` column later would silently
  # rebind it to a vector of "vic" and make identical(region, "fed") FALSE by
  # a different route. Eight instances of exactly this are recorded in
  # CLAUDE.md, and its rule is to copy the argument to a differently-named
  # local first rather than rely on the absence of a collision.
  .he_default <- if (identical(region, "fed")) NA_integer_ else 0L
  rows[, historic_elected_i := .he_default]
  rows[, ballot_pos_min := NA_real_]
  if (!is.null(agg_now)) {
    idx <- match(key_now, paste(agg_now$seat, agg_now$party))
    .he <- as.integer(agg_now$historic_elected_any[idx])
    # Only overwrite where the candidacy data actually says something, so a
    # seat/party with no nomination row keeps the state default rather than
    # reverting to NA.
    # Indexed explicitly rather than with a logical on both sides. The logical
    # form is correct -- i and j select the same positions in the same order --
    # but "aligned because both filters happen to agree" is the kind of thing
    # that is true until someone edits one side.
    .ok <- which(!is.na(.he))
    rows[.ok, historic_elected_i := .he[.ok]]
    rows[, ballot_pos_min := agg_now$ballot_pos_min[idx]]
  }

  # SALIENCE/EMERGENCE FEATURES (v6, new vs v5): jump, governed, permit,
  # surge_h, is_recipient. Both governed_population() and surge_hazard_for()
  # need a salience corpus for the TARGET election, which does not exist for
  # vic2026 until nominations close (12 noon, 9 Nov 2026) -- SAME gap already
  # handled the identical way for arm CS/surge-v2 elsewhere in
  # fit_seats_full.R (.returns/.permit and .hz there). Falls back to the safe
  # defaults for every row until then, printed rather than silent; activates
  # automatically once vic2026's salience corpus exists, no further code
  # change needed -- see this function's own docstring for what that means
  # for the degeneracy fix specifically.
  rows[, `:=`(jump = 0, governed = 0L, permit = 1L, surge_h = 0, is_recipient = 0L)]
  sal <- tryCatch(governed_population(target_election, prev_election, region,
                                      surge_levels = surge_levels_live(target_election, state_mean)),
                   error = function(e) {
                     cat(sprintf("XG5! governed_population() FAILED for %s (not just \"no corpus yet\"): %s\n",
                                 target_election, conditionMessage(e)))
                     NULL
                   })
  if (!is.null(sal) && nrow(sal)) {
    sal[, permit_v := salience_screen(jump, governed)]
    SAL <- sal[, .(permit = as.integer(any(permit_v == 1)),
                   governed = as.integer(any(governed == 1)),
                   jump = max(jump, na.rm = TRUE)),
               by = .(seat, party)]
    idx <- match(key_now, paste(SAL$seat, SAL$party))
    rows[, jump := ifelse(is.na(idx), 0, SAL$jump[idx])]
    rows[, governed := ifelse(is.na(idx), 0L, SAL$governed[idx])]
    # "No claim" defaults to PROTECT (permit=1), not "verified safe" -- see
    # the identical fix and reasoning in scripts/fit_xgb_primary_v4.R and
    # docs/reviews/xgb-primary-flag-bugfixes-2026-09-10.md.
    # Since 2026-09-20 a silent screen returns NA, so any(permit_v == 1) is NA
    # for a seat-class where every governed row is silent; the training
    # scripts fill that NA with 1 after building SAL, and the live path must
    # agree with what the model was trained on (review gate, 2026-09-20).
    rows[, permit := ifelse(is.na(idx) | is.na(SAL$permit[idx]), 1L, SAL$permit[idx])]
    # Whether the candidate HAS a salience row, for the breakout classifier
    # (R/breakout_mix.R), which reads a missing row as unknown, not as zero.
    # Not a model column: X below selects feat_cols only.
    rows[, bo_sal_row := as.integer(!is.na(idx))]
    cat(sprintf("XG5  salience corpus found for %s: %d of %d seat-classes matched\n",
                target_election, sum(!is.na(idx)), nrow(rows)))
  } else {
    cat(sprintf("XG5! no salience corpus yet for %s -- jump/governed/permit at safe defaults for every row\n",
                target_election))
  }
  v2_train_pairs <- list(
    list(election = "fed2010", prev = "fed2007", region = "fed"),
    list(election = "fed2013", prev = "fed2010", region = "fed"),
    list(election = "fed2016", prev = "fed2013", region = "fed"),
    list(election = "fed2019", prev = "fed2016", region = "fed"),
    list(election = "fed2022", prev = "fed2019", region = "fed"),
    list(election = "vic2022", prev = "vic2018", region = "vic"),
    list(election = "nsw2023", prev = "nsw2019", region = "nsw"),
    list(election = "sa2026",  prev = "sa2022",  region = "sa"),
    list(election = "wa2008",  prev = "wa2005",  region = "wa"))
  hz <- tryCatch(surge_hazard_for(target_election, prev_election, region, v2_train_pairs),
                 error = function(e) {
                   cat(sprintf("XG5! surge_hazard_for() FAILED for %s (not just \"no corpus yet\"): %s\n",
                               target_election, conditionMessage(e)))
                   NULL
                 })
  if (!is.null(hz)) {
    sh <- setNames(hz$seat_hazard$surge_h, hz$seat_hazard$seat)[rows$seat]
    rows[, surge_h := ifelse(is.na(sh), 0, unname(sh))]
    if (!is.null(hz$seat_recipient)) {
      rc <- setNames(hz$seat_recipient$party, hz$seat_recipient$seat)[rows$seat]
      rows[, is_recipient := as.integer(!is.na(rc) & unname(rc) == party)]
    }
    cat(sprintf("XG5  surge hazard found for %s: %d seats\n", target_election, nrow(hz$seat_hazard)))
  } else {
    cat(sprintf("XG5! no surge hazard yet for %s -- surge_h/is_recipient at safe defaults for every row\n",
                target_election))
  }

  party_levels <- c("ALP","GRN","IND","LNP","NAT","ONP","OTH","OTH_RIGHT")
  region_levels <- c("fed","nsw","nt","qld","sa","vic","wa")   # nt 2026-10-13: a model trained with region_nt and a predictor without it skips silently
  for (p in party_levels) rows[[paste0("party_", p)]] <- as.integer(rows$party == p)
  for (r in region_levels) rows[[paste0("region_", r)]] <- as.integer(region == r)

  # Senate geography, when the shipped model was trained with it
  # (AUSPOL_XGB_SENATE=1): the same R/senate_features.R the training used.
  if (any(c("senate_pct", "senate_dev") %in% feat_cols)) {
    .lp <- paste0(region, year)
    .sf <- senate_features(data.table::data.table(pair = .lp, seat = rows$seat, party = rows$party),
                           majors = !identical(Sys.getenv("AUSPOL_XGB_SENATE", "0"), "minor"))
    rows[, senate_pct := .sf$senate_pct]
    rows[, senate_dev := .sf$senate_dev]
    if (all(is.na(rows$senate_pct))) cat("XS1!! live Senate features ALL NA -- the model expects them; check output/senate-vic2026.csv shipped
")
  }
  # Endorsement (AUSPOL_XGB_ENDORSE=1): the same R/endorsement_features.R.
  if (any(c("c200", "voices") %in% feat_cols)) {
    .lp <- paste0(region, year)
    .en <- endorsement_features(data.table::data.table(pair = .lp, seat = rows$seat, party = rows$party))
    rows[, c200 := .en$c200]
    rows[, voices := .en$voices]
  }
  # Booth pattern (AUSPOL_XGB_BOOTH=1): the same R/booth_features.R.
  if (any(c("booth_spread", "early_gap") %in% feat_cols)) {
    .lp <- paste0(region, year)
    .bf <- booth_features(data.table::data.table(pair = .lp, seat = rows$seat, party = rows$party))
    rows[, booth_spread := .bf$booth_spread]
    rows[, early_gap := .bf$early_gap]
    if (all(is.na(rows$booth_spread))) cat("XB1!! live booth features ALL NA -- check output/booth-features-vic2026.csv shipped
")
  }
  # Council history (AUSPOL_XGB_COUNCIL=1): the same R/council_features.R.
  if (any(grepl("^council_", feat_cols))) {
    .lp <- paste0(region, year)
    .cf <- council_features(data.table::data.table(pair = .lp, seat = rows$seat, party = rows$party))
    for (.cc in c("council_mayor", "council_elected", "council_lost", "council_pct")) rows[, (.cc) := .cf[[.cc]]]
    if (!any(.cf$council_elected > 0 | .cf$council_mayor > 0, na.rm = TRUE))
      cat("XC1!! live council features: no mayor or councillor found for", .lp, "-- check output/council-history.csv shipped
")
  }
  # Political compass & blinded IND quality (AUSPOL_XGB_COMPASS=1): R/compass_features.R.
  if (any(COMPASS_PRIMARY_COLS %in% feat_cols)) {
    .lp <- paste0(region, year)
    .cp <- compass_primary_features(data.table::data.table(pair = .lp, seat = rows$seat, party = rows$party))
    for (.cc in COMPASS_PRIMARY_COLS) rows[, (.cc) := .cp[[.cc]]]
  }
  # Cross-party seat-composition & statewide-swing context (AUSPOL_XGB_SEAT_CTX=1):
  # strictly pre-election, derived only from base_pred, level_prev, level_pred.
  if (any(SEAT_CTX_COLS %in% feat_cols)) {
    rows <- add_seat_context_features(rows, group_col = NULL)
  }
  # Within-pair z-scored vintage Census demographics (AUSPOL_XGB_CENSUS_Z=top3|all):
  # strictly pre-election vintage census (output/census-features.csv), z-scored within target_election.
  if (any(CENSUS_Z_ALL_COLS %in% feat_cols)) {
    .cz_mode <- if (any(setdiff(CENSUS_Z_ALL_COLS, CENSUS_Z_TOP3_COLS) %in% feat_cols)) "all" else "top3"
    rows <- add_census_z_features(rows, group_col = NULL, target_pair = target_election, mode = .cz_mode)
  }
  miss <- setdiff(feat_cols, names(rows))
  if (length(miss)) stop("xgb_primary_predict_live(): model expects columns not built here: ",
                          paste(miss, collapse = ", "))
  # AUSPOL_SITTING_MEMBER_ADJ=1: the same sitting-member shift the training
  # features carry (scripts/fit_xgb_primary_v6.R), for THIS election, fitted
  # there on every earlier election. plans/prereg-sitting-member-baseline-2026-09-28.md.
  if (identical(Sys.getenv("AUSPOL_SITTING_MEMBER_ADJ", "0"), "1")) {
    .shf <- out_path("sitting-member-shift.csv")
    .lab <- paste0(region, year)
    if (!file.exists(.shf)) stop("AUSPOL_SITTING_MEMBER_ADJ=1 needs ", .shf, " (scripts/fit_xgb_primary_v6.R)")
    .sh <- data.table::fread(.shf, showProgress = FALSE)
    .sh <- .sh[.sh$pair == .lab]
    if (!nrow(.sh)) stop("sitting-member-shift.csv has no row for ", .lab)
    .g <- sitting_member_group(rows, "seat")
    .add <- .sh$shift[match(.g, .sh$group)]
    .add[is.na(.add)] <- 0
    rows[, base_pred := base_pred + .add]
    cat(sprintf("SM2  %s: sitting-member shift applied to %d rows (%s)\n", .lab, sum(.add != 0),
                paste(sprintf("%s %+.2f", .sh$group, .sh$shift), collapse = ", ")))
  }
  # AUSPOL_CONTEST_BASE=1: the same new-to-seat fill the training base_pred carries (scripts/fit_xgb_primary_v6.R),
  # with this election's weight fitted there on every earlier election. Who stands comes from the confirmed
  # nomination list (AUSPOL_NOM_LIVE=1); without it nothing moves. plans/prereg-contest-base-2026-10-20.md.
  if (identical(Sys.getenv("AUSPOL_CONTEST_BASE", "0"), "1")) {
    .lab <- paste0(region, year)
    .nom <- if (nom_live_on(target_election))
      live_nominations(seats, election = target_election, prior = prev_election)$target else NULL
    if (is.null(.nom) || !nrow(.nom)) {
      cat(sprintf("CB2  %s: contest base ON, no confirmed nomination list: nothing moved\n", .lab))
    } else {
      .cbf <- out_path("contest-base-weight.csv")
      if (!file.exists(.cbf)) stop("AUSPOL_CONTEST_BASE=1 needs ", .cbf, " (scripts/fit_xgb_primary_v6.R)")
      .cbw <- data.table::fread(.cbf, showProgress = FALSE)
      .cbw <- .cbw[.cbw$pair == .lab]
      if (nrow(.cbw) != 1L) stop("contest-base-weight.csv has ", nrow(.cbw), " rows for ", .lab, ", expected 1")
      .st <- paste(normalise_seat(rows$seat), rows$party) %in% paste(normalise_seat(.nom$seat), .nom$party)
      .gap <- contest_base_gap(rep(.lab, nrow(rows)), rows$seat, rows$party, rows$base_pred, rows$seat_prev_pcv,
                               rows$level_pred, .st)
      rows[, base_pred := base_pred + .cbw$w * .gap]
      cat(sprintf("CB2  %s: contest base ON from the nomination list: %d new-to-seat cells moved by weight %.3f (mean gap %+.2f points)\n",
                  .lab, sum(.gap != 0), .cbw$w, if (any(.gap != 0)) mean(.gap[.gap != 0]) else 0))
    }
  }
  X <- as.matrix(rows[, ..feat_cols])
  # MUST MATCH fit_xgb_primary_v6_final.R's own training DMatrix exactly --
  # that script sets base_margin=base_pred whenever AUSPOL_XGB_BASE_MARGIN is
  # "1" or "2" (shipped 2026-09-17 at "2"). Predicting on a plain matrix with
  # no base_margin would silently return the model's own near-zero base_score
  # plus the boosted correction -- i.e. roughly "the residual" instead of
  # "the residual plus base_pred" -- a wrong-scale number for every row, not
  # a subtle miscalibration. `dtest`'s base_margin must be set even when the
  # switch is off (`0`) below, since setting base_margin=0 is a no-op for a
  # model trained without one -- this keeps the two code paths identical
  # rather than branching on the switch here too.
  .base_margin_mode <- Sys.getenv("AUSPOL_XGB_BASE_MARGIN", "2")
  # A bare scalar 0 here throws inside xgboost::setinfo() ("Invalid size for
  # `base_margin`") whenever nrow(rows) > 1 -- setinfo requires length(info)
  # %% n_samples == 0, and a length-1 vector against N>1 rows fails that
  # check. Found by review 2026-09-17 before this mode was ever exercised
  # live (default is "2"), but AUSPOL_XGB_BASE_MARGIN=0 is exactly the value
  # someone sets to reproduce the pre-base_margin arm for a comparison.
  .margin <- if (.base_margin_mode %in% c("1", "2")) rows$base_pred else rep(0, nrow(rows))
  # (the sitting-member shift, when on, was applied to rows$base_pred above,
  # before the feature matrix was built)
  dtest <- xgboost::xgb.DMatrix(data = X, missing = NA)
  xgboost::setinfo(dtest, "base_margin", .margin)
  pred <- predict(model, dtest)
  if (length(.extra)) {
    for (.m in .extra) pred <- pred + predict(.m, dtest)
    pred <- pred / (1 + length(.extra))
    cat(sprintf("XG4c  live xgb: %d-model seed ensemble averaged
", 1 + length(.extra)))
  }
  # AUSPOL_TRACE_SEAT (diagnostic; unset does nothing): each class's tree contributions in that seat, averaged over
  # the ensemble members as the prediction is, printed as TRS2 with the check that they add up to the prediction.
  .ts <- Sys.getenv("AUSPOL_TRACE_SEAT", "")
  # Its own tryCatch: this function runs inside fit_seats_full.R's .try(), so an error here would otherwise drop the
  # whole xgb layer from the run (XG4!!) because of a printout. The trace only reads `pred`, `X` and `rows`.
  if (nzchar(.ts) && any(rows$seat == .ts)) tryCatch({
    .ti <- which(rows$seat == .ts)
    .dt <- xgboost::xgb.DMatrix(data = X[.ti, , drop = FALSE], missing = NA)
    xgboost::setinfo(.dt, "base_margin", .margin[.ti])
    .ms <- c(list(model), unname(.extra))
    .sh <- Reduce(`+`, lapply(.ms, function(m) predict(m, .dt, predcontrib = TRUE))) / length(.ms)
    .sh <- as.matrix(.sh); .nb <- ncol(.sh)   # the last column is the bias (BIAS); the rest follow X's columns
    .fn <- colnames(.sh)[-.nb]; if (is.null(.fn) || length(.fn) != ncol(X)) .fn <- colnames(X)
    for (k in seq_along(.ti)) {
      feat <- .sh[k, -.nb]; o <- order(-abs(feat))[seq_len(min(10L, length(feat)))]
      xv <- X[.ti[k], match(.fn[o], colnames(X))]
      cat(sprintf("TRS2 %s %-9s base_pred %.2f -> trees %.2f (bias %.2f, contributions sum %+.2f, check %.4f) | top: %s\n",
                  .ts, rows$party[.ti[k]], .margin[.ti[k]], pred[.ti[k]], .sh[k, .nb], sum(feat), sum(.sh[k, ]) - pred[.ti[k]],
                  paste(sprintf("%s=%s %+.2f", .fn[o], format(signif(xv, 4)), feat[o]), collapse = "; ")))
    }
  }, error = function(e) cat(sprintf("TRS2!! tree-contribution trace failed (%s); the prediction is unaffected\n", conditionMessage(e))))
  rows[, xgb_pred := pmax(0, pred)]
  # Compositional Simplex-MSE primary blend (AUSPOL_PRIMARY_SIMPLEX_W > 0):
  # loads the matching final simplex ensemble built by fit_xgb_primary_v6_final.R.
  .sm_w <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_PRIMARY_SIMPLEX_W", "0.35")))
  if (is.finite(.sm_w) && .sm_w > 0) {
    .sm_pref <- out_path("xgb-primary-v6-final-simplex")
    if (file.exists(paste0(.sm_pref, ".json"))) {
      .sm_obj <- load_primary_simplex_xgb(.sm_pref)
      .sm_p <- predict_primary_simplex_xgb(.sm_obj, X, rows$base_pred, rows$seat)
      rows[, xgb_pred := (1 - .sm_w) * xgb_pred + .sm_w * .sm_p]
      cat(sprintf("XG4s  live primary Simplex-MSE blend ON (w=%.2f, %d member(s))\n", .sm_w, length(.sm_obj$models)))
    } else {
      cat(sprintf("XG4s! AUSPOL_PRIMARY_SIMPLEX_W=%.2f but %s.json missing -- run scripts/fit_xgb_primary_v6_final.R; using standard xgb only\n", .sm_w, .sm_pref))
    }
  }
  # LNP-only L2 Ridge residual blend (AUSPOL_PRIMARY_LNP_RIDGE_W > 0):
  # loads the matching final LNP ridge artifact built by fit_xgb_primary_v6_final.R.
  .lr_w <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_PRIMARY_LNP_RIDGE_W", "0.25")))
  if (is.finite(.lr_w) && .lr_w > 0) {
    .lr_path <- out_path("xgb-primary-v6-final-lnp-ridge.json")
    if (file.exists(.lr_path)) {
      .lr_obj <- load_primary_lnp_ridge(.lr_path)
      .idx_lnp <- which(rows$party == "LNP")
      if (length(.idx_lnp)) {
        .lr_p <- predict_primary_lnp_ridge(.lr_obj, X[.idx_lnp, , drop = FALSE], rows$base_pred[.idx_lnp])
        rows[.idx_lnp, xgb_pred := (1 - .lr_w) * xgb_pred + .lr_w * .lr_p]
        cat(sprintf("XG4r  live primary LNP Ridge blend ON (w=%.2f, n_lnp=%d, lam=%.0f)\n",
                    .lr_w, length(.idx_lnp), .lr_obj$lambda))
      }
    } else {
      cat(sprintf("XG4r! AUSPOL_PRIMARY_LNP_RIDGE_W=%.2f but %s missing -- run scripts/fit_xgb_primary_v6_final.R; LNP unchanged\n", .lr_w, .lr_path))
    }
  }
  # The finished pre-election feature rows, kept for the breakout classifier
  # (AUSPOL_BREAKOUT_MIX, R/breakout_mix.R). Changes nothing returned here.
  .bo_stash_live(target_election, rows)

  out <- shares
  for (p in parties) {
    v <- stats::setNames(rows[rows$party == p]$xgb_pred, rows[rows$party == p]$seat)[seats]
    hit <- !is.na(v)
    out[hit, p] <- v[hit]
  }
  out <- grn_tree_shrink_apply(out, shares, target_election)   # AUSPOL_GRN_TREE_SHRINK, off by default
  out <- 100 * out / rowSums(out)
  cat(sprintf("XG4  LIVE xgb v6 primary prediction ON for %s: %d seat-classes overridden\n", region, nrow(rows)))
  out
}

#' Who is standing, as two xgb features (`AUSPOL_XGB_CONTEST`)
#'
#' `stands_i` is 1 where the class has a candidacy in the seat, else 0; a seat with no candidacy at all in the
#' list (vic2022 Narracan's deferred election) is unknown and counts as standing everywhere, as the live zeroing
#' leaves such seats untouched. `level_contested` is the class's level where it stands:
#' `level_pred * n_seats / max(n_contesting, 1)`, counted per election. One row per (pair, seat, party) is
#' required. Used by `scripts/fit_xgb_primary_v6.R` (training) and [xgb_primary_predict_live()] (serving).
#' docs/plans/prereg-contest-features-2026-10-20.md.
#' @param pair,seat,party,level_pred The feature rows.
#' @param cand_key `paste(election, seat, party)` of every candidacy.
#' @param cand_election,cand_seat The candidacies' election and seat.
#' @return data.frame(stands_i, level_contested), attribute `unknown_seats`.
#' @noRd
contest_features <- function(pair, seat, party, level_pred, cand_key, cand_election, cand_seat) {
  rk <- paste(pair, seat, party)
  if (anyDuplicated(rk)) stop("contest_features: duplicate (pair, seat, party) rows, e.g. ", rk[anyDuplicated(rk)])
  stands <- rk %in% cand_key
  covered <- paste(pair, seat) %in% paste(cand_election, cand_seat)
  stands[!covered] <- TRUE
  n_seats <- stats::ave(seq_along(seat), pair, FUN = function(i) length(unique(seat[i])))
  n_cont <- stats::ave(as.numeric(stands), pair, party, FUN = sum)
  out <- data.frame(stands_i = as.integer(stands), level_contested = level_pred * n_seats / pmax(n_cont, 1))
  attr(out, "unknown_seats") <- length(unique(paste(pair, seat)[!covered]))
  out
}

#' How far a new-to-seat candidate's baseline sits below the party's vote where it stands (`AUSPOL_CONTEST_BASE`)
#'
#' For each (pair, party) in `classes`, the class's statewide vote in seat-share points is `level_pred * n_seats`.
#' Seats where it stood last time keep their `base_pred`; what is left is spread evenly over the seats where it
#' stands for the first time (`fill`). Returns `fill - base_pred` on those new-to-seat standing cells and 0 on every
#' other cell. Only real candidacies count as standing (a seat missing from the list moves nothing).
#' docs/plans/prereg-contest-base-2026-10-20.md.
#' @param pair,seat,party,base_pred,prev_share,level_pred The feature rows; `prev_share` NA or 0 means new to seat.
#' @param stands Logical, the class has a candidacy in the seat.
#' @param classes Single-party classes the fill applies to.
#' @return Numeric gap, one per row.
#' @noRd
contest_base_gap <- function(pair, seat, party, base_pred, prev_share, level_pred, stands, classes = "ONP") {
  if (anyDuplicated(paste(pair, seat, party))) stop("contest_base_gap: duplicate (pair, seat, party) rows")
  n_seats <- stats::ave(seq_along(seat), pair, FUN = function(i) length(unique(seat[i])))
  ok <- stands & party %in% classes & is.finite(base_pred) & is.finite(level_pred)
  new <- ok & (is.na(prev_share) | prev_share == 0)
  ret <- ok & !new
  grp <- paste(pair, party)
  ret_sum <- stats::ave(ifelse(ret, base_pred, 0), grp, FUN = sum)
  k_new <- stats::ave(as.numeric(new), grp, FUN = sum)
  fill <- pmax(0, (level_pred * n_seats - ret_sum) / pmax(k_new, 1))
  ifelse(new, fill - base_pred, 0)
}

#' Time-forward weight on [contest_base_gap()]
#'
#' The no-intercept slope of `resid` (actual minus base_pred) on `gap` over earlier elections' non-zero-gap cells,
#' SE clustered on election, shrunk toward 0 by its own signal to noise (`b * b^2 / (b^2 + se^2)`, the
#' sitting-member convention) and clipped to `[0, 1]`. Fewer than two earlier elections gives 0.
#' @return data.frame(w, raw, se, k = elections, n = cells).
#' @noRd
fit_contest_base_weight <- function(gap, resid, pair, target_election) {
  use <- gap != 0 & is.finite(gap) & is.finite(resid) & elections_before(pair, target_election)
  g <- gap[use]; r <- resid[use]; p <- pair[use]
  k <- length(unique(p))
  if (k < 2L || sum(g^2) == 0) return(data.frame(w = 0, raw = NA_real_, se = NA_real_, k = k, n = length(g)))
  b <- sum(r * g) / sum(g^2)
  u <- tapply(g * (r - b * g), p, sum)
  se <- sqrt(k / (k - 1) * sum(u^2)) / sum(g^2)
  w <- if (isTRUE(b^2 + se^2 > 0)) b * b^2 / (b^2 + se^2) else 0
  data.frame(w = min(1, max(0, w)), raw = b, se = se, k = k, n = length(g))
}

#' Cross-party seat-composition and statewide-swing context feature names
#' @export
SEAT_CTX_COLS <- c(
  "seat_onp_base", "seat_onp_dev", "state_onp_surge",
  "seat_grn_base", "seat_alp_base", "state_alp_swing", "state_lnp_swing",
  "seat_ind_prev", "seat_lnp_prev", "prop_base_diff"
)

#' Add zero-leakage cross-party seat-composition and statewide-swing features
#'
#' Gives each `(seat, party)` primary row visibility into the seat's baseline
#' One Nation, Greens, and Labor strength, the seat's prior Independent and
#' Coalition primary shares (`seat_ind_prev`, `seat_lnp_prev`), and the
#' election's statewide One Nation surge and major-party swings — computed
#' strictly from `base_pred`, `seat_prev_pcv`, `level_prev`, and `level_pred`
#' without reordering rows.
#'
#' @param dt A `data.table` with `seat`, `party`, `base_pred`, `level_prev`,
#'   and `level_pred` (plus `seat_prev_pcv` and `group_col` when spanning
#'   multiple elections).
#' @param group_col Election-group column name (default `"pair"`), or `NULL`
#'   when `dt` holds a single election.
#' @return `dt`, modified in place (and returned invisibly) with [SEAT_CTX_COLS].
#' @export
add_seat_context_features <- function(dt, group_col = "pair") {
  stopifnot(data.table::is.data.table(dt))
  need <- c("seat", "party", "base_pred", "level_prev", "level_pred")
  miss <- setdiff(need, names(dt))
  if (length(miss)) stop("add_seat_context_features: missing ", paste(miss, collapse = ", "), call. = FALSE)
  grp <- if (!is.null(group_col) && group_col %in% names(dt)) as.character(dt[[group_col]]) else rep("single", nrow(dt))
  sk <- paste(grp, dt$seat, sep = "\r")

  lookup_seat <- function(pty, col_vals) {
    i <- which(dt$party == pty)
    if (!length(i)) return(rep(0, nrow(dt)))
    v <- col_vals[i]
    v[!is.finite(v)] <- 0
    m <- match(sk, sk[i])
    ifelse(is.na(m), 0, v[m])
  }
  lookup_grp <- function(pty, col_vals) {
    i <- which(dt$party == pty)
    if (!length(i)) return(rep(0, nrow(dt)))
    v <- col_vals[i]
    v[!is.finite(v)] <- 0
    m <- match(grp, grp[i])
    ifelse(is.na(m), 0, v[m])
  }

  prev_pcv <- if ("seat_prev_pcv" %in% names(dt)) as.numeric(dt$seat_prev_pcv) else rep(0, nrow(dt))
  onp_base <- lookup_seat("ONP", dt$base_pred)
  onp_pred <- lookup_grp("ONP", dt$level_pred)
  onp_prev <- lookup_grp("ONP", dt$level_prev)
  grn_base <- lookup_seat("GRN", dt$base_pred)
  alp_base <- lookup_seat("ALP", dt$base_pred)
  alp_sw   <- lookup_grp("ALP", dt$level_pred - dt$level_prev)
  lnp_sw   <- lookup_grp("LNP", dt$level_pred - dt$level_prev)
  ind_prev <- lookup_seat("IND", prev_pcv)
  lnp_prev <- lookup_seat("LNP", prev_pcv)
  # Proportional-vs-additive swing gap: in large statewide realignments
  # (e.g. vic2026 ALP -18.7pp, qld2024 ALP collapse, wa2025 ALP retreat),
  # high-prior seats move proportionally more than uniform swing predicts.
  # Zero leakage: uses strictly seat_prev_pcv, level_pred, level_prev, base_pred.
  ok_prop <- is.finite(prev_pcv) & is.finite(dt$level_prev) & dt$level_prev > 1 &
    is.finite(dt$level_pred) & is.finite(dt$base_pred)
  prop_diff <- ifelse(ok_prop, prev_pcv * (dt$level_pred / dt$level_prev) - dt$base_pred, 0)

  dt <- data.table::setalloccol(dt, n = ncol(dt) + 16L)
  data.table::set(dt, j = "seat_onp_base",   value = onp_base)
  data.table::set(dt, j = "seat_onp_dev",    value = onp_base - onp_pred)
  data.table::set(dt, j = "state_onp_surge", value = onp_pred - onp_prev)
  data.table::set(dt, j = "seat_grn_base",   value = grn_base)
  data.table::set(dt, j = "seat_alp_base",   value = alp_base)
  data.table::set(dt, j = "state_alp_swing", value = alp_sw)
  data.table::set(dt, j = "state_lnp_swing", value = lnp_sw)
  data.table::set(dt, j = "seat_ind_prev",   value = ind_prev)
  data.table::set(dt, j = "seat_lnp_prev",   value = lnp_prev)
  data.table::set(dt, j = "prop_base_diff",  value = prop_diff)
  dt
}

#' Fit a weighted L2-regularised Ridge residual model strictly on Coalition (`LNP`) rows
#'
#' Models `actual_share - base_pred` linearly on standardised features with L2
#' penalty `lambda` on slopes (intercept unpenalised). Strictly time-forward
#' across All-32 / AEF-8 when blended (`w = 0.25`) with the primary XGBoost +
#' Simplex-MSE ensemble, cutting LNP RMSE without overfitting noisy tree splits.
#'
#' @param X Numeric feature matrix with column names.
#' @param y Numeric actual share vector.
#' @param base_pred Numeric baseline primary prediction vector.
#' @param party Character party vector (only `party == "LNP"` rows are used).
#' @param weights Optional non-negative sample weights (`NULL` = uniform).
#' @param lambda L2 ridge penalty on standardised feature slopes (default `250`).
#' @return A list (`cols`, `mu`, `sd`, `beta`, `lambda`, `n_train`) suitable for
#'   [predict_primary_lnp_ridge()] and [save_primary_lnp_ridge()].
#' @export
fit_primary_lnp_ridge <- function(X, y, base_pred, party, weights = NULL, lambda = 250.0) {
  X <- as.matrix(X)
  storage.mode(X) <- "double"
  cols <- colnames(X)
  if (is.null(cols) || !length(cols)) stop("fit_primary_lnp_ridge: X must have column names", call. = FALSE)
  keep <- which(party == "LNP" & is.finite(y) & is.finite(base_pred))
  if (length(keep) < 50L) {
    return(list(cols = cols, mu = rep(0, length(cols)), sd = rep(1, length(cols)),
                beta = rep(0, length(cols) + 1L), lambda = as.numeric(lambda),
                n_train = length(keep)))
  }
  Xk <- X[keep, , drop = FALSE]
  yk <- as.numeric(y[keep])
  bk <- as.numeric(base_pred[keep])
  wk <- if (is.null(weights)) rep(1, length(keep)) else pmax(0, as.numeric(weights[keep]))
  wk[!is.finite(wk)] <- 0
  if (sum(wk) <= 0) wk <- rep(1, length(keep))

  p <- ncol(Xk)
  mu <- numeric(p)
  sdv <- numeric(p)
  for (j in seq_len(p)) {
    v <- Xk[, j]
    fin <- is.finite(v)
    m <- if (any(fin)) mean(v[fin]) else 0
    s <- if (sum(fin) > 1L) stats::sd(v[fin]) else 1
    if (!is.finite(s) || s <= 1e-6) s <- 1
    mu[j] <- m
    sdv[j] <- s
    v[!fin] <- m
    Xk[, j] <- (v - m) / s
  }
  sw <- sqrt(wk)
  Xa <- cbind(1, Xk) * sw
  ya <- (yk - bk) * sw
  P <- diag(c(0, rep(as.numeric(lambda), p)))
  beta <- as.numeric(solve(crossprod(Xa) + P, crossprod(Xa, ya)))
  list(cols = cols, mu = mu, sd = sdv, beta = beta,
       lambda = as.numeric(lambda), n_train = length(keep))
}

#' Predict Coalition (`LNP`) primary shares from a fitted LNP Ridge residual model
#'
#' @param obj Model object returned by [fit_primary_lnp_ridge()] or [load_primary_lnp_ridge()].
#' @param X Numeric feature matrix containing `obj$cols`.
#' @param base_pred Numeric baseline primary prediction vector aligned with rows of `X`.
#' @return Non-negative numeric vector of predicted primary shares.
#' @export
predict_primary_lnp_ridge <- function(obj, X, base_pred) {
  X <- as.matrix(X)
  storage.mode(X) <- "double"
  miss <- setdiff(obj$cols, colnames(X))
  if (length(miss)) stop("predict_primary_lnp_ridge: missing columns: ", paste(miss, collapse = ", "), call. = FALSE)
  Z <- X[, obj$cols, drop = FALSE]
  p <- ncol(Z)
  for (j in seq_len(p)) {
    v <- Z[, j]
    v[!is.finite(v)] <- obj$mu[j]
    Z[, j] <- (v - obj$mu[j]) / obj$sd[j]
  }
  pmax(as.numeric(base_pred) + as.numeric(cbind(1, Z) %*% obj$beta), 0)
}

#' Save and load a Coalition (`LNP`) Ridge residual model as JSON
#' @param obj Model object returned by [fit_primary_lnp_ridge()].
#' @param path File path to write/read JSON.
#' @export
save_primary_lnp_ridge <- function(obj, path) {
  dir.create(dirname(path), showWarnings = FALSE, recursive = TRUE)
  jsonlite::write_json(obj, path, auto_unbox = TRUE, digits = 10, pretty = TRUE)
  invisible(path)
}

#' @rdname save_primary_lnp_ridge
#' @export
load_primary_lnp_ridge <- function(path) {
  d <- jsonlite::fromJSON(path, simplifyVector = TRUE)
  list(
    cols = as.character(d$cols),
    mu = as.numeric(d$mu),
    sd = as.numeric(d$sd),
    beta = as.numeric(d$beta),
    lambda = as.numeric(d$lambda),
    n_train = as.integer(d$n_train)
  )
}

#' Within-pair z-scored vintage Census demographic feature names
#' @export
CENSUS_Z_TOP3_COLS <- c("z_yr12", "z_over55", "z_born_aus")

#' @rdname CENSUS_Z_TOP3_COLS
#' @export
CENSUS_Z_ALL_COLS <- c(
  "z_yr12", "z_over55", "z_born_aus",
  "z_indig", "z_under35", "z_lang_other", "z_edu_25plus"
)

#' Add within-pair z-scored vintage Census demographic features
#'
#' Joins strictly pre-election vintage Census demographics from
#' [census_features_path()] (`output/census-features.csv`) onto `dt` and
#' z-scores each feature strictly WITHIN each election pair (`mean = 0, SD = 1`
#' across seats of that election) so cross-year/state drift cannot act as a
#' year/jurisdiction label while trees can interact seat demographics with
#' statewide swings and surges (`z_census x state_onp_surge`).
#'
#' @param dt A `data.table` with `seat` (and `group_col` when spanning multiple
#'   elections).
#' @param group_col Election-group column name (default `"pair"`), or `NULL`
#'   when `dt` holds a single election identified by `target_pair`.
#' @param target_pair Single election label (e.g. `"nsw2027"`) used when
#'   `group_col` is `NULL`.
#' @param mode `"top3"` (`z_yr12`, `z_over55`, `z_born_aus` — shipped winner)
#'   or `"all"` (all 7 vintage Census columns).
#' @param census_path Path to `census-features.csv` (defaults to
#'   [census_features_path()]).
#' @return `dt`, modified in place with the requested `z_*` columns and
#'   returned. Rows whose seat/pair is absent from `census_path` receive
#'   `NA_real_` (routed natively by XGBoost).
#' @export
add_census_z_features <- function(dt,
                                  group_col = "pair",
                                  target_pair = NULL,
                                  mode = c("top3", "all"),
                                  census_path = census_features_path()) {
  stopifnot(data.table::is.data.table(dt))
  mode <- match.arg(mode)
  raw_map <- c(
    z_yr12       = "yr12_pct",
    z_over55     = "over55_pct",
    z_born_aus   = "born_aus_pct",
    z_indig      = "indig_pct",
    z_under35    = "under35_pct",
    z_lang_other = "lang_other_pct",
    z_edu_25plus = "edu_25plus_pct"
  )
  cols <- if (mode == "top3") CENSUS_Z_TOP3_COLS else CENSUS_Z_ALL_COLS
  dt <- data.table::setalloccol(dt, n = ncol(dt) + length(cols) + 8L)
  if (!file.exists(census_path)) {
    for (cc in cols) data.table::set(dt, j = cc, value = rep(NA_real_, nrow(dt)))
    return(dt)
  }

  grp <- if (!is.null(group_col) && group_col %in% names(dt)) {
    as.character(dt[[group_col]])
  } else if (!is.null(target_pair) && nzchar(target_pair)) {
    rep(as.character(target_pair)[1L], nrow(dt))
  } else {
    stop("add_census_z_features: supply group_col or target_pair", call. = FALSE)
  }

  C <- data.table::fread(census_path, showProgress = FALSE)
  C <- C[C$pair %in% unique(grp)]
  if (!nrow(C)) {
    for (cc in cols) data.table::set(dt, j = cc, value = rep(NA_real_, nrow(dt)))
    return(dt)
  }

  C[, .s_norm := normalise_seat(seat)]
  # Deduplicate within (pair, .s_norm) cleanly before computing within-pair z-scores
  C <- C[!duplicated(paste(pair, .s_norm, sep = "\r"))]
  c_key <- paste(C$pair, C$.s_norm, sep = "\r")
  d_key <- paste(grp, normalise_seat(dt$seat), sep = "\r")
  m_idx <- match(d_key, c_key)

  for (cc in cols) {
    rc <- unname(raw_map[[cc]])
    if (!rc %in% names(C)) {
      data.table::set(dt, j = cc, value = rep(NA_real_, nrow(dt)))
      next
    }
    raw_v <- suppressWarnings(as.numeric(C[[rc]]))
    z_v <- stats::ave(raw_v, C$pair, FUN = function(x) {
      mu <- mean(x, na.rm = TRUE)
      sdx <- stats::sd(x, na.rm = TRUE)
      if (!is.finite(sdx) || sdx <= 1e-9) return(rep(NA_real_, length(x)))
      (x - mu) / sdx
    })
    out_v <- ifelse(is.na(m_idx), NA_real_, z_v[m_idx])
    data.table::set(dt, j = cc, value = as.numeric(out_v))
  }
  dt
}
