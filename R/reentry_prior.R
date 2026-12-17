# The covariates the arms bound. `state_pcv` is deliberately ABSENT: it enters
# as an offset with no fitted coefficient, and clipping it would cap the very
# proportionality the offset exists to provide -- One Nation's 22.9% statewide
# in South Australia is a real number, not an extrapolation.
.REENTRY_COVARS <- c("breadth", "safe", "lean", "flow_safe", "flow_lean",
                     "lean_mid", "lean_gap", "safe_mid", "safe_gap",
                     "nonmajor_prev", "nonmajor_defended", "nonmajor_vacant")

# Logit of a percentage, guarded off the asymptotes. Used as the offset under
# arm A; a statewide share of exactly 0 or 100 would otherwise be infinite.
.ql <- function(x) stats::qlogis(pmin(pmax(x / 100, 1e-6), 1 - 1e-6))

# The 1st and 99th percentile of each covariate in ONE class's training rows.
.support <- function(d) {
  k <- intersect(.REENTRY_COVARS, names(d))
  out <- lapply(k, function(v) {
    x <- d[[v]]; x <- x[is.finite(x)]
    if (!length(x)) c(lo = NA_real_, hi = NA_real_)
    else stats::setNames(unname(stats::quantile(x, c(0.01, 0.99))), c("lo", "hi"))
  })
  stats::setNames(out, k)
}

#' Predict what a class polls when it did not contest the seat last time
#'
#' When a class contests a seat at the target election but not at the previous
#' one, the model has no prior share for it: swinging zero forward leaves
#' approximately zero. Across the 22-pair corpus **1,418 seat-class rows** are
#' in that state, and predicting zero for them costs a mean absolute error of
#' **5.27 points**.
#'
#' Kimberley 2001 is the case this exists for. Labor did not stand there in
#' 1996; Carol Martin won it with 42.2%; the model projected 2.1% and gave the
#' actual winner a probability of 0.000000 — one of the five worst-scored seats
#' in the corpus.
#'
#' The fit is per class, on the log scale, from three seat facts plus the
#' class's own statewide share:
#'
#' * `state_pcv` — the class's projected statewide share. The dominant term.
#' * `safe` — `abs(lean - 50)`, how uncompetitive the seat is. A minor party
#'   re-entering a safe seat does far better than one re-entering a marginal:
#'   independents run 1.04x statewide in the most marginal quartile and 1.78x in
#'   the second-safest, because a safe seat has a weak second major and leaves
#'   room.
#' * `lean` — the left bloc's share of the two blocs at the previous election.
#'   Weak for most classes and real for the minor right, which does better in
#'   right-leaning seats.
#' * `nonmajor_prev` — how much of the seat already went to non-majors, i.e. how
#'   receptive it is.
#'
#' All four are computable from the PREVIOUS election alone, so this is
#' leakage-free, and unlike the census they exist for all 22 pairs.
#'
#' HOW THIS PERFORMS, out of fold, leave-one-election-out over 1,418 rows:
#'
#' | predictor | mean absolute error |
#' | --- | --- |
#' | zero, which is what the model did before | 5.2718 |
#' | flat class ratio times statewide | 3.4063 |
#' | **this model** | **3.3484** |
#'
#' AND THE HONEST CAVEAT, recorded here rather than in a commit message nobody
#' re-reads. Nearly all of that gain — 1.87 of the 1.92 points — comes from
#' moving off zero to a flat class ratio. The covariates add 0.047, against a
#' per-election spread of 0.553; they win in 15 of 22 elections but a paired t
#' over those elections gives p = 0.693, with a 95% interval running from
#' -0.198 to +0.292. At 22 elections this cannot be called either way. Adopted at Pete's direction
#' on the consistent direction and the in-sample structure; the flat ratio is
#' available by passing `covariates = FALSE` and is the control to re-run
#' against when more elections exist.
#'
#' @param pairs A list of `list(election=, prev=)` EXCLUDING the target, from
#'   which the model is fitted.
#' @param min_n A class with fewer rows than this gets the flat ratio instead of
#'   its own fit — four coefficients on a dozen points is not a model.
#' @param min_ratio_n Below this a class gets a ratio of 1 — its statewide
#'   share — rather than a ratio estimated from a handful of rows. Labor has one
#'   re-entry row in the entire corpus.
#' @param covariates `FALSE` fits the flat class ratio only, which is the
#'   control arm.
#' @param cand_path Candidacy corpus.
#' @return An object for [reentry_predict()], carrying one fit or ratio per
#'   class and the row counts behind each.
#' @export
reentry_fit <- function(pairs, min_n = 40L, min_ratio_n = 20L, covariates = TRUE,
                        cand_path = file.path("output", "candidacies.csv")) {
  D <- reentry_training(pairs, cand_path)
  cls <- unique(D$party)
  fits <- list(); ratios <- c(); ns <- c(); bounds <- list()
  for (cl in cls) {
    d <- D[D$party == cl]
    ns[cl] <- nrow(d)
    # A RATIO NEEDS OBSERVATIONS TOO, not just the model. Labor has ONE
    # re-entry row in the whole corpus (Alfred Cove 2005, 22.8% against a 41.9%
    # statewide), and taking that single point as its ratio gave Kimberley 20.3%
    # -- a number resting entirely on one unrelated seat. Below min_ratio_n a
    # class falls back to 1, meaning "assume it polls its statewide share",
    # which is a neutral prior rather than one seat's accident.
    # A RATIO NEEDS OBSERVATIONS TOO. Labor has ONE re-entry row in the corpus
    # (Alfred Cove 2005) and the Coalition five, so below min_ratio_n a class
    # falls back to 1 -- "assume it polls its statewide share".
    #
    # POOLING THE TWO MAJORS WAS TRIED AND IS WORSE, 2026-09-07. Together they
    # have eight rows and a ratio of 0.84, which sounds better than assuming 1.
    # Measured on Western Australia it cost accuracy (87.5% -> 87.3%), Brier
    # (0.0992 -> 0.0998) and Kimberley (0.560 -> 0.331), and did not rescue the
    # seat it was meant to -- Alfred Cove stayed on the floor either way. A
    # measured ratio on eight rows is not automatically better than a neutral
    # assumption, and this is the evidence.
    ratios[cl] <- if (nrow(d) >= min_ratio_n) mean(d$pcv) / mean(d$state_pcv) else 1
    if (covariates && nrow(d) >= min_n) {
      # BOTH LEANS. Measured out of fold: flat 3.3459, bloc 3.3082, flow
      # 3.2895, both 3.2519. Flow alone barely beats bloc (12 of 22 elections),
      # but both together gain +0.095 and win in 17 of 22 -- they agree in most
      # seats and disagree usefully in the ones an independent dominates.
      # STATEWIDE SHARE IS AN OFFSET, NOT A FITTED TERM. As a fitted term under
      # a log link it learns an average elasticity across elections where the
      # statewide share barely moves, and then regresses a genuine surge toward
      # that mean. sa2026 is the case: One Nation went 2.6% -> 22.9% statewide
      # and polled a mean of 20.3% in the 29 of 47 seats where they re-entered,
      # and the fitted version projected about 10. As an offset the prediction
      # is proportional to the statewide share by construction -- the flat
      # ratio's one good property -- while the seat covariates still adjust it.
      # THE NON-MAJOR VOTE ENTERS SPLIT, not whole, when the nomination list
      # reached seat_lean(). AUSPOL_REENTRY_SPLIT=0 restores the single
      # `nonmajor_prev` term so the two can be measured against each other on
      # identical data. See the pre-registration named in seat_lean().
      .split <- !identical(Sys.getenv("AUSPOL_REENTRY_SPLIT", "1"), "0") &&
        all(is.finite(d$nonmajor_defended))
      .nmterm <- if (.split) "nonmajor_defended + nonmajor_vacant" else "nonmajor_prev"
      # AUSPOL_REENTRY_GAP: "" keeps the original lean + flow_lean pair;
      # "winsor" and "drop" switch to the (mid, gap) parameterisation, which is
      # arithmetically the same model when nothing else changes.
      .gap <- Sys.getenv("AUSPOL_REENTRY_GAP", "")
      .haveflow <- all(is.finite(d$flow_lean))
      .leanterm <- if (!.haveflow) "safe + lean"
        else if (identical(.gap, "drop")) "safe_mid + lean_mid"
        else if (nzchar(.gap)) "safe_mid + lean_mid + safe_gap + lean_gap"
        else "safe + lean + flow_safe + flow_lean"
      .rhs <- paste("breadth +", .leanterm, "+", .nmterm)
      # ARM A, docs/plans/prereg-reentry-bounded-2026-09-08.md. A log link on a
      # response that is a share of 100 is unbounded, and it produced 74.3% for
      # One Nation in Traeger against an actual 6.8%. Under a logit link with a
      # logit offset the prediction cannot leave (0, 100). At small shares the
      # logit offset behaves like the log one, which preserves the
      # proportionality that fixed South Australia; at large shares it
      # saturates, which is the point.
      .logit <- identical(Sys.getenv("AUSPOL_REENTRY_LINK", "log"), "logit")
      fo <- stats::as.formula(paste(
        if (.logit) "I(pcv/100) ~ offset(.ql(state_pcv)) +"
        else        "pcv ~ offset(log(state_pcv)) +", .rhs))
      f <- try(suppressWarnings(stats::glm(
        fo, data = d,
        family = if (.logit) stats::quasibinomial(link = "logit")
                 else stats::quasipoisson(link = "log"))), silent = TRUE)
      if (!inherits(f, "try-error")) {
        attr(f, "auspol_scale") <- if (.logit) "proportion" else "percent"
        fits[[cl]] <- f
        # ARM B needs the training support, so it is recorded whether or not
        # the arm is on. Storing it here rather than recomputing at predict
        # time is what keeps the bound leave-one-out: it comes from the same
        # `d` the coefficients came from.
        bounds[[cl]] <- .support(d)
      } else {
        # A silent fit failure here is indistinguishable downstream from
        # "fewer than min_n rows" -- fits[[cl]] stays unset either way, and
        # reentry_predict()'s own try-error disclosure only guards the
        # PREDICT call, not this one, so a glm() error (rank-deficient
        # design, a constant covariate, separation) fell through to the
        # ratio path with nothing printed.
        cat(sprintf("RE1! %s: glm() FAILED, falling back to the flat ratio: %s\n",
                    cl, conditionMessage(attr(f, "condition"))))
      }
      # PRINT WHAT IT APPLIED. CLAUDE.md records an experiment whose edit never
      # ran and whose byte-identical output read as "this input does not
      # matter". A run that silently fell back to the whole-vote term would be
      # indistinguishable from one where the split had no effect.
      if (!.split && !identical(Sys.getenv("AUSPOL_REENTRY_SPLIT", "1"), "0"))
        cat(sprintf("RE1s %s: nomination list absent, fitted on nonmajor_prev
", cl))
    }
  }
  structure(list(fits = fits, ratios = ratios, n = ns, covariates = covariates,
                 bounds = bounds),
            class = "auspol_reentry")
}

#' Training rows for the re-entry model
#'
#' One row per (seat, class) that contested at the target and not at the prior
#' election, for each pair. Seats absent from the PRIOR election are excluded:
#' that is a redistribution, a different problem, and pooling the two would let
#' boundary churn set a coefficient meant to describe a party's decision to
#' contest.
#'
#' @inheritParams reentry_fit
#' @return A `data.table` with `pcv`, `state_pcv`, `lean`, `safe`,
#'   `nonmajor_prev`, `party` and `pair`.
#' @export
reentry_training <- function(pairs,
                             cand_path = file.path("output", "candidacies.csv")) {
  if (!file.exists(cand_path)) stop("needs ", cand_path, call. = FALSE)
  CB <- data.table::fread(cand_path, showProgress = FALSE)
  agg <- CB[, list(votes = sum(votes)), by = c("election", "seat", "party")]
  agg[, pcv := 100 * votes / sum(votes), by = c("election", "seat")]
  out <- lapply(pairs, function(p) {
    a <- agg[agg$election == p$prev]
    b <- agg[agg$election == p$election]
    if (!nrow(a) || !nrow(b)) return(NULL)
    # Positions measured WITHOUT the target election, so the flow lean is
    # leave-one-election-out like everything else here.
    ln <- seat_lean(a, positions = party_positions(exclude = p$election),
                    standing = unique(b[, list(seat, party)]))
    st <- b[, list(state_pcv = 100 * sum(votes) / sum(b$votes)), by = "party"]
    m <- merge(b, a[, list(seat, party, prev = pcv)], by = c("seat", "party"),
               all.x = TRUE)
    m <- merge(merge(m, st, by = "party"), ln, by = "seat")
    m <- m[is.na(m$prev) & m$seat %in% a$seat]
    if (!nrow(m)) return(NULL)
    m[, pair := p$election]
    # HOW BROADLY THE CLASS IS RE-ENTERING, as a share of the chamber. A party
    # re-entering a handful of seats has CHOSEN them and beats its statewide
    # share; one re-entering most of the chamber has chosen nothing and lands on
    # it. Measured: ratio 1.84 when re-entering 5-15% of seats and 1.01 above
    # 35%, and for One Nation 5.50 against 0.98. sa2026 is the case -- ONP
    # re-entered 29 of 47 seats on a 22.9% statewide share and polled a mean of
    # 19.7%, while the pooled ratio of 1.458 (an average dominated by narrow
    # re-entries) would have given 33. Knowable from the nomination list, so
    # leakage-free.
    n_seats <- length(unique(b$seat))
    m[, breadth := .N / n_seats, by = "party"]
    m[, list(pair, party, seat, pcv, state_pcv, lean, safe, nonmajor_prev,
             nonmajor_defended, nonmajor_vacant, flow_lean, flow_safe,
             lean_mid, lean_gap, safe_mid, safe_gap, breadth)]
  })
  D <- data.table::rbindlist(out, fill = TRUE)
  if (!nrow(D)) return(D)
  D[is.finite(D$lean) & is.finite(D$state_pcv) & D$state_pcv > 0]
}

#' Where each party's preferences actually go
#'
#' A party's position on the left-right axis, MEASURED rather than assigned: of
#' its transferred preferences that reach a major, the share reaching the
#' Coalition. 0 flows to Labor, 1 to the Coalition. Over 24.7 million
#' transferred votes this recovers the ordering you would assign by hand —
#' GRN 0.21, OTH 0.44, IND 0.47, OTH_RIGHT 0.64, ONP 0.69 — without assigning
#' anything, and it drifts in ways that are political history: independents move
#' 0.56 to 0.40 across the federal series, which is the teal shift showing up in
#' preference behaviour.
#'
#' ALP AND LNP ARE PINNED at 0 and 1 rather than measured. A major's preferences
#' are only distributed when it is EXCLUDED, which happens when it finishes
#' third or worse, so the measured values are exclusion artefacts: Labor reads
#' 0.997 because the only major left standing in those seats was the Coalition,
#' and the Coalition reads 0.424 because that is Liberal-to-Nationals flow in a
#' three-cornered contest, i.e. the class flowing to itself. They are the
#' anchors of the scale, not points on it.
#'
#' @param exclude Election label to leave out, so the caller stays
#'   leave-one-election-out.
#' @param min_votes A party needs this many transferred votes to get a measured
#'   position; below it, no opinion.
#' @param path Directory holding the transfer files.
#' @return Named numeric vector of positions.
#' @export
party_positions <- function(exclude = NULL, min_votes = 5000,
                            path = election_data_path()) {
  tf <- c("aec-fed-transfers.csv", "nswec-nsw-transfers.csv",
          "ecq-qld-transfers.csv", "vec-2014-vic-transfers.csv",
          "vec-2018-vic-transfers.csv", "vec-2022-vic-transfers.csv")
  TX <- data.table::rbindlist(lapply(tf, function(f) {
    fp <- file.path(path, f)
    if (file.exists(fp)) data.table::fread(fp, showProgress = FALSE) else NULL
  }), fill = TRUE)
  # BOTH early returns give ALP/LNP a position and every other class NONE --
  # a caller filtering on names(positions) (seat_lean()) silently keeps only
  # ALP/LNP rows from then on, with nothing distinguishing "no transfer data
  # at all" from "GRN/IND/OTH/OTH_RIGHT/ONP genuinely measured at these
  # values." Disclosed rather than silent, since this feeds a leave-one-out
  # fit whose whole point is per-class measured positions.
  if (!nrow(TX)) {
    message("party_positions(): no transfer files found under ", path,
            " -- returning ALP/LNP anchors only, every other class unmeasured")
    return(c(ALP = 0, LNP = 1))
  }
  if (!is.null(exclude)) TX <- TX[!TX$election %in% exclude]
  s <- TX[TX$to %in% c("ALP", "LNP"), list(v = sum(votes)), by = c("from", "to")]
  if (!nrow(s)) {
    message("party_positions(): transfer files found but zero rows survive ",
            "the ALP/LNP filter (exclude = ", paste(exclude, collapse = ", "),
            ") -- returning ALP/LNP anchors only, every other class unmeasured")
    return(c(ALP = 0, LNP = 1))
  }
  w <- data.table::dcast(s, from ~ to, value.var = "v", fill = 0)
  if (!"ALP" %in% names(w)) w[, ALP := 0]
  if (!"LNP" %in% names(w)) w[, LNP := 0]
  w[, n := ALP + LNP]
  p <- stats::setNames(w$LNP / w$n, w$from)[w$n >= min_votes]
  p[["ALP"]] <- 0; p[["LNP"]] <- 1
  p
}

#' Seat lean, safeness and non-major share from one election's shares
#'
#' `lean` is the left bloc's share of the two blocs, so 50 is balanced and 100
#' is wholly left. `safe` is its distance from 50. `nonmajor_prev` is everything
#' outside the two majors.
#'
#' @param a A `data.table` of `seat`, `party`, `pcv` for ONE election.
#' @param positions Optional named vector from [party_positions()]. When given,
#'   the result gains `flow_lean` and `flow_safe`: the seat's position weighted
#'   by where each party's preferences actually go, which is defined even when a
#'   major did not contest the seat and the bloc measure saturates at 0 or 100.
#' @param standing Optional `data.frame` of `seat` and `party` naming who is
#'   contesting at the TARGET election, or a character vector of `"seat|party"`.
#'   When given, the result splits `nonmajor_prev` into `nonmajor_defended` (vote
#'   held by a class standing again there) and `nonmajor_vacant` (the rest).
#'   Nominations close before polling day, so this is knowable in advance.
#' @return A `data.table` of `seat`, `lean`, `safe`, `nonmajor_prev`,
#'   `nonmajor_defended`, `nonmajor_vacant`, and — since the two lean measures
#'   correlate at 0.972 and only their difference is identified — the
#'   reparameterisation `lean_mid`, `lean_gap`, `safe_mid`, `safe_gap`.
#' @export
seat_lean <- function(a, positions = NULL, standing = NULL) {
  w <- data.table::dcast(a, seat ~ party, value.var = "pcv", fill = 0)
  gcol <- function(nm) {
    k <- intersect(nm, names(w))
    if (!length(k)) rep(0, nrow(w)) else rowSums(w[, k, with = FALSE])
  }
  L <- gcol(c("ALP", "GRN")); R <- gcol(c("LNP", "ONP", "OTH_RIGHT"))
  nm <- gcol(setdiff(names(w), c("seat", "ALP", "LNP")))
  lean <- ifelse(L + R > 0, 100 * L / (L + R), NA_real_)
  # DEFENDED vs VACANT non-major vote, per
  # docs/plans/prereg-reentry-defended-nonmajor-2026-09-08.md. `nonmajor_prev`
  # reads every vote outside the two majors as room a re-entering minor party
  # can take, which is true only if the vote is AVAILABLE. Traeger qld2024:
  # its 63.3% non-major vote in 2020 was entirely Katter's Australian Party,
  # KAP stood again in 2024 and took 49.3%, and the model predicted One Nation
  # at 74.3% against an actual 6.8%.
  #
  # `standing` is the target election's nomination list, so this is knowable
  # before polling day -- the same fact the prior itself rests on. The two
  # parts sum to `nonmajor_prev` exactly, so nothing is added, only separated.
  nm_cols <- setdiff(names(w), c("seat", "ALP", "LNP"))
  if (!is.null(standing) && length(nm_cols)) {
    if (is.data.frame(standing))
      standing <- paste(standing$seat, standing$party, sep = "|")
    M <- as.matrix(w[, nm_cols, with = FALSE])
    keys <- outer(w$seat, nm_cols, function(sx, px) paste(sx, px, sep = "|"))
    held <- matrix(keys %in% standing, nrow = nrow(w), ncol = length(nm_cols))
    def <- rowSums(M * held)
    vac <- rowSums(M * !held)
  } else {
    # NOT a silent fallback to "all vacant": NA propagates into the model
    # frame, complete.cases() drops the row, and reentry_fit() falls back to a
    # formula without these terms and SAYS SO. A caller that forgets to pass
    # the nomination list gets the old behaviour visibly, not invisibly.
    def <- rep(NA_real_, nrow(w)); vac <- rep(NA_real_, nrow(w))
  }
  out <- data.table::data.table(seat = w$seat, lean = lean, safe = abs(lean - 50),
                                nonmajor_prev = nm,
                                nonmajor_defended = def, nonmajor_vacant = vac)
  # THE FLOW LEAN, alongside the bloc one rather than instead of it. They
  # correlate at 0.956 and using BOTH beats either -- +0.095 mean gain over the
  # bloc measure alone, better in 17 of 22 elections. Where they disagree is
  # seats an independent dominates, which is where the bloc measure breaks:
  # Kimberley 1996 was Bridge (IND) 63.1% and Liberal 36.9%, so its left bloc is
  # EMPTY and it reads lean 0.0, the most right-wing seat possible, for a remote
  # Labor-friendly electorate whose later leans are 59.2, 57.1 and 55.2.
  if (!is.null(positions) && length(positions)) {
    a2 <- data.table::as.data.table(a)
    a2 <- a2[a2$party %in% names(positions)]
    if (nrow(a2)) {
      fl <- a2[, list(flow_lean = 100 * (1 - sum(pcv * unname(positions[party])) /
                                           sum(pcv))), by = "seat"]
      out <- merge(out, fl, by = "seat", all.x = TRUE)
      out[, flow_safe := abs(flow_lean - 50)]
    }
  }
  if (!"flow_lean" %in% names(out)) out[, `:=`(flow_lean = NA_real_, flow_safe = NA_real_)]
  # THE TWO LEANS, REPARAMETERISED. docs/plans/prereg-reentry-lean-gap-2026-09-08.md.
  # lean and flow_lean correlate at 0.972 (VIF 20.7 and 20.6) and safe/flow_safe
  # at 0.917, so the fit cannot identify the two levels separately -- only their
  # difference, and with large variance. Entering (mid, gap) instead is an exact
  # invertible linear change, so the fitted values are identical; what it buys
  # is a NAME for the unstable direction, which is what the arms act on.
  out[, `:=`(lean_mid = (lean + flow_lean) / 2, lean_gap = flow_lean - lean,
             safe_mid = (safe + flow_safe) / 2, safe_gap = flow_safe - safe)]
  out[]
}

#' Predicted re-entry share for given seats and classes
#'
#' @param fit From [reentry_fit()].
#' @param newdata A `data.frame` with `party`, `state_pcv`, `lean`, `safe`,
#'   `nonmajor_prev`.
#' @return Numeric vector, one predicted share per row. A class with no fit
#'   falls back to its flat ratio, and one seen in no training row to its
#'   statewide share.
#' @export
reentry_predict <- function(fit, newdata) {
  out <- rep(NA_real_, nrow(newdata))
  # ARM B, docs/plans/prereg-reentry-bounded-2026-09-08.md. The fit is left
  # alone; the model is simply not ASKED to extrapolate past the data it saw.
  # Traeger sits at the 100.0th percentile of its class's lean gap and Hill at
  # the 99.7th, which is where the 74.3% came from.
  .winsor <- identical(Sys.getenv("AUSPOL_REENTRY_WINSOR", "0"), "1")
  # ARM D clips ONLY the gap columns. The previous plan's arm B clipped every
  # covariate and made Traeger WORSE, because Traeger sits inside the class
  # range on both leans and outside it only on nonmajor_prev, whose coefficient
  # is negative -- so clipping removed the brake. The excursion lives in the
  # difference, so the difference is the only thing bounded here.
  .gapwin <- identical(Sys.getenv("AUSPOL_REENTRY_GAP", ""), "winsor")
  .clipcols <- if (.gapwin) c("lean_gap", "safe_gap") else .REENTRY_COVARS
  n_clip <- 0L; n_rows_clip <- 0L
  for (cl in unique(newdata$party)) {
    idx <- which(newdata$party == cl)
    f <- fit$fits[[cl]]
    nd <- newdata[idx, , drop = FALSE]
    if ((.winsor || .gapwin) && !is.null(fit$bounds[[cl]])) {
      touched <- rep(FALSE, nrow(nd))
      for (v in intersect(names(fit$bounds[[cl]]), .clipcols)) {
        b <- fit$bounds[[cl]][[v]]
        if (!v %in% names(nd) || !is.finite(b[["lo"]])) next
        x <- nd[[v]]
        hit <- is.finite(x) & (x < b[["lo"]] | x > b[["hi"]])
        if (any(hit)) {
          nd[[v]] <- pmin(pmax(x, b[["lo"]]), b[["hi"]])
          n_clip <- n_clip + sum(hit); touched <- touched | hit
        }
      }
      n_rows_clip <- n_rows_clip + sum(touched)
    }
    if (!is.null(f)) {
      p <- try(as.numeric(stats::predict(f, newdata = nd, type = "response")),
               silent = TRUE)
      # A FALLBACK THAT DOES NOT ANNOUNCE ITSELF IS A SILENT FAILURE. This one
      # hid a missing-column bug behind plausible numbers for a whole sweep.
      if (inherits(p, "try-error"))
        cat(sprintf("RE1! %s: predict() FAILED, falling back to ratio x statewide for %d cell(s): %s
",
                    cl, length(idx), trimws(conditionMessage(attr(p, "condition")))))
      if (!inherits(p, "try-error")) {
        # Arm A fits a PROPORTION. Returning it unscaled would divide every
        # re-entry prediction by 100 and read as "the prior does nothing",
        # which is the silent-failure shape this repo keeps finding.
        if (identical(attr(f, "auspol_scale"), "proportion")) p <- 100 * p
        out[idx] <- p; next
      }
    }
    r <- if (cl %in% names(fit$ratios)) unname(fit$ratios[[cl]]) else 1
    out[idx] <- r * newdata$state_pcv[idx]
  }
  out <- pmax(out, 0)
  attr(out, "clipped") <- c(cells = n_clip, rows = n_rows_clip)
  out
}

#' Apply the re-entry prior to a seat-by-class share matrix
#'
#' Fills cells that are zero because the class did not contest the seat last
#' time AND is contesting it now. Every other cell is untouched, so a run with
#' no qualifying cell is byte-identical.
#'
#' Whether a class is standing comes from the nomination list, which closes
#' before polling day, and the harnesses already read exactly that to ZERO an
#' independent column where nobody nominated. This is the same fact in the
#' other direction: that rule removes a party that is not standing, this one
#' gives a base to a party that is.
#'
#' @param mat Numeric matrix, seats in rows (named), classes in columns.
#' @param standing `data.frame` with `seat` and `party` for classes contesting
#'   the target election, or a character vector of `"seat|class"` keys.
#' @param fit From [reentry_fit()].
#' @param lean_dt From [seat_lean()] on the PREVIOUS election.
#' @param state_share Named numeric vector, projected statewide share per class.
#' @param eps A cell at or below this counts as no prior vote.
#' @return `mat` with qualifying cells filled and attribute `"reentry"` naming
#'   what was set — print it, because a rule that fills nothing is an arm that
#'   looks like it ran and did not.
#' @export
apply_reentry_prior <- function(mat, standing, fit, lean_dt, state_share,
                                eps = 0.01) {
  if (is.data.frame(standing)) {
    standing <- paste(standing$seat, standing$party, sep = "|")
  }
  ld <- as.data.frame(lean_dt)
  rownames(ld) <- ld$seat
  rows <- list()
  for (p in intersect(colnames(mat), names(state_share))) {
    hit <- which(mat[, p] <= eps &
                   paste(rownames(mat), p, sep = "|") %in% standing)
    if (!length(hit)) next
    sn <- rownames(mat)[hit]
    nd <- data.frame(party = p,
                     state_pcv = unname(state_share[[p]]),
                     lean = ld[sn, "lean"], safe = ld[sn, "safe"],
                     flow_lean = if ("flow_lean" %in% names(ld)) ld[sn, "flow_lean"] else NA_real_,
                     flow_safe = if ("flow_safe" %in% names(ld)) ld[sn, "flow_safe"] else NA_real_,
                     nonmajor_prev = ld[sn, "nonmajor_prev"],
                     nonmajor_defended = if ("nonmajor_defended" %in% names(ld))
                       ld[sn, "nonmajor_defended"] else NA_real_,
                     nonmajor_vacant = if ("nonmajor_vacant" %in% names(ld))
                       ld[sn, "nonmajor_vacant"] else NA_real_,
                     breadth = length(hit) / nrow(mat),
                     stringsAsFactors = FALSE)
    # EVERY COLUMN THE FIT MIGHT NAME, because this frame is built by hand and
    # reentry_training() builds a different one. When the (mid, gap)
    # parameterisation was added to the training frame and not to this one,
    # predict() errored, the try() below swallowed it, and all 1,418 cells fell
    # back to ratio x statewide -- which read as a MODEL RESULT: sa2026 dropped
    # to 59.6% accuracy and log 0.7068 while the cell-level dry-run, which uses
    # the training frame, showed the predictions unchanged.
    for (v in c("lean_mid", "lean_gap", "safe_mid", "safe_gap"))
      nd[[v]] <- if (v %in% names(ld)) ld[sn, v] else NA_real_
    # Only the columns the fit actually uses need to be present. Requiring the
    # flow columns too would silently drop every seat when transfers are absent.
    # ONLY THE TERMS THIS CLASS'S FIT ACTUALLY USES. Requiring both the whole
    # and the split non-major columns would drop every row whenever either is
    # absent, which is how a "no rows qualified" silence gets manufactured.
    # DERIVED FROM THE FIT, not hand-kept. A hand-kept list went stale the
    # moment the (mid, gap) parameterisation arrived: it still demanded
    # flow_lean, which arm D's formula no longer names, so rows with a missing
    # gap passed the completeness check and predict() returned NA for them.
    need <- unique(c("state_pcv", "breadth",
                     if (!is.null(fit$fits[[p]]))
                       all.vars(stats::delete.response(stats::terms(fit$fits[[p]])))
                     else character(0)))
    ok <- stats::complete.cases(nd[, need, drop = FALSE])
    if (!any(ok)) next
    v <- reentry_predict(fit, nd[ok, , drop = FALSE])
    mat[sn[ok], p] <- v
    # n AND path, so a caller can size sd_override without repeating this
    # loop. n is the training-row count reentry_fit() actually fit on for
    # this class in this fold; path distinguishes the covariate GLM (which
    # already has its own residual-implied uncertainty) from the flat-ratio
    # fallback (which does not -- see prereg-reentry-flatratio-variance).
    rows[[p]] <- data.frame(seat = sn[ok], party = p, value = v,
                            n = if (p %in% names(fit$n)) unname(fit$n[[p]]) else NA_integer_,
                            path = if (!is.null(fit$fits[[p]])) "glm" else "ratio",
                            stringsAsFactors = FALSE)
  }
  attr(mat, "reentry") <- if (length(rows)) do.call(rbind, rows) else
    data.frame(seat = character(0), party = character(0), value = numeric(0),
              n = integer(0), path = character(0))
  mat
}

#' Widen simulated variance for the flat-ratio re-entry path
#'
#' `docs/plans/prereg-reentry-flatratio-variance-2026-09-08.md`. A class with
#' too few re-entry rows to fit (`reentry_fit()`'s `min_n`, default 40) falls
#' back to a flat ratio, and that estimate is estimated on almost nothing --
#' as little as 1-2 rows for Labor and the Coalition in this corpus. The POINT
#' estimate cannot be improved with this little data (tested and refused,
#' `docs/NEXT-STEPS.md` 2026-09-08); this widens the SIMULATED UNCERTAINTY
#' instead, only for cells that went down the ratio path (`path == "ratio"`
#' in [apply_reentry_prior()]'s `"reentry"` attribute) -- a GLM-fitted cell
#' already carries its own residual-implied uncertainty and is left alone.
#'
#' `k_sd = 0` is a no-op: every value returned is `NA`, i.e. "no opinion,
#' keep `level_sd`" in the `sd_override` contract ([simulate_seat_contests()]),
#' the same convention [salience_sd_matrix()] uses. This is dry-run case 1 of
#' the pre-registration and is asserted by this package's tests, not just
#' claimed here.
#'
#' @param shares The post-fill share matrix (seats x parties), same object
#'   passed to `simulate_seat_contests()`.
#' @param reentry `apply_reentry_prior()`'s `"reentry"` attribute: a
#'   `data.frame` of `seat`, `party`, `n`, `path`. Rows with `path != "ratio"`
#'   or non-finite `n` are ignored.
#' @param level_sd `c(a, b)`, the same constants passed to
#'   `simulate_seat_contests()`.
#' @param level_mult Optional named vector of per-class multipliers, the same
#'   object `simulate_seat_contests()`'s `level_mult` argument takes (`NULL`
#'   means every class multiplies by 1, matching that function's own default).
#' @param k_sd A single non-negative constant, percentage points. The extra
#'   sd added in quadrature is `k_sd / sqrt(n)`, so it is largest for the
#'   classes with the least evidence and shrinks toward zero as `n` grows.
#' @return A matrix the same shape and dimnames as `shares`, `NA` everywhere
#'   except the ratio-path re-entry cells, suitable as `sd_override`.
#' @export
reentry_sd_matrix <- function(shares, reentry, level_sd, level_mult = NULL,
                              k_sd = 0) {
  out <- matrix(NA_real_, nrow(shares), ncol(shares), dimnames = dimnames(shares))
  if (is.null(reentry) || !nrow(reentry) || !isTRUE(k_sd > 0)) {
    attr(out, "n_set") <- 0L
    return(out)
  }
  r <- reentry[reentry$path == "ratio" & is.finite(reentry$n) & reentry$n > 0, ]
  ri <- match(r$seat, rownames(shares)); ci <- match(r$party, colnames(shares))
  keep <- !is.na(ri) & !is.na(ci)
  if (!any(keep)) {
    attr(out, "n_set") <- 0L
    return(out)
  }
  ri <- ri[keep]; ci <- ci[keep]; r <- r[keep, ]
  lm_vec <- if (is.null(level_mult)) stats::setNames(rep(1, ncol(shares)), colnames(shares))
    else { v <- rep(1, ncol(shares)); names(v) <- colnames(shares)
           hit <- match(names(level_mult), colnames(shares))
           v[hit[!is.na(hit)]] <- as.numeric(level_mult)[!is.na(hit)]; v }
  ppm <- pmin(pmax(unname(as.matrix(shares)), 0), 100) / 100
  idx <- cbind(ri, ci)
  p_here <- ppm[idx]
  base_sd <- level_sd[1L] + level_sd[2L] * lm_vec[ci] * sqrt(p_here * (1 - p_here))
  extra_sd <- k_sd / sqrt(r$n)
  out[idx] <- sqrt(base_sd^2 + extra_sd^2)
  attr(out, "n_set") <- nrow(r)
  out
}

#' Combine two `sd_override` matrices without understating either
#'
#' A cell can be claimed by more than one uncertainty source -- a governed
#' salience candidate re-entering a seat their party did not contest last
#' time is both. `sd_override` accepts exactly one matrix, so the two must be
#' merged before the call. This takes the LARGER of the two wherever either
#' has an opinion (`NA` means "no opinion", the `sd_override` convention
#' throughout this package), rather than inventing a theory of how two
#' independent-but-unquantified uncertainty sources compose -- see the
#' refusal section of `prereg-reentry-flatratio-variance-2026-09-08.md`.
#'
#' Either argument may be `NULL`, in which case the other is returned
#' unchanged (and both `NULL` returns `NULL`), so a caller can pass this
#' straight through without an `if` at every call site.
#'
#' @param a,b Matrices of the same shape as `shares`, or `NULL`.
#' @return The combined matrix, or `NULL` if both inputs are `NULL`.
#' @export
combine_sd_override <- function(a, b) {
  if (is.null(a)) return(b)
  if (is.null(b)) return(a)
  if (!identical(dim(a), dim(b))) {
    stop("combine_sd_override: a and b must be the same shape; got ",
         paste(dim(a), collapse = "x"), " and ", paste(dim(b), collapse = "x"))
  }
  # SAME SHAPE IS NOT SAME SEATS. Two elections can carry the same seat count
  # by coincidence (federal 2022 and 2025 are both 150), and a caller that
  # left a PREVIOUS pair's matrix sitting in `a` (docs/plans/
  # harness-unification-2026-09-08.md, "FED-1") would otherwise pass the
  # shape check and combine two matrices whose rows name different seats.
  if (!identical(dimnames(a), dimnames(b))) {
    stop("combine_sd_override: a and b are the same shape but do not name ",
         "the same seats/parties -- one of them is very likely stale from a ",
         "previous pair or fold rather than built for this one")
  }
  out <- matrix(pmax(as.vector(a), as.vector(b), na.rm = TRUE), nrow(a), ncol(a),
               dimnames = dimnames(a))
  out
}

#' The validated `AUSPOL_REENTRY` switch
#'
#' `"0"` off, `"1"` the general GLM prior (refused,
#' `docs/plans/prereg-reentry-prior-2026-09-07.md`), `"majors"` a major party's
#' own history ([reentry_majors_fill()]; shipped 2026-10-06, so also unset or
#' empty). Anything else is an error: a typo that
#' quietly reads as off is an arm that never ran.
#'
#' @return One of `"0"`, `"1"`, `"majors"`.
#' @export
reentry_mode <- function() {
  m <- Sys.getenv("AUSPOL_REENTRY", "majors")
  if (!nzchar(m)) m <- "majors"   # empty = unset = the shipped value
  if (!m %in% c("0", "1", "majors"))
    stop("AUSPOL_REENTRY must be \"0\", \"1\" or \"majors\"; got \"", m, "\"", call. = FALSE)
  m
}

#' A major party's own history as its re-entry share
#'
#' Pete's decision 2026-10-06 after the general prior was refused (it filled
#' One Nation at 30-43 in safe Labor Queensland 2020 seats). A MAJOR class
#' (ALP, LNP, GRN only) that contests a seat now but did not contest it at the
#' previous election (`mat` is at or below `eps`) is given its share at the most
#' recent EARLIER election at which it did contest that seat, swung by the
#' statewide change for the class between that election and the target:
#' `dev_slope(old_seat_share, class_statewide_then, state_share[class], slope)`.
#' Its own history, no regression. A seat with no earlier contest by the class
#' under the same name (redistribution, new seat) is left unfilled and logged;
#' there is no fallback to the GLM. ONP, IND and every other class are never
#' filled.
#'
#' Time-forward: only elections dated strictly before `target` in the same
#' region are read. The old seat share and the class statewide share both come
#' from the candidacy corpus (votes summed by class within seat, and within the
#' election), so the pair is on one footing.
#'
#' The value is a target-election share and, like the other re-entry modes, is
#' written by the caller AFTER the swing and through
#' [protect_personal_vote_cells()].
#'
#' @param mat Seat-by-class share matrix at the previous election.
#' @param standing `data.frame` of `seat`,`party` standing at the target, or
#'   `"seat|class"` keys.
#' @param state_share Named projected statewide share per class at the target.
#' @param target Target election label, e.g. `"vic2022"`.
#' @param corpus Candidacy corpus; `output/candidacies.csv` when `NULL`.
#' @param slope Named per-class slope; [dev_slopes_for()] when `NULL`.
#' @param eps A cell at or below this counts as no prior vote.
#' @param code Log prefix.
#' @return `mat` with filled cells set and attribute `"reentry"`
#'   (`seat, party, value, n, path = "majors", old_election, old_share,
#'   level_prev, level_now`).
#' @export
reentry_majors_fill <- function(mat, standing, state_share, target,
                                corpus = NULL, slope = NULL, eps = 0.01,
                                code = "RE1") {
  majors <- c("ALP", "LNP", "GRN")
  if (is.data.frame(standing))
    standing <- paste(standing$seat, standing$party, sep = "|")
  empty <- data.frame(seat = character(0), party = character(0),
                      value = numeric(0), n = integer(0), path = character(0),
                      old_election = character(0), old_share = numeric(0),
                      level_prev = numeric(0), level_now = numeric(0),
                      stringsAsFactors = FALSE)
  if (is.null(corpus)) {
    f <- out_path("candidacies.csv")
    if (!file.exists(f))
      stop("reentry_majors_fill() needs output/candidacies.csv; run scripts/build_candidacies.R", call. = FALSE)
    corpus <- data.table::fread(f, showProgress = FALSE)
  }
  C <- data.table::as.data.table(corpus)
  region <- sub("[0-9]{4}$", "", target)
  ed <- election_dates()
  tdate <- as.Date(unname(ed[target]))
  if (is.na(tdate)) {
    yr <- suppressWarnings(as.integer(sub("^.*?([0-9]{4})$", "\\1", target)))
    if (is.na(yr)) stop("reentry_majors_fill(): cannot date target '", target, "'", call. = FALSE)
    tdate <- as.Date(sprintf("%d-07-01", yr))
  }
  els <- unique(C$election[C$region == region])
  edate <- as.Date(unname(ed[els]))
  # STRICTLY before the target, whatever AUSPOL_TIME_FORWARD_FITS says: this
  # reads a seat's own past, there is no leave-one-out reading of that.
  els <- els[!is.na(edate) & edate < tdate]
  edate <- as.Date(unname(ed[els]))
  hist <- C[C$election %in% els & C$party %in% majors, ]
  hist <- hist[, list(votes = sum(votes, na.rm = TRUE)), by = c("election", "seat", "party")]
  tot_seat <- C[C$election %in% els, list(tot = sum(votes, na.rm = TRUE)), by = c("election", "seat")]
  tot_el   <- C[C$election %in% els, list(tot = sum(votes, na.rm = TRUE)), by = "election"]
  hist <- merge(hist, tot_seat, by = c("election", "seat"))
  hist[, `:=`(share = 100 * votes / tot, skey = normalise_seat(seat),
              date = edate[match(election, els)])]
  hist <- hist[is.finite(hist$share) & hist$share > eps, ]
  lvl <- C[C$election %in% els & C$party %in% majors,
           list(v = sum(votes, na.rm = TRUE)), by = c("election", "party")]
  lvl <- merge(lvl, tot_el, by = "election")
  lvl[, level := 100 * v / tot]
  sl <- if (is.null(slope)) dev_slopes_for(majors) else slope

  rows <- list(); n_none <- 0L
  for (p in intersect(majors, intersect(colnames(mat), names(state_share)))) {
    hit <- which(mat[, p] <= eps &
                   paste(rownames(mat), p, sep = "|") %in% standing)
    if (!length(hit)) next
    if (!is.finite(state_share[[p]])) {
      cat(sprintf("%s! majors re-entry: %s statewide share not finite, %d cell(s) NOT filled\n", code, p, length(hit)))
      next
    }
    hp <- hist[hist$party == p, ]
    for (sn in rownames(mat)[hit]) {
      h <- hp[hp$skey == normalise_seat(sn), ]
      if (!nrow(h)) {
        n_none <- n_none + 1L
        cat(sprintf("%s  majors re-entry NOT filled: %s | %s | no earlier contest by the class under this seat name before %s\n",
                    code, sn, p, target))
        next
      }
      h <- h[which.max(h$date), ]
      lp <- lvl$level[lvl$election == h$election & lvl$party == p]
      if (length(lp) != 1L || !is.finite(lp)) {
        cat(sprintf("%s! majors re-entry NOT filled: %s | %s | no statewide level for %s\n", code, sn, p, h$election))
        next
      }
      v <- dev_slope(h$share, lp, state_share[[p]], unname(sl[[p]]))
      cat(sprintf("%s  majors re-entry FILLED: %s | %s | from %s | old share %.2f | level then %.2f -> now %.2f | value %.2f\n",
                  code, sn, p, h$election, h$share, lp, state_share[[p]], v))
      mat[sn, p] <- v
      rows[[length(rows) + 1L]] <- data.frame(
        seat = sn, party = p, value = v, n = NA_integer_, path = "majors",
        old_election = h$election, old_share = h$share, level_prev = lp,
        level_now = unname(state_share[[p]]), stringsAsFactors = FALSE)
    }
  }
  re <- if (length(rows)) do.call(rbind, rows) else empty
  cat(sprintf("%s  majors re-entry: %d cell(s) filled, %d with no earlier contest left unfilled\n",
              code, nrow(re), n_none))
  attr(mat, "reentry") <- re
  mat
}

#' One-call re-entry prior for a harness
#'
#' Wraps [reentry_fit()], [seat_lean()] and [apply_reentry_prior()] so a harness
#' needs one line rather than six, and so all six harnesses do the same thing.
#' Returns `mat` unchanged, with a message, if the switch is off or anything
#' fails — a harness must never be silently skipped, which is the failure this
#' repo keeps recording.
#'
#' @param mat Seat-by-class share matrix.
#' @param fa,fb Long-form `seat`, `party`, `votes` for the PREVIOUS and TARGET
#'   elections.
#' @param state_share Named projected statewide share per class.
#' @param target Target election label, removed from the fit.
#' @param pairs Every candidate pair for the fit.
#' @param code Log prefix, e.g. `"BV1r"`.
#' @param corpus Candidate-level history for `AUSPOL_REENTRY="majors"`
#'   (`output/candidacies.csv` shape); `NULL` reads that file. Unused otherwise.
#' @return `mat`, with attribute `"reentry"` when applied.
#' @export
reentry_apply_harness <- function(mat, fa, fb, state_share, target, pairs,
                                  code = "RE1", corpus = NULL) {
  mode <- reentry_mode()
  if (identical(mode, "0")) return(mat)
  if (identical(mode, "majors")) {
    fb_dt <- data.table::as.data.table(fb)
    stand <- unique(fb_dt[fb_dt$votes > 0, list(seat, party)])
    return(reentry_majors_fill(mat, stand, state_share, target,
                               corpus = corpus, code = code))
  }
  # time-forward: fitted only on elections before the target
  fit <- tryCatch(reentry_fit(fit_pairs_for(target, pairs)),
                  error = function(e) {
                    cat(sprintf("%s! reentry_fit() FAILED, prior NOT applied: %s
",
                                code, conditionMessage(e))); NULL })
  if (is.null(fit)) return(mat)
  fa <- data.table::as.data.table(fa)
  fb <- data.table::as.data.table(fb)
  a_pcv <- fa[, list(votes = sum(votes)), by = c("seat", "party")]
  a_pcv[, pcv := 100 * votes / sum(votes), by = "seat"]
  stand <- unique(fb[fb$votes > 0, list(seat, party)])
  ln <- seat_lean(a_pcv[, list(seat, party, pcv)],
                  positions = party_positions(exclude = target),
                  standing = stand)
  out <- tryCatch(apply_reentry_prior(mat, stand, fit, ln, state_share),
                  error = function(e) {
                    cat(sprintf("%s! apply_reentry_prior() FAILED: %s
",
                                code, conditionMessage(e))); NULL })
  if (is.null(out)) return(mat)
  re <- attr(out, "reentry")
  cat(sprintf("%s  re-entry prior: %d cell(s) filled%s
", code, nrow(re),
              if (nrow(re)) {
                o <- order(-re$value)
                paste0(" | largest: ", paste(utils::head(sprintf(
                  "%s/%s %.1f", re$seat[o], re$party[o], re$value[o]), 3),
                  collapse = ", "))
              } else ""))
  out
}

#' Every consecutive election pair the corpus holds
#'
#' ONE list, in the package, because this repo has already been bitten by six
#' harnesses each carrying their own copy of a pair list: the Queensland surge
#' list had `sa2026` renamed to `qld2024` in a copy-paste and trained without
#' the election with four One Nation winners for as long as nobody diffed them.
#' A caller removes its own target to stay leave-one-election-out.
#'
#' @return A list of `list(election=, prev=)`.
#' @export
all_election_pairs <- function() {
  list(
    list(election = "fed2007", prev = "fed2004"),
    list(election = "fed2010", prev = "fed2007"),
    list(election = "fed2013", prev = "fed2010"),
    list(election = "fed2016", prev = "fed2013"),
    list(election = "fed2019", prev = "fed2016"),
    list(election = "fed2022", prev = "fed2019"),
    list(election = "fed2025", prev = "fed2022"),
    # vic2010 added 2026-10-13 (coverage program; official VEC 2006 first preferences and
    # distributions). It becomes training data for every later election's time-forward fits.
    list(election = "vic2010", prev = "vic2006"),
    list(election = "vic2014", prev = "vic2010"),
    list(election = "vic2018", prev = "vic2014"),
    list(election = "vic2022", prev = "vic2018"),
    list(election = "vic2026", prev = "vic2022"),
    # nsw2011 added 2026-10-13 (previous election nsw2007, same 93 districts).
    list(election = "nsw2011", prev = "nsw2007"),
    # nsw2015 added 2026-10-13 (coverage program; previous election nsw2011, notional prior on the 2015 boundaries).
    list(election = "nsw2015", prev = "nsw2011"),
    list(election = "nsw2019", prev = "nsw2015"),
    list(election = "nsw2023", prev = "nsw2019"),
    # sa2014 and sa2018 added 2026-10-13 (coverage program; ECSA past-results pages and
    # Wikipedia for 2018, scripts/build_sa_2010_2014_results.R). Each follows a redistribution
    # and is scored on its name-matched districts only. They become training data for every
    # LATER election's time-forward fits, so the pairs dated after 2014-03-15 move.
    list(election = "sa2010",  prev = "sa2006"),
    list(election = "sa2014",  prev = "sa2010"),
    list(election = "sa2018",  prev = "sa2014"),
    # sa2022 added 2026-09-13. Scored by backtest_candidate_sa.R since the
    # candidate-name fix (docs/reviews/sa2022-missing-from-the-model-2026-
    # 09-12.md) but absent from this list -- the fifth place that gap lived.
    # Measured cleanly this time: v6 held fixed (this function feeds
    # split_slope()/re-entry modeling, a mechanism separate from v6's own
    # training), harnesses run once under default flags, no repool/refit in
    # between -- so unlike the first attempt at this same change, the result
    # is not confounded by fit_xgb_primary_v6.R's training-data circularity
    # (docs/reviews/xgb-primary-circularity-2026-09-13.md).
    list(election = "sa2022",  prev = "sa2018"),
    list(election = "sa2026",  prev = "sa2022"),
    list(election = "qld2012", prev = "qld2009"),   # added 2026-10-13 (coverage program)
    list(election = "qld2015", prev = "qld2012"),
    list(election = "qld2017", prev = "qld2015"),
    list(election = "qld2020", prev = "qld2017"),
    list(election = "qld2024", prev = "qld2020"),
    list(election = "wa2001",  prev = "wa1996"),
    list(election = "wa2005",  prev = "wa2001"),
    list(election = "wa2008",  prev = "wa2005"),
    list(election = "wa2013",  prev = "wa2008"),
    list(election = "wa2017",  prev = "wa2013"),
    list(election = "wa2021",  prev = "wa2017"),
    list(election = "wa2025",  prev = "wa2021"),
    # Northern Territory added 2026-10-13 (scripts/backtest_candidate_nt.R; NTEC
    # results via scripts/fetch_results_nt.R). Not scored in forecast mode yet --
    # 2-4 polls per cycle, no fittable trend -- so rebuild_forecasts.sh lists all
    # three in AUSPOL_SKIP_PAIRS, as it does wa2021. Their candidacies still
    # enter every later election's time-forward pooled fits from here on.
    list(election = "nt2016",  prev = "nt2012"),
    list(election = "nt2020",  prev = "nt2016"),
    list(election = "nt2024",  prev = "nt2020"))
}

#' Major-party candidates on the provisional live list, for the majors re-entry carry
#'
#' `AUSPOL_REENTRY="majors"` only ever FILLS a major class (ALP, LNP, GRN) that
#' stands now and skipped the seat last time; it never zeroes anyone. So it can
#' use the provisional candidate list in `output/candidacies.csv` before the full
#' nomination list passes [live_nominations()]'s completeness floor: a missing
#' candidate only means a cell is not filled yet. Narracan 2026 is the case:
#' Labor did not stand in the 2023 supplementary election and the live forecast
#' gave it 4.4% while waiting for nominations to close.
#'
#' @param seats Seat names of the forecast (rownames of the share matrix).
#' @param label Election label in `output/candidacies.csv`.
#' @param classes Classes read from the list.
#' @return `list(standing, reason)`, as [reentry_standing_live()].
#' @export
reentry_standing_provisional <- function(seats, label = "vic2026",
                                         classes = c("ALP", "LNP", "GRN")) {
  f <- out_path("candidacies.csv")
  if (!file.exists(f)) return(list(standing = NULL, reason = "output/candidacies.csv missing"))
  cc <- data.table::fread(f, select = c("election", "seat", "party"), showProgress = FALSE)
  lab <- label
  cc <- cc[cc$election == lab & cc$party %in% classes, ]
  idx <- match(normalise_seat(cc$seat), normalise_seat(seats))
  keep <- !is.na(idx)
  if (!any(keep)) return(list(standing = NULL, reason = sprintf("no %s major-party candidacies in the corpus", lab)))
  list(standing = unique(data.frame(seat = seats[idx[keep]], party = cc$party[keep],
                                    votes = 1, stringsAsFactors = FALSE)),
       reason = sprintf("provisional corpus list, %s only (%d candidacies)", paste(classes, collapse = "/"), sum(keep)))
}

#' Who is standing at a live (not yet held) election, for the re-entry prior
#'
#' The backtest harnesses read the target election's nomination list from the
#' results. A live forecast has no results, so this reads the loaded candidate
#' list through [live_nominations()], which is gated by `AUSPOL_NOM_LIVE`
#' (`0` and `auto` return no list, `1` reads `output/candidacies.csv`, anything
#' else is an error). A caller gets `standing = NULL` plus a reason, never a
#' silently empty list, so "no list yet" cannot be mistaken for "nobody stands".
#'
#' @param seats Seat names of the forecast (rownames of the share matrix).
#' @param label,prior Election labels, as in [live_nominations()].
#' @param ... passed on to [live_nominations()].
#' @return `list(standing, reason)`; `standing` is a `data.frame` of `seat`
#'   (spelled as in `seats`), `party` and `votes` (1), or `NULL`.
#' @export
reentry_standing_live <- function(seats, label = "vic2026", prior = "vic2022", ...) {
  nm <- live_nominations(seats, election = label, prior = prior, ...)
  if (is.null(nm$target)) return(list(standing = NULL, reason = nm$reason))
  tg <- nm$target
  idx <- match(normalise_seat(tg$seat), normalise_seat(seats))
  keep <- !is.na(idx)
  list(standing = data.frame(seat = seats[idx[keep]], party = tg$party[keep],
                             votes = 1, stringsAsFactors = FALSE),
       reason = nm$reason)
}
