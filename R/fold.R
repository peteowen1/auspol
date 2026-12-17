# Parties folded into "Others" ------------------------------------------
#
# Not every poll reports every party separately. When a pollster does not name
# One Nation, its supporters do not vanish — they land in the "Others" line.
# The tell is arithmetic: the reported first preferences still sum to about
# 100, so the missing party must be inside one of the reported categories.
#
# Measured federally, within the SAME firm (so this is not a house effect):
#
#   firm       mean OTH when ONP reported   when not
#   Essential                        8.5       17.6
#   Redbridge                        9.9       18.1
#   Freshwater                       9.1       15.8
#   Morgan                          12.4       17.9
#
# Left uncorrected this inflates the Others trend, and Others carries a
# preference flow into two-party-preferred, so it moves the headline number.
# It matters more in the states: only 18 of 53 Victorian polls in the 2026
# cycle name One Nation at all.
#
# The correction follows the anchor model: impute the missing party's share
# from its own fitted trend and subtract it from Others. The imputed value is
# NOT written back as an observation of that party — it carries no new
# information about it, and feeding a trend its own output would be circular.
# Only Others is corrected.

#' Polls where a modelled party is missing but its votes are inside "Others"
#'
#' Identified arithmetically rather than assumed: a poll whose reported first
#' preferences already sum to ~100 without party `p` must be carrying `p`
#' inside one of its reported categories. A poll that simply omits `p` without
#' absorbing it sums to roughly `100 - p` instead and is left alone.
#'
#' @param polls A cycle's polls from [cycle_polls()].
#' @param party The modelled party that may be folded away.
#' @param sum_range Reported-FP total that counts as "already complete".
#' @param oth Name of the residual column.
#' @return Logical vector, one per poll row.
#' @export
folded_rows <- function(polls, party, sum_range = c(97, 103), oth = "OTH") {
  parties <- attr(polls, "parties")
  stopifnot(party %in% parties, oth %in% names(polls))
  fp <- as.matrix(polls[, parties, with = FALSE])
  totals <- rowSums(fp, na.rm = TRUE)
  is.na(polls[[party]]) & !is.na(polls[[oth]]) &
    totals >= sum_range[1] & totals <= sum_range[2]
}

#' Subtract a folded party's imputed share from "Others"
#'
#' @param polls A cycle's polls from [cycle_polls()].
#' @param fits Named list from [fit_cycle_trends()]; supplies the trend used
#'   to impute each folded party.
#' @param parties Parties to check; default every fitted party that is neither
#'   a major nor the residual category.
#' @param oth Name of the residual column.
#' @param min_oth Floor for the corrected residual, in percent. Hitting it
#'   means the imputation exceeded the whole Others line, which is a modelling
#'   failure rather than something to silently clamp — it warns.
#' @param buffer_days How far outside a party's observed date range the
#'   correction may still be applied.
#' @param house_adjust Impute the trend PLUS the polling firm's own fitted
#'   house effect for the party (0 for a firm that never named it), rather
#'   than the all-firm trend alone.
#' @param discount Optional named numeric, one value per party in (-1, 1):
#'   the fraction of the party's share NOT found inside Others when a poll
#'   does not name it (an unprompted-mention effect). The imputed share is
#'   multiplied by `1 - discount`. Parties not named get 0.
#' @return A copy of `polls` with `oth` corrected, carrying attributes
#'   `folded` (what was subtracted where, including `house_shift`) and
#'   `fold_skipped` (rows that looked folded but fell outside the observed
#'   window).
#' @export
unfold_others <- function(polls, fits, parties = NULL, oth = "OTH",
                          min_oth = 0.5, buffer_days = 60,
                          house_adjust = TRUE, discount = NULL) {
  out <- data.table::copy(polls)
  majors <- c("ALP", "LNP", "LIB", "NAT")
  if (is.null(parties)) {
    parties <- setdiff(names(fits), c(majors, oth))
  }
  # Every mask is computed against the ORIGINAL polls, before any subtraction.
  # Detection is arithmetic — "do the reported shares already sum to ~100?" —
  # so correcting one party first would drop the total below the window and
  # hide any second folded party. A poll that omits both One Nation and UAP is
  # the common case federally, and sequential detection silently corrected
  # only the first of them.
  hits <- lapply(parties, function(p) {
    if (is.null(fits[[p]])) return(logical(nrow(polls)))
    folded_rows(polls, p, oth = oth)
  })
  names(hits) <- parties

  log <- list(); skipped <- list()
  for (p in parties) {
    if (is.null(fits[[p]])) next
    hit <- hits[[p]]
    if (!any(hit)) next

    # Only correct where the party was actually MEASURED. Outside its observed
    # window the "trend" is prior-driven interpolation carrying no information
    # about that date, and subtracting it invents vote share.
    #
    # NSW 2027 is the case that forced this. Its 20 folding polls run
    # 2023-05 to 2026-01, but One Nation is only observed from 2025-12. In
    # 2023-24 it polled ~2% in NSW, so those Others values of 15-22 are
    # genuine independents. Imputing from the trend subtracted ~13 points of
    # phantom One Nation and crushed Others to ~6, which the fitted-shares
    # sum check (L3) caught by falling to 95.
    obs_dates <- fits[[p]]$residuals$date
    lo <- min(obs_dates) - buffer_days
    hi <- max(obs_dates) + buffer_days
    outside <- hit & (polls$date < lo | polls$date > hi)
    if (any(outside)) {
      skipped[[p]] <- data.table::data.table(
        party = p, date = polls$date[outside], firm = polls$firm[outside],
        oth = polls[[oth]][outside]
      )
      hit <- hit & !outside
    }
    if (!any(hit)) next
    tr <- fits[[p]]$trend
    # A folded party's trend only spans dates where SOME firm reported it, so
    # polls after the last such date have no fitted value to read. Carry the
    # endpoint forward rather than skipping them: the posterior mean of a
    # random walk beyond its last observation is flat, so the endpoint IS the
    # expectation there. Skipping instead leaves those polls inflated, which
    # is the bug this function exists to fix.
    d <- pmin(pmax(out$date[hit], min(tr$date)), max(tr$date))
    imputed <- tr$mean[match(d, tr$date)]
    # The trend is the all-firm average; a firm that reads the party low also
    # holds less of it inside its Others. Add the firm's own fitted house
    # effect, which the trend model already shrinks (prior sd
    # sigma_house_pts) -- Freshwater 2025 reads One Nation ~0.7 below the
    # trend on 4 named polls, and imputing the plain trend over-corrected its
    # 18 folded polls (fit_federal.R FF1, 2026-10-15). A firm that never named
    # the party carries no information about its house effect and gets 0; one
    # that did but was pooled into "(other firms)" gets that pooled effect.
    house_shift <- numeric(sum(hit))
    he <- fits[[p]]$house_effects
    if (house_adjust && !is.null(he) && nrow(he) && "effect_pts" %in% names(he)) {
      hit_firm <- out$firm[hit]
      named_firms <- unique(fits[[p]]$residuals$firm)
      own <- match(hit_firm, he$firm)
      pooled_row <- match("(other firms)", he$firm)
      use_pooled <- is.na(own) & hit_firm %in% named_firms & !is.na(pooled_row)
      own[use_pooled] <- pooled_row
      house_shift <- ifelse(is.na(own), 0, he$effect_pts[own])
    }
    imputed <- imputed + house_shift
    # Unprompted discount: when a firm does not offer the party by name, fewer
    # respondents volunteer it, so less than its named share sits inside
    # Others. Fitted by the caller from within-firm gaps (fit_federal.R FFD1);
    # 0 when not supplied.
    disc <- if (is.null(discount) || is.na(discount[p])) 0 else unname(discount[p])
    stopifnot(is.finite(disc), disc > -1, disc < 1)
    imputed <- imputed * (1 - disc)
    ok <- !is.na(imputed)
    idx <- which(hit)[ok]
    imputed <- pmax(imputed[ok], 0)
    house_shift <- house_shift[ok]
    if (!length(idx)) next

    before <- out[[oth]][idx]
    after <- before - imputed
    short <- after < min_oth
    if (any(short)) {
      warning(sprintf(
        "%s: imputed share exceeds the %s line in %d poll(s); clamped to %.1f",
        p, oth, sum(short), min_oth))
      after[short] <- min_oth
    }
    out[[oth]][idx] <- after
    log[[p]] <- data.table::data.table(
      party = p, date = out$date[idx], firm = out$firm[idx],
      oth_before = before, imputed = imputed, house_shift = house_shift,
      discount = disc, oth_after = after
    )
  }
  for (a in c("parties", "region", "cycle_year", "cycle_start", "cycle_end", "election_date")) {
    data.table::setattr(out, a, attr(polls, a))
  }
  data.table::setattr(out, "folded", data.table::rbindlist(log))
  data.table::setattr(out, "fold_skipped", data.table::rbindlist(skipped))
  out
}

#' Fit a cycle, correcting parties folded into "Others" as it goes
#'
#' Chicken-and-egg: imputing a folded party needs its trend, and its trend is
#' cleaner once Others is corrected. So fit, correct, refit, and repeat until
#' the correction stops moving. Convergence is fast (the correction is a
#' smooth function of a smooth trend) — `max_iter` is a backstop, and failing
#' to converge warns rather than passing silently.
#'
#' @inheritParams fit_cycle_trends
#' @param tol Convergence threshold: largest change in any corrected Others
#'   value between iterations, in percentage points.
#' @param max_iter Iteration cap.
#' @param verbose Report each iteration's movement.
#' @param house_adjust,discount Passed to [unfold_others()].
#' @return As [fit_cycle_trends_guarded()], with attributes `polls_corrected`
#'   (the adjusted polls), `folded` (what was subtracted) and `iterations`.
#' @export
fit_cycle_unfolded <- function(polls, parties = NULL, priors = NULL,
                               overrides = list(), tol = 0.05, max_iter = 10L,
                               verbose = TRUE, house_adjust = TRUE,
                               discount = NULL, ...) {
  cur <- polls
  fits <- fit_cycle_trends_guarded(cur, parties, priors, overrides,
                                   verbose = verbose, ...)
  prev_oth <- NULL
  iter <- 0L
  for (i in seq_len(max_iter)) {
    iter <- i
    cur <- unfold_others(polls, fits, house_adjust = house_adjust,  # always from the ORIGINAL
                         discount = discount)
    delta <- if (is.null(prev_oth)) Inf else max(abs(cur$OTH - prev_oth), na.rm = TRUE)
    prev_oth <- cur$OTH
    fits <- fit_cycle_trends_guarded(cur, parties, priors, overrides,
                                     verbose = FALSE, ...)
    if (verbose) {
      message(sprintf("  unfold iteration %d: max change in OTH = %s pts",
                      i, if (is.finite(delta)) sprintf("%.4f", delta) else "-"))
    }
    if (is.finite(delta) && delta < tol) break
  }
  if (iter == max_iter) {
    warning("unfold did not converge in ", max_iter, " iterations")
  }
  data.table::setattr(fits, "polls_corrected", cur)
  data.table::setattr(fits, "folded", attr(cur, "folded"))
  data.table::setattr(fits, "fold_skipped", attr(cur, "fold_skipped"))
  data.table::setattr(fits, "iterations", iter)
  fits
}

#' Rows where a party is reported separately and "Others" excludes it
#'
#' The mirror of [folded_rows()]. That one finds rows where a party is missing
#' because its votes sit inside `oth`; this finds rows where the party IS
#' reported and `oth` therefore does not contain it.
#'
#' Identified the same way, arithmetically: a row whose reported first
#' preferences already sum to ~100 **with** `party` present must have an `oth`
#' that excludes it. A row that only reaches ~100 once `party` is removed is
#' already folded and is left alone.
#'
#' @param polls A cycle's polls from [cycle_polls()].
#' @param party The party that may be reported separately.
#' @param sum_range Reported-FP total that counts as "already complete".
#' @param oth Name of the residual column.
#' @return Logical vector, one per poll row.
#' @export
broken_out_rows <- function(polls, party, sum_range = c(97, 103), oth = "OTH") {
  parties <- attr(polls, "parties")
  stopifnot(party %in% parties, oth %in% names(polls))
  fp <- as.matrix(polls[, parties, with = FALSE])
  totals <- rowSums(fp, na.rm = TRUE)
  !is.na(polls[[party]]) & !is.na(polls[[oth]]) &
    totals >= sum_range[1] & totals <= sum_range[2]
}

#' Fold an unfitted party back into "Others"
#'
#' When a party is polled but NOT fitted -- it fell under a script's inclusion
#' floor -- `oth` means two different things within one cycle: firms that break
#' the party out report `oth` excluding it, firms that fold it in report `oth`
#' including it. The model fits a single column across both and cannot see the
#' difference; on NSW 2023 it read a ~5-point definitional gap as a Morgan house
#' effect of -0.28, and fitted `oth` at 15.30 against an actual of 17.96.
#'
#' [unfold_others()] handles the opposite case and cannot help here: imputing a
#' party out of `oth` needs a fitted trend, and an unfitted party has none.
#' This goes the other way and needs no model at all -- the party's share is
#' reported on exactly the rows being corrected.
#'
#' Only parties absent from `fits` are touched. A fitted party is
#' [unfold_others()]'s business, and doing both to one party would undo itself.
#'
#' @param polls A cycle's polls from [cycle_polls()].
#' @param fits Named list from [fit_cycle_trends()]; used only to determine
#'   which parties are fitted.
#' @param parties Parties to consider; default every polled party that is
#'   neither a major nor the residual category.
#' @param oth Name of the residual column.
#' @return A copy of `polls` with `oth` raised on the affected rows, carrying
#'   attribute `refolded`: what was added where.
#' @export
refold_unfitted <- function(polls, fits, parties = NULL, oth = "OTH") {
  out <- data.table::copy(polls)
  majors <- c("ALP", "LNP", "LIB", "NAT")
  declared <- attr(polls, "parties")
  if (is.null(parties)) {
    parties <- setdiff(declared, c(majors, oth))
  }
  # Only UNFITTED parties. A fitted one is unfold_others()'s job, and applying
  # both to the same party would add its share into oth and then impute it back
  # out again.
  parties <- setdiff(parties, names(fits))

  # Masks computed against the ORIGINAL polls, before any addition, for the
  # same reason unfold_others() does it: detection is arithmetic, so correcting
  # one party first would push the total out of the window and hide a second.
  hits <- lapply(parties, function(p) broken_out_rows(polls, p, oth = oth))
  names(hits) <- parties

  log <- list()
  for (p in parties) {
    hit <- hits[[p]]
    if (!any(hit)) next
    add <- polls[[p]][hit]
    log[[p]] <- data.table::data.table(
      party = p, date = polls$date[hit], firm = polls$firm[hit],
      oth_before = out[[oth]][hit], added = add,
      oth_after = out[[oth]][hit] + add)
    data.table::set(out, which(hit), oth, out[[oth]][hit] + add)
  }

  data.table::setattr(out, "refolded",
                      if (length(log)) data.table::rbindlist(log) else NULL)
  for (a in c("parties", "region", "cycle_year", "cycle_start", "cycle_end", "election_date")) {
    data.table::setattr(out, a, attr(polls, a))
  }
  out
}
