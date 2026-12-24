# MODEL VARIANT TAG, so an experimental retrain can be A/B'd against the
# shipped models without overwriting them. `AUSPOL_FLOW_MODEL_TAG=w` reads
# `output/xgb-flows-v1-w-loo-<election>.model` -- note the hyphen, which
# .flow_model_tag() adds below. Unset means the SHIPPED tag, "tf2" since
# 2026-10-12 (the time-forward trees, scripts/fit_xgb_flows_tf.R); "none" is
# the untagged leave-one-out-trained family (with AUSPOL_FLOW_TF=0). The
# feature COLUMNS file is shared -- a variant that changed the
# feature set would need its own, and this is asserted rather than assumed
# by the column check `predict()` already performs on the matrix it is given.
# Which as-at flow model applies, or NULL when AUSPOL_FLOW_ASAT is off.
# AUSPOL_FLOW_ASAT=1 prefers output/xgb-flows-v1-asat-<election>.model; when
# the election has none (fewer than AUSPOL_ASAT_MIN_PAIRS earlier elections)
# this returns "__none__" and the override returns NULL, so the pooled flow
# table applies -- the same failure-open path as a missing model today.
.flow_asat_model <- function(target_election) {
  if (!identical(Sys.getenv("AUSPOL_FLOW_ASAT", "1"), "1")) return(NULL)
  f <- out_path(sprintf("xgb-flows-v1%s-asat-%s.model", .flow_model_tag(), target_election))
  if (file.exists(f)) {
    cat(sprintf("XF9  as-at flow model for %s: %s\n", target_election, f))
    return(f)
  }
  # No as-at model. Two reasons, two different right answers:
  #  - an EARLY election (fewer than the minimum earlier elections to train
  #    on): every model on disk has seen it or later -> pooled table, "__none__";
  #  - a FUTURE election (the live forecast, vic2026): the all-data model is
  #    trained entirely on elections before it, which IS as-at -> NULL, so the
  #    caller keeps the final model. Found 2026-09-19: the first version sent
  #    the live Victorian forecast to the pooled table.
  dates <- tryCatch(election_dates(), error = function(e) NULL)
  .pre <- sprintf("xgb-flows-v1%s-asat-", .flow_model_tag())
  asat <- list.files("output", pattern = "[.]model$")
  asat <- asat[startsWith(asat, .pre)]
  asat_el <- sub("[.]model$", "", substring(asat, nchar(.pre) + 1L))
  asat_el <- asat_el[asat_el %in% names(dates)]
  later_exists <- !is.null(dates) && target_election %in% names(dates) && length(asat_el) > 0 &&
    any(dates[asat_el] > dates[[target_election]])
  if (later_exists) {
    cat(sprintf("XF9  no as-at flow model for %s (too few earlier elections) -- pooled flow table applies\n", target_election))
    return("__none__")
  }
  cat(sprintf("XF9  no as-at flow model for %s and no later election on disk: the all-data model is trained only on earlier elections and is used\n", target_election))
  NULL
}
.flow_model_tag <- function() {
  t <- Sys.getenv("AUSPOL_FLOW_MODEL_TAG", "tf2")
  # "none" = the untagged family. An empty value cannot say that on Windows,
  # where setting a variable to "" unsets it and the shipped "tf2" applies.
  if (nzchar(t) && !identical(t, "none")) paste0("-", t) else ""
}

# TIME-FORWARD FLOW RATE FEATURES (AUSPOL_FLOW_TF=1), one definition shared by
# training (scripts/fit_xgb_flows_tf.R) and prediction (below), so the two
# cannot drift apart. The shipped trees train on leave-one-election-out rates
# (every OTHER election, later ones included) and predict from an earlier-only,
# equal-weight mean of row shares: two different features under one name.
#
# `H`: flow-feature rows from elections before the target (columns election,
# event_id, from, surv, to, votes). Votes are weighted 0.5^(age / hl) by years
# before `target_date` (hl <= 0: every election equal). Returns
# list(cond = from|surv|to rate and effective event count,
#      pool = from|to rate over every survivor set, and its effective count).
.flow_rates_tf <- function(H, target_date, hl, dates) {
  age <- as.numeric(target_date - dates[H$election]) / 365.25
  if (anyNA(age)) stop(".flow_rates_tf: no election date for ",
                       paste(unique(H$election[is.na(age)]), collapse = ", "))
  wt <- if (is.finite(hl) && hl > 0) 0.5^(age / hl) else rep(1, nrow(H))
  D <- data.table::data.table(ev = H$event_id, f = H$from, s = H$surv, t = H$to,
                              wv = wt * H$votes, w = wt)
  ev_w <- unique(D[, c("ev", "f", "s", "w")])
  cn <- ev_w[, list(cond_n = sum(get("w")), n_raw = .N), by = c("f", "s")]
  ct <- D[, list(ct = sum(get("wv"))), by = c("f", "s")]
  cond <- D[, list(cv = sum(get("wv"))), by = c("f", "s", "t")]
  cond <- merge(merge(cond, ct, by = c("f", "s")), cn, by = c("f", "s"))
  cond[, "cond_rate" := ifelse(get("ct") > 0, get("cv") / get("ct"), NA_real_)]
  pn <- unique(ev_w[, c("ev", "f", "w")])[, list(pool_n = sum(get("w"))), by = "f"]
  pt <- D[, list(pt = sum(get("wv"))), by = "f"]
  pool <- D[, list(pv = sum(get("wv"))), by = c("f", "t")]
  pool <- merge(merge(pool, pt, by = "f"), pn, by = "f")
  pool[, "pool_rate" := ifelse(get("pt") > 0, get("pv") / get("pt"), NA_real_)]
  data.table::setnames(cond, c("f", "s", "t"), c("from", "surv", "to"))
  data.table::setnames(pool, c("f", "t"), c("from", "to"))
  list(cond = cond[, c("from", "surv", "to", "cond_rate", "cond_n", "n_raw")],
       pool = pool[, c("from", "to", "pool_rate", "pool_n")])
}

#' Build an xgb-flows-v1 conditional flow list for one target election
#'
#' Experimental, gated behind `AUSPOL_XGB_FLOWS` -- see
#' `scripts/fit_xgb_flows_v1.R` and `docs/plans/prereg-xgb-flows-v1-2026-09-10.md`.
#'
#' Predicts a replacement for `build_flow_matrix()`'s `conditional` list,
#' keyed identically (`"FROM|A+B+C"`), so it substitutes directly into an
#' existing `fm` object without touching `distribute_preferences()` or the
#' simulator. Enumerates every (from, survivor-set) key already observed
#' anywhere in the historical corpus (not per-seat -- `distribute_preferences()`
#' shares one conditional list across every seat in a simulation run, so a
#' genuinely per-seat prediction would need a core-engine change; this
#' substitutes a statewide-average version of the seat-level features
#' `fit_xgb_flows_v1.R` used, which is the honest simplification for this
#' first wired version, not a silent one).
#'
#' @param target_election,prev_election,region As elsewhere in this package.
#' @param min_events Only emit a key if the historical corpus has at least
#'   this many events for it (matches `build_flow_matrix()`'s own `min_n`
#'   default) -- below that, return nothing for the key and let the caller's
#'   existing `pooled` fallback handle it, same failure-open behaviour as the
#'   shipped mechanism.
#' @return A named list, same shape as `build_flow_matrix()$conditional`, or
#'   `NULL` if the model files are missing or nothing could be built.
#' @export
xgb_flow_conditional_for <- function(target_election, prev_election, region, min_events = 3L) {
  # Same leave-one-election-out rule as the per-seat version below -- see its
  # comment for why the all-data model is a leaked backtest.
  loo_f   <- out_path(sprintf("xgb-flows-v1%s-loo-%s.model", .flow_model_tag(), target_election))
  model_f <- if (file.exists(loo_f)) loo_f else out_path("xgb-flows-v1-final.model")
  # AS-AT (AUSPOL_FLOW_ASAT=1, shipped 2026-09-18): the leave-one-election-out
  # model still trains on LATER elections; scripts/fit_xgb_flows_asat.R
  # writes one model per election from earlier elections only. The earliest
  # four elections have no as-at model and use the pooled flow table.
  .asat <- .flow_asat_model(target_election)
  if (!is.null(.asat)) model_f <- .asat
  if (is.null(.asat) && !identical(model_f, loo_f))
    cat(sprintf("XF9! %s not found -- falling back to the ALL-DATA model, which SAW %s in training. This arm is LEAKED; run scripts/fit_xgb_flows_loo.R.\n",
                loo_f, target_election))
  cols_f  <- out_path("xgb-flows-v1-final-cols.json")
  if (identical(model_f, "__none__")) return(NULL)
  if (!file.exists(model_f) || !file.exists(cols_f)) {
    cat(sprintf("XF9! %s / %s missing -- run scripts/fit_xgb_flows_v1.R; AUSPOL_XGB_FLOWS ignored\n", model_f, cols_f))
    return(NULL)
  }
  feat_f <- out_path("xgb-flows-v1-features.csv")
  if (!file.exists(feat_f)) {
    cat(sprintf("XF9! %s missing -- run scripts/fit_xgb_flows_v1.R; AUSPOL_XGB_FLOWS ignored\n", feat_f))
    return(NULL)
  }
  model <- xgboost::xgb.load(model_f)
  feat_cols <- jsonlite::fromJSON(readLines(cols_f))
  TR <- data.table::fread(feat_f, showProgress = FALSE)
  # LEAVE THE TARGET ELECTION OUT of the historical rate/n computation, same
  # discipline as the training script's own leave-one-election-out CV.
  hist <- TR[elections_before(TR$election, target_election)]   # time-forward inputs

  CLASSES <- c("ALP","GRN","IND","LNP","NAT","ONP","OTH","OTH_RIGHT")
  # Event-count-weighted mean of the observed share across every historical
  # occurrence of this (from,surv,to) key EXCLUDING the target election
  # (`hist` already filters that out). Not a fresh vote-weighted recompute --
  # an acceptable proxy for this first wired version, noted honestly rather
  # than presented as exact.
  key_rates <- hist[, list(rate = stats::weighted.mean(get("y"), w = pmax(1, get("cond_n"))),
                            n = data.table::uniqueN(paste(get("election"), get("seat"), get("round")))),
                     by = c("from","surv","to")]
  key_n <- hist[, list(n_cell = data.table::uniqueN(paste(get("election"), get("seat"), get("round")))),
                by = c("from","surv")]
  key_rates <- merge(key_rates, key_n, by = c("from","surv"), all.x = TRUE)
  key_rates <- key_rates[key_rates$n_cell >= min_events]
  if (!nrow(key_rates)) {
    cat("XF9! no historical cell clears min_events -- AUSPOL_XGB_FLOWS produced nothing, fallback pooled unaffected\n")
    return(NULL)
  }

  # Statewide-average primary shares for the TARGET election, as a
  # (deliberately not per-seat) proxy for to_primary/from_primary.
  cf <- out_path("candidacies.csv")
  state_share <- stats::setNames(rep(0, length(CLASSES)), CLASSES)
  if (file.exists(cf)) {
    C <- data.table::fread(cf, showProgress = FALSE)
    Ct <- C[C$election == target_election]
    if (nrow(Ct)) {
      tot <- sum(Ct$pcv[Ct$party %in% CLASSES], na.rm = TRUE)
      st <- Ct[, list(v = sum(pcv, na.rm = TRUE)), by = party]
      for (i in seq_len(nrow(st))) if (st$party[i] %in% CLASSES) state_share[[st$party[i]]] <- 100 * st$v[i] / tot
    }
  }
  region_levels <- c("fed","nsw","nt","qld","sa","vic","wa")   # nt 2026-10-13: a model trained with region_nt and a predictor without it skips silently

  out <- list()
  for (k in seq_len(nrow(key_rates))) {
    from <- key_rates$from[k]; surv_str <- key_rates$surv[k]
    surv <- strsplit(surv_str, "+", fixed = TRUE)[[1]]
    if (length(surv) < 2L) next
    rows <- data.table::data.table(to = surv)
    rows[, `:=`(cond_rate = key_rates$rate[k], cond_n = key_rates$n_cell[k],
                pool_rate = key_rates$rate[k], pool_n = key_rates$n_cell[k],
                n_survivors = length(surv), dest_same = 0L, dest_same_mp = 0L)]
    rows[, to_primary := vapply(to, function(p) if (p %in% names(state_share)) state_share[[p]] else 0, numeric(1))]
    rows[, from_primary := if (from %in% names(state_share)) state_share[[from]] else 0]
    # lead_primary: the seat's leading first-preference share. THIS function
    # only has statewide shares, so it gets the statewide maximum -- the same
    # compromise `to_primary`/`from_primary` already make here, and the reason
    # this function is not the live path (see the per-seat version below).
    # NA, never 0, when no shares were loaded: a filler becomes a label to a
    # tree, which is the state-deviation defect recorded in CLAUDE.md.
    rows[, lead_primary := if (any(state_share > 0)) max(state_share) else NA_real_]
    for (cl in CLASSES) rows[[paste0("surv_", cl)]] <- as.integer(cl %in% surv)
    for (cl in CLASSES) rows[[paste0("from_", cl)]] <- as.integer(from == cl)
    for (cl in CLASSES) rows[[paste0("to_", cl)]]   <- as.integer(rows$to == cl)
    for (r in region_levels) rows[[paste0("region_", r)]] <- as.integer(region == r)
    miss <- setdiff(feat_cols, names(rows))
    if (length(miss)) next
    X <- as.matrix(rows[, ..feat_cols])
    pred <- pmax(0, predict(model, X))
    if (sum(pred) <= 0) next
    share <- 100 * pred / sum(pred)
    out[[paste0(from, "|", surv_str)]] <- stats::setNames(share, surv)
  }
  cat(sprintf("XF9  xgb flows conditional built for %s: %d key(s) (min_events=%d)\n",
              target_election, length(out), min_events))
  if (!length(out)) return(NULL)
  out
}

#' Build a PER-SEAT xgb-flows-v1 conditional override list
#'
#' The real per-seat version of [xgb_flow_conditional_for()] -- built after
#' review found the statewide-average version could never be a fair test of
#' a model whose own training used each seat's OWN primary shares as a
#' feature. Returns one conditional dict per seat, keyed to
#' `simulate_seat_contests()`'s new `conditional_override` parameter
#' (`R/seat_sim.R`), which consults each seat's own dict before falling back
#' to the shared `matrix$conditional` table -- see that parameter's own
#' docs for exactly where in the simulation this is consulted.
#'
#' @param shares Seats x parties numeric matrix -- the SAME shares matrix
#'   passed to `simulate_seat_contests()`, so each seat's own actual primary
#'   shares become the `to_primary`/`from_primary` features, not a
#'   statewide average.
#' @inheritParams xgb_flow_conditional_for
#' @return A list, one entry per `rownames(shares)`, each `NULL` or a named
#'   list of named numeric vectors in `build_flow_matrix()$conditional`'s
#'   own shape -- pass directly as `simulate_seat_contests(...,
#'   conditional_override = this)`.
#' @export
xgb_flow_conditional_override_for <- function(shares, target_election, prev_election, region, min_events = 3L) {
  # THE MODEL MUST NOT HAVE SEEN THIS ELECTION. `xgb-flows-v1-final.model` is
  # trained on every election including the target -- fit_xgb_flows_v1.R's CV
  # number is leave-one-election-out but the artifact it saves is not, and
  # until 2026-09-11 this function loaded that artifact. Holding the target out
  # of the rate FEATURES below does not undo weights fitted on its own labels.
  # scripts/fit_xgb_flows_loo.R writes one model per held-out election; prefer
  # it, and say loudly when falling back, because a silent fallback is a
  # leaked backtest that reads as a good result.
  loo_f   <- out_path(sprintf("xgb-flows-v1%s-loo-%s.model", .flow_model_tag(), target_election))
  tag_cols_f <- out_path(sprintf("xgb-flows-v1%s-cols.json", .flow_model_tag()))
  cols_f  <- if (nzchar(.flow_model_tag()) && file.exists(tag_cols_f)) tag_cols_f else out_path("xgb-flows-v1-final-cols.json")
  feat_f  <- out_path("xgb-flows-v1-features.csv")
  model_f <- if (file.exists(loo_f)) loo_f else out_path("xgb-flows-v1-final.model")
  .asat <- .flow_asat_model(target_election)
  if (!is.null(.asat)) {
    model_f <- .asat
  } else if (identical(model_f, loo_f)) {
    cat(sprintf("XF9  leave-one-election-out flow model for %s: %s\n", target_election, loo_f))
  } else {
    # NOT EVERY MISSING LOO MODEL IS A LEAK. An election with no transfer file
    # of its own -- wa2001 is the standing example, excluded upstream -- never
    # enters the training corpus, so the all-data model has not seen it and no
    # per-election model was ever written for it. Crying "LEAKED" there trains
    # the reader to ignore the warning in the case that IS one, so check the
    # corpus before choosing which thing to say.
    in_corpus <- tryCatch({
      if (!file.exists(feat_f)) NA
      else target_election %in% unique(data.table::fread(feat_f, select = "election",
                                                          showProgress = FALSE)$election)
    }, error = function(e) NA)
    if (isTRUE(in_corpus)) {
      cat(sprintf("XF9! %s not found and %s IS in the training corpus -- falling back to the ALL-DATA model, which SAW it. This arm is LEAKED; run scripts/fit_xgb_flows_loo.R before quoting any number from it.\n",
                  loo_f, target_election))
    } else {
      cat(sprintf("XF9  %s is not in the flow training corpus (no transfer file of its own), so no held-out model exists and the all-data model has not seen it -- using it is correct here, not leakage.\n",
                  target_election))
    }
  }
  if (identical(model_f, "__none__")) return(NULL)
  # AUSPOL_FLOW_TF=1 FEEDS FEATURES ONLY THE TAGGED TREES WERE TRAINED ON. A
  # mistyped or missing tag would otherwise fall through to the untagged
  # all-data model above (which saw the target) while every log line still
  # reads as the arm (review 2026-10-12).
  if (identical(Sys.getenv("AUSPOL_FLOW_TF", "1"), "1") &&
      !startsWith(basename(model_f), sprintf("xgb-flows-v1%s-asat-", .flow_model_tag())))
    stop(sprintf("AUSPOL_FLOW_TF=1 with tag '%s' resolved to %s, not a tagged as-at model for %s. Run scripts/fit_xgb_flows_tf.R <tag> <half-life>.",
                 sub("^-", "", .flow_model_tag()), basename(model_f), target_election), call. = FALSE)
  if (!file.exists(model_f) || !file.exists(cols_f) || !file.exists(feat_f)) {
    cat(sprintf("XF9! model/cols/features file missing -- run scripts/fit_xgb_flows_v1.R; AUSPOL_XGB_FLOWS per-seat override skipped\n"))
    return(NULL)
  }
  model <- xgboost::xgb.load(model_f)
  feat_cols <- jsonlite::fromJSON(readLines(cols_f))
  TR <- data.table::fread(feat_f, showProgress = FALSE)
  hist <- TR[elections_before(TR$election, target_election)]   # time-forward inputs

  CLASSES <- c("ALP","GRN","IND","LNP","NAT","ONP","OTH","OTH_RIGHT")
  # RECENCY (AUSPOL_FLOW_RATE_HL, years; shipped "2" since 2026-10-12; "0" =
  # every earlier election weighted equally, the earlier behaviour). Flows trend: One Nation -> Liberal ran
  # ~50% in 2004-2016 and 69-75% in every election since 2024. Time-forward
  # screen (scripts/screen_flow_recency.py): vote-weighted error 5.60 points
  # equal-weighted, 4.96 at a 1.5-2 year half-life, over 4,409 election-cells.
  .hl <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_FLOW_RATE_HL", "2")))
  .wt <- pmax(1, hist$cond_n)
  if (is.finite(.hl) && .hl > 0) {
    .d <- election_dates()
    .age <- as.numeric(.d[[target_election]] - .d[hist$election]) / 365.25
    if (anyNA(.age)) stop("AUSPOL_FLOW_RATE_HL: no election date for ",
                          paste(unique(hist$election[is.na(.age)]), collapse = ", "))
    .wt <- .wt * 0.5^(.age / .hl)
    cat(sprintf("XF9  flow rates recency-weighted, half-life %.2f years (%d history rows, %d elections)\n",
                .hl, nrow(hist), data.table::uniqueN(hist$election)))
  }
  hist[, rate_w := .wt]
  key_rates <- hist[, list(rate = stats::weighted.mean(get("y"), w = get("rate_w")),
                            n = data.table::uniqueN(paste(get("election"), get("seat"), get("round")))),
                     by = c("from","surv","to")]
  key_n <- hist[, list(n_cell = data.table::uniqueN(paste(get("election"), get("seat"), get("round")))),
                by = c("from","surv")]
  key_rates <- merge(key_rates, key_n, by = c("from","surv"), all.x = TRUE)
  key_rates <- key_rates[key_rates$n_cell >= min_events]
  key_rates <- key_rates[lengths(strsplit(key_rates$surv, "+", fixed = TRUE)) >= 2L]
  if (!nrow(key_rates)) {
    cat("XF9! no historical cell clears min_events -- AUSPOL_XGB_FLOWS per-seat override produced nothing\n")
    return(NULL)
  }
  # TIME-FORWARD FEATURES (AUSPOL_FLOW_TF=1): the rate columns the trees see
  # come from .flow_rates_tf(), the definition scripts/fit_xgb_flows_tf.R
  # trained on. Needs a model trained that way (AUSPOL_FLOW_MODEL_TAG naming
  # it); the shipped trees learned the leave-one-election-out feature.
  .tf <- identical(Sys.getenv("AUSPOL_FLOW_TF", "1"), "1")
  if (.tf) {
    if (!nzchar(.flow_model_tag()))
      stop("AUSPOL_FLOW_TF=1 needs AUSPOL_FLOW_MODEL_TAG naming models trained by scripts/fit_xgb_flows_tf.R; ",
           "the shipped trees were trained on a different rate feature", call. = FALSE)
    .d_tf <- election_dates()
    .rt <- .flow_rates_tf(hist, .d_tf[[target_election]], .hl, .d_tf)
    key_rates <- merge(key_rates, .rt$cond[, c("from", "surv", "to", "cond_rate", "cond_n")],
                       by = c("from", "surv", "to"), all.x = TRUE)
    key_rates <- merge(key_rates, .rt$pool, by = c("from", "to"), all.x = TRUE)
    for (cc in c("cond_rate", "cond_n", "pool_rate", "pool_n"))
      data.table::set(key_rates, which(is.na(key_rates[[cc]])), cc, 0)
    cat(sprintf("XF9  time-forward flow features (AUSPOL_FLOW_TF=1, half-life %s): %d keys, model %s\n",
                if (is.finite(.hl) && .hl > 0) sprintf("%.2f y", .hl) else "none", nrow(key_rates), basename(model_f)))
  } else {
    key_rates[, `:=`(cond_rate = rate, cond_n = n_cell, pool_rate = rate, pool_n = n_cell)]
  }
  region_levels <- c("fed","nsw","nt","qld","sa","vic","wa")   # nt 2026-10-13: a model trained with region_nt and a predictor without it skips silently

  seats <- rownames(shares)
  if (is.null(seats)) { cat("XF9! shares has no rownames -- cannot build per-seat override\n"); return(NULL) }

  # THE PERSONAL-VOTE FEATURES, ACTUALLY POPULATED. Until 2026-09-11 both were
  # hardcoded to 0 for every inference row while the model was TRAINED on real
  # values (scripts/fit_xgb_flows_v1.R section 5) -- so the two features the
  # pre-registration named as the reason Kiama should work were dead at the
  # only point they mattered. Not leakage: nominations close before polling
  # day, so who is re-standing where is knowable in advance, and the training
  # script derives them the same way from the same pair.
  ret_key <- character(0); ret_same <- integer(0); ret_same_mp <- integer(0)
  ret <- tryCatch(candidate_returns(prev_election, target_election),
                  error = function(e) { cat(sprintf("XF9! candidate_returns(%s, %s) failed: %s -- dest_same/dest_same_mp stay 0\n", prev_election, target_election, conditionMessage(e))); NULL })
  if (!is.null(ret) && nrow(ret)) {
    ret <- data.table::as.data.table(ret)
    ret_key     <- paste(normalise_seat(ret$seat), ret$party)
    ret_same    <- ifelse(is.na(ret$same), 0L, as.integer(ret$same))
    ret_same_mp <- ifelse(is.na(ret$same_mp), 0L, as.integer(ret$same_mp))
    # STOP, do not silently keep the first. R/xgb_primary_override.R treats a
    # duplicate (seat, party) key as a hard error, for a documented reason --
    # this repo has precedent of an arbitrary duplicate being picked and
    # corrupting a result. This function's own comment cites that file as the
    # pattern it follows and then did the weaker, silent thing. Found by the
    # review gate 2026-09-11.
    dup <- duplicated(ret_key)
    if (any(dup)) {
      stop(sprintf("xgb_flow_conditional_override_for(): candidate_returns(%s, %s) returned %d duplicate (seat, party) key(s) -- e.g. %s. Keeping whichever sorted first would decide dest_same/dest_same_mp arbitrarily.",
                   prev_election, target_election, sum(dup),
                   paste(utils::head(unique(ret_key[dup]), 3), collapse = "; ")))
    }
  }
  seat_norm <- normalise_seat(seats)

  # ONE BATCH, every (seat x key x destination) row, ONE predict() call --
  # not a per-seat model reload/loop, which would be needlessly slow for
  # 50-150 seats x ~100+ keys.
  rows_list <- vector("list", length(seats))
  for (si in seq_along(seats)) {
    sh <- shares[si, ]
    R <- key_rates[, list(from, surv, to, cond_rate, cond_n, pool_rate, pool_n)]
    R[, seat_i := si]
    R[, n_survivors := lengths(strsplit(surv, "+", fixed = TRUE))]
    # match() on a pre-built key vector, NOT merge()-then-positional-assign:
    # data.table::merge() sorts by default, so a positional re-assignment after
    # it splices features onto the wrong rows. Same fix as the six in
    # R/xgb_primary_override.R.
    if (length(ret_key)) {
      ri <- match(paste(seat_norm[si], R$to), ret_key)
      R[, `:=`(dest_same    = ifelse(is.na(ri), 0L, ret_same[ri]),
               dest_same_mp = ifelse(is.na(ri), 0L, ret_same_mp[ri]))]
    } else {
      R[, `:=`(dest_same = 0L, dest_same_mp = 0L)]
    }
    R[, to_primary := vapply(to, function(p) if (p %in% names(sh)) unname(sh[[p]]) else 0, numeric(1))]
    R[, from_primary := vapply(from, function(p) if (p %in% names(sh)) unname(sh[[p]]) else 0, numeric(1))]
    # lead_primary: the seat's leading first-preference share, from the SAME
    # `shares` row that supplies to_primary/from_primary, so it carries their
    # units. Training reads the seat's ACTUAL leading share and this reads the
    # simulation's predicted one -- the identical substitution to_primary and
    # from_primary already make, not an extra approximation.
    # docs/plans/prereg-flow-fragmentation-2026-09-15.md
    R[, lead_primary := if (any(is.finite(sh))) max(sh, na.rm = TRUE) else NA_real_]
    rows_list[[si]] <- R
  }
  ALLR <- data.table::rbindlist(rows_list)
  # COVERAGE, not presence. A feature that is present, correctly typed and 0%
  # populated is exactly the failure this replaced, and it passed every other
  # check for a day. Print the rate so a silent reversion is visible.
  cat(sprintf("XF9  dest_same populated on %d of %d rows (%.1f%%), dest_same_mp on %d (%.1f%%)\n",
              sum(ALLR$dest_same == 1L), nrow(ALLR), 100 * mean(ALLR$dest_same == 1L),
              sum(ALLR$dest_same_mp == 1L), 100 * mean(ALLR$dest_same_mp == 1L)))
  cat(sprintf("XF9  lead_primary populated on %d of %d rows (%.1f%%), median %.1f\n",
              sum(is.finite(ALLR$lead_primary)), nrow(ALLR),
              100 * mean(is.finite(ALLR$lead_primary)),
              stats::median(ALLR$lead_primary, na.rm = TRUE)))
  if (length(ret_key) && !any(ALLR$dest_same == 1L)) {
    cat(sprintf("XF9! dest_same is 0 on every row although candidate_returns() gave %d keys -- the seat/party join found nothing; check seat naming between shares rownames and output/candidacies.csv\n", length(ret_key)))
  }
  for (cl in CLASSES) ALLR[[paste0("surv_", cl)]] <- as.integer(mapply(function(s) cl %in% strsplit(s, "+", fixed = TRUE)[[1]], ALLR$surv))
  for (cl in CLASSES) ALLR[[paste0("from_", cl)]] <- as.integer(ALLR$from == cl)
  for (cl in CLASSES) ALLR[[paste0("to_",   cl)]] <- as.integer(ALLR$to   == cl)
  for (r in region_levels) ALLR[[paste0("region_", r)]] <- as.integer(region == r)
  if (any(COMPASS_FLOW_COLS %in% feat_cols) || identical(Sys.getenv("AUSPOL_FLOW_COMPASS", "0"), "1")) {
    ALLR[, `:=`(election = target_election, seat = seats[seat_i])]
    ALLR <- compass_flow_features(ALLR)
    cat(sprintf("XF9  compass_dist populated on %d of %d rows (%.1f%%), compass_rel_prox on %.1f%%\n",
                sum(is.finite(ALLR$compass_dist)), nrow(ALLR),
                100 * mean(is.finite(ALLR$compass_dist)),
                100 * mean(is.finite(ALLR$compass_rel_prox))))
  }
  miss <- setdiff(feat_cols, names(ALLR))
  if (length(miss)) {
    cat(sprintf("XF9! feature mismatch, missing: %s -- per-seat override skipped\n", paste(miss, collapse=",")))
    return(NULL)
  }
  X <- as.matrix(ALLR[, ..feat_cols])
  pred <- pmax(0, predict(model, X))
  # Event-Simplex CE flow blend (AUSPOL_FLOW_SIMPLEX_W > 0):
  # loads the matching as-at simplex ensemble saved by fit_xgb_flows_tf.R.
  .fsw <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_FLOW_SIMPLEX_W", "0.35")))
  if (is.finite(.fsw) && .fsw > 0) {
    .fs_pref <- out_path(sprintf("xgb-flows-v1%s-simplex-asat-%s", .flow_model_tag(), target_election))
    if (file.exists(paste0(.fs_pref, ".json"))) {
      .fs_obj <- load_flow_simplex_xgb(.fs_pref)
      .ev_id <- paste(ALLR$seat_i, ALLR$from, ALLR$surv, sep = "|")
      .eb_p <- compute_eb_flow_prior(ALLR$cond_rate, ALLR$cond_n, ALLR$pool_rate, ALLR$pool_n, ALLR$n_survivors, .ev_id)
      # Renormalise standard xgb prediction per event before blending with simplex prediction
      .gid <- as.integer(factor(.ev_id))
      .ps <- rowsum(pred, .gid, reorder = TRUE)[, 1L]
      .p_norm <- ifelse(.ps[.gid] > 0, pred / .ps[.gid], .eb_p)
      .sm_prior <- .eb_p
      .X_sm <- X
      .fs_plw <- if (!is.null(.fs_obj$pl_prior_w) && is.finite(.fs_obj$pl_prior_w)) .fs_obj$pl_prior_w else 0.0
      if (.fs_plw > 0 || "pl_prior" %in% .fs_obj$feat_cols) {
        .pl_sm <- compute_pl_flow_prior(ALLR, .eb_p, .ev_id, target_election = target_election, setting = "e1")
        if (.fs_plw > 0) .sm_prior <- (1 - .fs_plw) * .eb_p + .fs_plw * .pl_sm
        if ("pl_prior" %in% .fs_obj$feat_cols) .X_sm <- cbind(.X_sm, pl_prior = .pl_sm)
      }
      .sm_p <- predict_flow_simplex_xgb(.fs_obj, .X_sm, .sm_prior, .ev_id)
      pred <- (1 - .fsw) * .p_norm + .fsw * .sm_p
      cat(sprintf("XF9s  Event-Simplex CE flow blend ON for %s (w=%.2f, pl_prior_w=%.2f, %d member(s))\n",
                  target_election, .fsw, .fs_plw, length(.fs_obj$models)))
    } else {
      cat(sprintf("XF9s! AUSPOL_FLOW_SIMPLEX_W=%.2f but %s.json missing -- run scripts/fit_xgb_flows_tf.R; using standard flow xgb only\n",
                  .fsw, .fs_pref))
    }
  }
  # Plackett-Luce e1 ranking-model blend (AUSPOL_FLOW_PL_W > 0):
  # strictly time-forward 3-group Plackett-Luce mixture fitted on prior House exclusions +
  # prior Senate four-order ballots (setting e1). Wins 12/12 modern elections (2018-2026),
  # 9/12 Final-2, 2/2 NSW OPV, 9/11 ONP-involved, and cuts sa2026 Final-2 RMSE by -1.33pp.
  .pl_w <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_FLOW_PL_W", "0.10")))
  if (is.finite(.pl_w) && .pl_w > 0 && .pl_w <= 1) {
    .pl_cfg <- c(.FR_SHIPPED, .FR_SETS[["e1"]], list(name = "e1"))
    .pl_fit <- tryCatch(flow_ranking_for(target_election, cfg = .pl_cfg), error = function(e) NULL)
    if (!is.null(.pl_fit) && .pl_fit$n_events > 0L) {
      .ev_id_pl <- paste(ALLR$seat_i, ALLR$from, ALLR$surv, sep = "|")
      .gid_pl <- as.integer(factor(.ev_id_pl))
      .ps_pl <- rowsum(pred, .gid_pl, reorder = TRUE)[, 1L]
      .p_norm_pl <- ifelse(.ps_pl[.gid_pl] > 0, pred / .ps_pl[.gid_pl], 1 / pmax(ALLR$n_survivors, 2))
      # Cache PL prediction per unique (from, surv) key so we evaluate once per key, not per seat
      .uniq_ks <- unique(ALLR[, list(from = get("from"), surv = get("surv"))])
      .pl_map <- new.env(hash = TRUE, parent = emptyenv())
      for (.ki in seq_len(nrow(.uniq_ks))) {
        .fr <- as.character(.uniq_ks$from[.ki])
        .sv <- strsplit(as.character(.uniq_ks$surv[.ki]), "+", fixed = TRUE)[[1L]]
        if (.fr_class(.fr) %in% .FR_CLASSES && all(.fr_class(.sv) %in% .FR_CLASSES) && length(.sv) >= 2L) {
          .pp <- tryCatch(flow_ranking_predict(.pl_fit, .fr, .sv), error = function(e) NULL)
          if (!is.null(.pp) && all(is.finite(.pp))) .pl_map[[paste0(.fr, "|", .uniq_ks$surv[.ki])]] <- .pp
        }
      }
      .k_row <- paste0(ALLR$from, "|", ALLR$surv)
      .pl_vec <- vapply(seq_len(nrow(ALLR)), function(i) {
        .pp <- .pl_map[[.k_row[i]]]
        if (is.null(.pp)) return(NA_real_)
        .v <- .pp[[as.character(ALLR$to[i])]]
        if (is.null(.v) || !is.finite(.v)) NA_real_ else as.numeric(.v)
      }, numeric(1L))
      .ok_pl <- is.finite(.pl_vec)
      if (any(.ok_pl)) {
        pred[.ok_pl] <- (1 - .pl_w) * .p_norm_pl[.ok_pl] + .pl_w * .pl_vec[.ok_pl]
        cat(sprintf("XF9p  Plackett-Luce e1 flow blend ON for %s (w=%.2f, %.1f%% of rows)\n",
                    target_election, .pl_w, 100 * mean(.ok_pl)))
      }
    }
  }
  data.table::set(ALLR, j = "pred", value = pred)

  # ONE NATION KEYS FROM THE HISTORY RATE (AUSPOL_ONP_FLOW_KEYS, default "0" =
  # unchanged). The trees have 6-14 training rows per One Nation key and lean
  # toward One Nation against both the cards and the measured splits (vic2026:
  # Labor between Liberal and One Nation 55% to Liberal, measured 63-72%).
  # "cond": every key whose survivors include ONP takes cond_rate, the
  # time-forward recency-weighted rate the trees are built on; "cond2": only
  # two-survivor keys with ONP. A key whose rates sum to 0 keeps the trees.
  # docs/plans/prereg-onp-flow-keys-2026-11-24.md
  .onp_mode <- Sys.getenv("AUSPOL_ONP_FLOW_KEYS", "0")
  if (!.onp_mode %in% c("0", "cond", "cond2"))
    stop("AUSPOL_ONP_FLOW_KEYS must be 0, cond or cond2, not '", .onp_mode, "'", call. = FALSE)
  if (!identical(.onp_mode, "0")) {
    .has_onp <- vapply(strsplit(ALLR$surv, "+", fixed = TRUE), function(s) "ONP" %in% s, logical(1))
    .hit <- .has_onp & (identical(.onp_mode, "cond") | ALLR$n_survivors == 2L)
    .grp <- paste(ALLR$seat_i, ALLR$from, ALLR$surv)
    .ok <- .hit & stats::ave(ALLR$cond_rate * .hit, .grp, FUN = sum) > 0
    ALLR[.ok, pred := cond_rate]
    cat(sprintf("ONK1 %s: One Nation flow keys from the history rate (%s): %d of %d rows over %d keys replaced; %d key-seat cells kept the trees (no history rate)\n",
                target_election, .onp_mode, sum(.ok), nrow(ALLR), data.table::uniqueN(paste(ALLR$from[.ok], ALLR$surv[.ok])),
                data.table::uniqueN(.grp[.hit & !.ok])))
  }

  out <- vector("list", length(seats)); names(out) <- seats
  for (si in seq_along(seats)) {
    seat_rows <- ALLR[ALLR$seat_i == si]
    if (!nrow(seat_rows)) next
    seat_out <- list()
    for (ky in unique(paste0(seat_rows$from, "|", seat_rows$surv))) {
      sub <- seat_rows[paste0(seat_rows$from, "|", seat_rows$surv) == ky]
      if (sum(sub$pred) <= 0) next
      seat_out[[ky]] <- stats::setNames(100 * sub$pred / sum(sub$pred), sub$to)
    }
    if (length(seat_out)) out[[si]] <- seat_out
  }
  n_built <- sum(!vapply(out, is.null, logical(1)))
  cat(sprintf("XF9  per-seat xgb flows override built for %s: %d of %d seats, %d key(s) each (min_events=%d)\n",
              target_election, n_built, length(seats), nrow(key_rates), min_events))
  if (n_built == 0L) return(NULL)
  # ONE NATION PAIRWISE CALIBRATION (AUSPOL_ONP_FLOW_CAL, shipped "1" at k = 20 on 27 Nov 2026; "0" = no-op), R/onp_flow_cal.R.
  out <- onp_flow_cal(out, hist, target_election)

  # PER-CELL FLOW UNCERTAINTY, opt-in via AUSPOL_FLOW_CELL_SD. Attached as an
  # attribute so a caller that does not know about it is unaffected; unset
  # leaves this function byte-identical to before.
  #
  # The simulator has always applied one flow rate in every draw, so a wrong
  # rate is wrong in all 20,000 of them. `flow_sd` exists to fix that but is a
  # single global number, and a blanket flow_sd=15 measured WORSE on federal
  # (log loss 0.2543 -> 0.2607): it charges a rate backed by 43 events the
  # same uncertainty as one backed by 1. scripts/fit_flow_drift.R fits that
  # uncertainty instead -- over 3,711 repeat sightings of the same cell, drift
  # runs 2.7 to 17.5 points depending on sample size, survivor count and
  # staleness.
  if (identical(Sys.getenv("AUSPOL_FLOW_CELL_SD", "0"), "1")) {
    dm_f <- out_path("flow-drift-v1.model"); dc_f <- out_path("flow-drift-v1-cols.json")
    if (!file.exists(dm_f) || !file.exists(dc_f)) {
      stop("AUSPOL_FLOW_CELL_SD=1 but output/flow-drift-v1.model is missing. ",
           "Run scripts/fit_flow_drift.R first. Refusing rather than returning ",
           "an override with no sd attached: the caller cannot tell that apart ",
           "from the flag being off, so the run would score as a per-cell-sd ",
           "arm while being byte-identical to the baseline.", call. = FALSE)
    }
    dmod <- xgboost::xgb.load(dm_f)
    dcols <- jsonlite::fromJSON(readLines(dc_f))
    t_year <- as.integer(sub("^[a-z]+", "", target_election))
    hist2 <- data.table::copy(hist)
    hist2[, "el_year" := as.integer(sub("^[a-z]+", "", get("election")))]
    last_seen <- hist2[, list(prev_year = max(get("el_year")),
                              prev_n = data.table::uniqueN(paste(get("election"), get("seat"), get("round")))),
                       by = c("from", "surv", "to")]
    KR <- merge(data.table::copy(key_rates), last_seen, by = c("from", "surv", "to"), all.x = TRUE)
    KR[, "gap" := pmax(1L, t_year - get("prev_year"))]
    KR[is.na(get("prev_n")), "prev_n" := 1L]
    KR[, "n_surv" := lengths(strsplit(get("surv"), "+", fixed = TRUE))]
    for (cl in CLASSES) KR[[paste0("f_", cl)]] <- as.integer(KR$from == cl)
    for (cl in CLASSES) KR[[paste0("t_", cl)]] <- as.integer(KR$to == cl)
    for (r in region_levels) KR[[paste0("r_", r)]] <- as.integer(region == r)
    miss <- setdiff(dcols, names(KR))
    if (length(miss)) {
      stop("AUSPOL_FLOW_CELL_SD=1 but the drift model expects ",
           paste(miss, collapse = ", "), ", which this override cannot build. ",
           "The drift model's feature set and this function have drifted apart; ",
           "refit with scripts/fit_flow_drift.R. Refusing rather than silently ",
           "running the baseline under a per-cell-sd arm name.", call. = FALSE)
    }
    # MEAN ABSOLUTE DEVIATION IS NOT A STANDARD DEVIATION: the drift model's
    # target is |drift|, and sd = MAD * sqrt(pi/2) for a normal variate.
    # Feeding the raw prediction in would understate the spread by 20%.
    dpred <- pmax(0, stats::predict(dmod, as.matrix(KR[, ..dcols])))
    KR[, "sd_pts" := 100 * dpred * sqrt(pi / 2)]
    # One sd per transfer ROUND: the simulator perturbs a whole round's split
    # at once, so a key's destinations share a single value.
    key_sd <- KR[, list(sd_pts = mean(get("sd_pts"))), by = c("from", "surv")]
    sd_lut <- stats::setNames(key_sd$sd_pts, paste0(key_sd$from, "|", key_sd$surv))
    sd_out <- lapply(out, function(so) {
      if (is.null(so)) return(NULL)
      v <- sd_lut[names(so)]; v[is.na(v)] <- 0
      stats::setNames(as.list(unname(v)), names(so))
    })
    attr(out, "sd") <- sd_out
    cat(sprintf("XF9s per-cell flow sd attached: %d keys, %.1f to %.1f points (median %.1f)
",
                length(sd_lut), min(sd_lut), max(sd_lut), stats::median(sd_lut)))
  }
  out
}
