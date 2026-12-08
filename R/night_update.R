# ELECTION-NIGHT UPDATE (AUSPOL_NIGHT_REPLAY_FRAC; issue #153, map #148).
#
# The afternoon forecast is the prior. As booths report, each seat's projected final
# first preferences (R/booth_projection.R: booth swings against the previous election,
# applied to the uncounted booths) are combined with the prior cell by cell, precision-
# weighted. The posterior means replace the seat's primaries and the posterior sds replace
# its per-cell spread, so the SAME preference-flow count, simulator and chamber
# aggregation as the published forecast turn them into win probabilities. The statewide
# draws (the cross-seat correlated part) shrink by the share of the night's uncertainty
# already resolved, because the count reveals the statewide swing as well as each seat's.
#
# Off unless AUSPOL_NIGHT_REPLAY_FRAC is set; with it unset nothing here is called.

#' Fraction of the night's vote counted, for a replay (AUSPOL_NIGHT_REPLAY_FRAC)
#' @return `NA` when unset, else a number in \[0, 1\].
#' @export
night_replay_frac <- function() {
  v <- Sys.getenv("AUSPOL_NIGHT_REPLAY_FRAC", "")
  if (!nzchar(v)) return(NA_real_)
  x <- suppressWarnings(as.numeric(v))
  if (!is.finite(x) || x < 0 || x > 1)
    stop("AUSPOL_NIGHT_REPLAY_FRAC must be a number from 0 to 1, not \"", v, "\"", call. = FALSE)
  x
}

#' Per-cell prior sd the simulator would use: level-shaped, overridden where given
#'
#' Mirrors `simulate_seat_contests()`: `a + b * level_mult * sqrt(p(1-p))` (p the share as a
#' fraction), replaced wherever `sd_override` is not `NA`.
#' @param shares Seat x class matrix of first-preference shares (percent).
#' @param level_sd `c(a, b)`.
#' @param level_mult Named per-class multiplier (or `NULL` for 1).
#' @param sd_override Matrix shaped like `shares`, or `NULL`.
#' @export
night_prior_sd <- function(shares, level_sd, level_mult = NULL, sd_override = NULL) {
  if (is.null(level_sd)) stop("night update needs level_sd: there is no per-cell prior spread without it", call. = FALSE)
  cls <- colnames(shares); lm <- rep(1, length(cls))
  if (!is.null(level_mult)) { hit <- match(names(level_mult), cls); lm[hit[!is.na(hit)]] <- as.numeric(level_mult)[!is.na(hit)] }
  p <- pmin(pmax(unname(as.matrix(shares)), 0), 100) / 100
  sd <- level_sd[1L] + level_sd[2L] * matrix(lm, nrow(p), length(cls), byrow = TRUE) * sqrt(p * (1 - p))
  if (!is.null(sd_override)) { so <- as.matrix(sd_override); ok <- !is.na(so); sd[ok] <- so[ok] }
  dimnames(sd) <- dimnames(shares)
  sd
}

# Simulated report order on the night (no order is recorded in the final booth files):
# small ordinary booths first, early-vote centres after the ordinary booths, postals last.
# The same order as dress rehearsals 1 and 2 (docs/plans/election-night-booth-model.md).
# `early = "interleaved"` (issue #160) puts each district's early-vote unit at a random point among its
# ordinary booths (uniform 0.3-1.0 of the way through), as early centres report during the evening rather
# than after every booth; with "last" (the default, byte-identical) the 2022 early lump, about half the
# night vote, is never counted below 100%, so no vote-type gap can ever be measured.
.night_order <- function(Lc, seed, early = c("last", "interleaved")) {
  early <- match.arg(early)
  old <- if (exists(".Random.seed", envir = globalenv())) get(".Random.seed", envir = globalenv()) else NULL
  on.exit(if (is.null(old)) rm(".Random.seed", envir = globalenv()) else assign(".Random.seed", old, envir = globalenv()))
  set.seed(seed)
  ord <- Lc[Lc$booth_type == "ordinary", list(size = sum(v)), by = c("district", "unit")]
  ord[, key := log(size + 1) + stats::rnorm(.N, 0, 0.5)]
  ord <- ord[order(district, key)]
  ord[, pos := seq_len(.N) / .N, by = "district"]
  ear <- unique(Lc[Lc$booth_type == "early", list(district, unit)])
  ear[, pos := if (early == "last") 1.5 else stats::runif(.N, 0.3, 1.0)]
  rbind(ord[, c("district", "unit", "pos")], ear[, c("district", "unit", "pos")],
        unique(Lc[Lc$booth_type == "postal", list(district, unit, pos = 2.0)]))
}

#' Update a seat-by-class share matrix with the booths counted by a fraction of the night
#'
#' @param shares Afternoon prior: seat x class first-preference shares (percent).
#' @param prior_sd Matching per-cell prior sd ([night_prior_sd()]).
#' @param frac Fraction of each seat's night vote (ordinary + early + postal) counted.
#' @param live,ref Booth tables for the election being replayed and the one before it
#'   (`district, booth, booth_type, party, votes`), e.g. `output/booths-vic2022.csv`.
#' @param seed Seed for the simulated report order (restored afterwards).
#' @param gap_k Pooled vote-type gap (issue #160): `NULL` (default) is off and byte-identical to
#'   before. A number `k >= 0` turns it on: for each non-ordinary booth type (early, postal, ...)
#'   and class, the gap between that type's counted swing and the same seat's ordinary swing is
#'   pooled over the seats where the type is counted (weighted by its counted votes) and shrunk by
#'   `n / (n + k)`, `n` those seats; a seat whose own votes of that type are not yet in projects them
#'   at its all-types swing plus the shrunk gap.
#' @param new_sd_mult Multiplier on the projection's sd for a class with no previous-election votes in the
#'   seat (a new candidate); 1 (default) treats it like every other class.
#' @param early Report position of each district's early-vote unit: `"last"` (default) after every
#'   ordinary booth, or `"interleaved"` among them (see `.night_order()`).
#' @param reported Live-feed mode (election-night runner): `NULL` (default) simulates the report order and counts
#'   `frac` of the night. A table `district, unit` of the units that HAVE reported (unit = booth name for an
#'   ordinary booth, else the booth type) counts exactly those; `frac` is then ignored. `live` must still list every
#'   unit of the seat (uncounted ones with any votes, ignored) so the uncounted ones can be projected.
#' @param total Denominator of a seat's counted share: `"table"` (default) is the votes in `live` (right for a replay,
#'   where `live` is the final result); `"projected"` is counted / (counted + the projected size of the uncounted units),
#'   which is all a live feed can know; `"expected"` is `expected[seat]` (enrolment x turnout), with the uncounted units
#'   rescaled to the remainder (see [project_seat_from_booths()]).
#' @param lean Optional upper-house booth lean of the reference election ([night_council_lean()]: `district, unit,
#'   cls, share`, reference-year names). A class with no lower-house votes in a seat last time is then projected from
#'   each booth's lean plus its counted swing, not its unadjusted counted share ([project_seat_from_booths()]).
#'   `NULL` (default) is byte-identical to the previous behaviour.
#' @param early_frac Optional named numeric by seat: the share of each seat's early vote counted so far
#'   ([night_early_frac()]); passed to [project_seat_from_booths()]. `NULL` (default) is byte-identical.
#' @param expected For `total = "expected"`: named numeric, expected final votes per seat (a seat missing or NA falls
#'   back to `"projected"`).
#' @param cand_ref `FALSE` (default, byte-identical): the reference is each class's previous-election votes. For a
#'   candidate in `live` who stood in the same seat in `ref` under a different class (names matched within the seat,
#'   letters only, case-folded): `TRUE` or `"move"` files those previous votes under their CURRENT class instead
#'   (`docs/plans/prereg-night-candidate-ref-2026-11-11.md`, FAILED: the old class loses its history); `"copy"`
#'   keeps them under the old class AND adds them to the current one, with each unit's reference total unchanged
#'   (`docs/plans/prereg-night-candidate-ref-copy-2026-11-11.md`). Needs a `candidate` column in both tables.
#' @param keep_proj `TRUE` adds `proj_detail` to the result: one row per seat and class projected (`seat, cls, proj`
#'   (points), `counted_share, n_units, has_ref, sd_proj, in_prior, prior, prior_sd`), for fitting the projection sd
#'   (`scripts/fit_night_projection_sd.R`). `FALSE` (default) returns the list exactly as before.
#' @param proj_sd `"old"` (default, byte-identical): the projection sd is [booth_projection_sd()]'s rehearsal table, the same
#'   for every class. `"fitted"`: its curve fitted on the three real replayed nights, by class group and projected share
#'   (`booth_projection_sd(method = "fitted")`). It already widens minor and independent cells, so leave `new_sd_mult` at 1 with it.
#' @param booth_reg_k Lane A1 (`docs/plans/prereg-night-lane-a-2026-11-27.md`): `NULL` (default) is byte-identical. A
#'   number `k`: each uncounted ordinary booth's swing depends on its own reference share, the seat's slope partial-pooled
#'   by `n / (n + k)` toward the slope pooled over every seat's counted booths ([project_seat_from_booths()] `booth_reg`).
#' @param type_pool_k Lane A2: `NULL` (default) is byte-identical. A number `k`: each booth type's swing partial-pooled
#'   toward the seat's ordinary-equivalent swing plus that type's pooled gap (`gap_k`); see [project_seat_from_booths()].
#' @param rep_sd Lane A1 sd: `NULL` (default) is byte-identical. `c(a, b)`: the projection sd becomes
#'   `sqrt(sd^2 + unc_frac^2 * (a * rep_dist^2 + b * swing_sd^2 / (n_ord + 1)))` (the diag columns of
#'   [project_seat_from_booths()]).
#' @param booth_reg_all With `booth_reg_k`: `TRUE` applies the booth-share offset to every uncounted unit with a
#'   reference (the early and postal blocks too), not only ordinary booths. `FALSE` (default) is ordinary booths only.
#' @param proj_diag `TRUE` (with `keep_proj`) adds the lane A diag columns (`sd_table, n_ord, swing_sd, rep_dist,
#'   unc_frac`) to `proj_detail`. `FALSE` (default) is byte-identical.
#' @param type_sd Lane D1 (`docs/plans/prereg-night-lane-d-2026-11-28.md`): `NULL` (default) is byte-identical. `"on"` uses
#'   `.NIGHT_TYPE_SD` (`scripts/fit_night_type_sd.R`: per vote type, the spread across seats of the type's swing minus
#'   the ordinary swing, on reference pairs that end before May 2022); one number `k` uses it for every non-ordinary type;
#'   a named numeric by booth type is used as given. Adds [project_seat_from_booths()]'s `type_var` to the projection
#'   variance, so an uncounted early or postal block carries its own uncertainty until it reports.
#' @param proj_tails Lane D2: `"normal"` (default, byte-identical) or `"t"`: combine with a Student-t projection error of
#'   the same variance ([combine_prior_projection_t()], df `.NIGHT_T_DF` from lane C).
#' @param booth_knn Lane F, the per-booth best guess: `NULL` (default, byte-identical) or `list(h, k, size_w, types)`, passed to
#'   [project_seat_from_booths()] (`docs/plans/prereg-night-booth-guess-2026-11-28.md`). Cannot be combined with `booth_reg_k`.
#' @param booth_hist Lane E, booth history: `NULL` (default, byte-identical) or [night_booth_history()]'s table (`district,
#'   unit, cls, h`, keyed to `ref`'s names). Carried onto this year's units through the same booth match as the reference
#'   and passed per seat to [project_seat_from_booths()] (`docs/plans/prereg-night-booth-history-2026-12-01.md`).
#' @return List: `shares` (posterior means, rows renormalised to 100), `sd` (posterior sds),
#'   `counted` (named per-seat share of the final night vote counted), `resolved` (mean over
#'   updated cells of 1 - posterior sd / prior sd), `n_updated` (seats with booths), `units`
#'   (counted units per seat), `type_gap` (the pooled gaps used, or `NULL`), `n_cand_ref` (candidates relabelled
#'   under `cand_ref`, else `NA`).
#' @export
night_booth_update <- function(shares, prior_sd, frac, live, ref, seed = 2022L, gap_k = NULL, early = "last", new_sd_mult = 1,
                               reported = NULL, total = c("table", "projected", "expected"), expected = NULL, lean = NULL,
                               early_frac = NULL, cand_ref = FALSE, keep_proj = FALSE, proj_sd = c("old", "fitted", "max"),
                               booth_reg_k = NULL, type_pool_k = NULL, rep_sd = NULL, proj_diag = FALSE, booth_reg_all = FALSE,
                               type_sd = NULL, proj_tails = c("normal", "t"), booth_knn = NULL, booth_hist = NULL) {
  total <- match.arg(total); proj_sd <- match.arg(proj_sd); proj_tails <- match.arg(proj_tails)
  type_k <- .night_type_sd_k(type_sd)
  if (!is.null(rep_sd)) stopifnot(is.numeric(rep_sd), length(rep_sd) == 2L, all(is.finite(rep_sd)), all(rep_sd >= 0))
  lane_diag <- isTRUE(proj_diag) || !is.null(rep_sd)
  stopifnot(is.numeric(new_sd_mult), length(new_sd_mult) == 1L, new_sd_mult >= 1)
  stopifnot(identical(dim(shares), dim(prior_sd)), is.finite(frac), frac >= 0, frac <= 1)
  if (!is.null(reported)) stopifnot(all(c("district", "unit") %in% names(reported)))
  if (!(isTRUE(cand_ref) || isFALSE(cand_ref) || (is.character(cand_ref) && length(cand_ref) == 1L && cand_ref %in% c("move", "copy"))))
    stop("NX15! cand_ref must be FALSE, TRUE / \"move\" or \"copy\"", call. = FALSE)
  # cand_ref: a candidate who stood in the same seat at the reference election under a DIFFERENT class.
  #   TRUE / "move" (docs/plans/prereg-night-candidate-ref-2026-11-11.md, FAILED): their previous votes are filed under
  #     their current class INSTEAD of the old one, so the old class loses that history (Monash 2025: the new Liberal
  #     had no reference and was projected at 11% against 32%).
  #   "copy" (docs/plans/prereg-night-candidate-ref-copy-2026-11-11.md): the old class keeps them AND the current class
  #     gets them too; a balancing `_COPYADJ` row of minus the copied votes keeps every unit's reference total unchanged
  #     (no live class is ever `_COPYADJ`, so it reaches only the totals).
  ref_mode <- if (isTRUE(cand_ref)) "move" else if (isFALSE(cand_ref)) "off" else cand_ref
  ckey <- function(X) paste(X$district, gsub("[^a-z]", "", tolower(ifelse(is.na(X$candidate), "", X$candidate))), sep = "\r")
  relabel <- NULL; copies <- NULL
  if (ref_mode != "off") {
    if (!"candidate" %in% names(live) || !"candidate" %in% names(ref)) stop("NX15! cand_ref = TRUE needs a `candidate` column in both booth tables", call. = FALSE)
    lv <- data.table::as.data.table(live)[!is.na(candidate) & nzchar(trimws(candidate))]
    now <- unique(data.table::data.table(k = ckey(lv), cls_now = classify_party(lv$party)))
    if (anyDuplicated(now$k)) now <- now[!now$k %in% now$k[duplicated(now$k)]]   # one name, two classes in a seat: leave it alone
    relabel <- now
  }
  n_cand_ref <- NA_integer_
  prep <- function(X, rl = NULL) {
    X <- data.table::as.data.table(X)
    X[is.na(votes), votes := 0]
    X[, cls := classify_party(party)]
    X[, unit := ifelse(booth_type == "ordinary", booth, booth_type)]
    if (!is.null(rl)) {
      i <- match(ckey(X), rl$k); sw <- !is.na(i) & rl$cls_now[pmax(i, 1L)] != X$cls
      n_cand_ref <<- data.table::uniqueN(ckey(X)[sw])
      if (any(sw) && ref_mode == "copy") {
        cp <- X[which(sw)]; data.table::set(cp, NULL, "cls", rl$cls_now[i[sw]])
        copies <<- cp[, list(v = sum(votes)), by = c("district", "unit", "booth_type", "cls")]
      } else if (any(sw)) data.table::set(X, which(sw), "cls", rl$cls_now[i[sw]])
    }
    X[, list(v = sum(votes)), by = c("district", "unit", "booth_type", "cls")]
  }
  Lc <- prep(live); Rc <- prep(ref, relabel)
  M <- match_booth_units(Lc, Rc)
  to_live <- function(X) {
    X <- merge(X, M, by.x = c("district", "unit"), by.y = c("ref_district", "ref_unit"), suffixes = c(".ref", ".live"))
    X[, list(district = district.live, unit = unit.live, booth_type = booth_type.live, cls, v)]
  }
  Rk <- to_live(Rc)
  if (!is.null(copies) && nrow(copies)) {   # "copy": the copies plus their balancing row, after the booth match (so it never sees them)
    ck <- to_live(copies)
    Rk <- data.table::rbindlist(list(Rk, ck, ck[, list(district, unit, booth_type, cls = "_COPYADJ", v = -v)]))
    Rk <- Rk[, list(v = sum(v)), by = c("district", "unit", "booth_type", "cls")]
  }
  # Upper-house booth lean (night_council_lean()), keyed to the reference election's names: moved onto this year's
  # units through the same match as the lower-house reference, so it lines up with Rk.
  Lk <- NULL
  if (!is.null(lean)) {
    ln <- data.table::as.data.table(lean)
    stopifnot(all(c("district", "unit", "cls", "share") %in% names(ln)))
    Lk <- merge(ln, M, by.x = c("district", "unit"), by.y = c("ref_district", "ref_unit"), suffixes = c(".ref", ".live"))
    Lk <- Lk[, list(district = district.live, unit = unit.live, cls, share)]
  }
  # Lane E booth history, keyed to the reference names: onto this year's units through the same match as the reference
  BH <- NULL
  if (!is.null(booth_hist)) {
    bh0 <- data.table::as.data.table(booth_hist)
    stopifnot(all(c("district", "unit", "cls", "h") %in% names(bh0)))
    BH <- merge(bh0, M, by.x = c("district", "unit"), by.y = c("ref_district", "ref_unit"), suffixes = c(".ref", ".live"))
    BH <- BH[, list(h = sum(h)), by = list(district = district.live, unit = unit.live, cls)]
  }
  seq_units <- if (is.null(reported)) .night_order(Lc, seed, early)
  night_total <- Lc[Lc$booth_type %in% c("ordinary", "early", "postal"), list(nt = sum(v)), by = "district"]

  post <- as.matrix(shares); psd <- as.matrix(prior_sd)
  seats <- rownames(post); cls_all <- colnames(post)
  counted <- setNames(rep(0, length(seats)), seats)
  res <- numeric(0); n_up <- 0L; units_by_seat <- list(); fallback_projected <- character(0); proj_total <- numeric(0)
  proj_rows <- list()
  todo <- intersect(seats, unique(Lc$district))
  cd <- if (!is.null(reported)) reported$district; cu <- if (!is.null(reported)) reported$unit
  for (s in todo) {
    ld <- Lc[Lc$district == s]
    if (!is.null(reported)) {           # a LIVE feed says which units have reported; no report order to simulate
      u <- intersect(cu[cd == s], ld$unit)
      if (length(u)) units_by_seat[[s]] <- u
      next
    }
    su <- seq_units[seq_units$district == s][order(pos)]
    su <- merge(su, ld[, list(uv = sum(v)), by = "unit"], by = "unit")[order(pos)]
    nt <- night_total$nt[night_total$district == s]
    su[, cum := cumsum(uv) / nt]
    units <- if (frac >= 1) su$unit else su$unit[su$cum <= frac + 1e-9]
    if (length(units)) units_by_seat[[s]] <- units
  }
  type_gap <- if (is.null(gap_k)) NULL else .night_type_gap(Lc, Rk, units_by_seat, gap_k)
  booth_reg <- if (is.null(booth_reg_k)) NULL else list(k = booth_reg_k, pool = .night_booth_slope(Lc, Rk, units_by_seat), all = isTRUE(booth_reg_all))
  for (s in names(units_by_seat)) {
    ld <- Lc[Lc$district == s]; rd <- Rk[Rk$district == s]
    units <- units_by_seat[[s]]
    if (total == "expected" && !(!is.null(expected) && is.finite(unname(expected[s])) && unname(expected[s]) > 0)) fallback_projected <- c(fallback_projected, s)
    p <- project_seat_from_booths(ld, rd, units, type_gap = type_gap, total = total, expected_total = if (is.null(expected)) NA_real_ else unname(expected[s]),
                                  lean = if (is.null(Lk)) NULL else Lk[Lk$district == s],
                                  early_frac = if (is.null(early_frac) || !s %in% names(early_frac)) NA_real_ else unname(early_frac[s]),
                                  booth_reg = booth_reg, type_pool_k = type_pool_k, diag = lane_diag, type_sd = type_k, booth_knn = booth_knn,
                                  booth_hist = if (is.null(BH)) NULL else BH[BH$district == s, list(unit, cls, h)])
    if (is.null(p) || !nrow(p)) next
    cs <- p$counted_share[1]
    proj_total[s] <- sum(p$projected)
    counted[s] <- cs
    proj <- 100 * p$projected / sum(p$projected)
    names(proj) <- p$cls
    sdj <- if (proj_sd == "old") rep(booth_projection_sd(cs), length(proj)) else
      booth_projection_sd(cs, method = proj_sd, share = unname(proj), cls = names(proj))
    # NEW CANDIDATES (#160): a class with no votes at the previous election in this seat has no booth
    # swing to measure -- the projection carries its counted share forward -- so its projection is held
    # more loosely (new_sd_mult; 1 = as every other class).
    if (new_sd_mult != 1) sdj[!names(proj) %in% unique(rd$cls)] <- sdj[!names(proj) %in% unique(rd$cls)] * new_sd_mult
    # LANE A1 sd (rep_sd = c(a, b)): widen for how unlike the counted units are the ones still to come, and for how much
    # the counted booths' swings disagree, both scaled by the share still to come:
    #   sd^2 = sd_table^2 + (unc_frac^2) * (a * rep_dist^2 + b * swing_sd^2 / (n_ord + 1))
    sd_base <- sdj
    if (!is.null(rep_sd)) {
      ssd <- p$swing_sd; ssd[is.na(ssd)] <- 0
      sdj <- sqrt(sdj^2 + p$unc_frac^2 * (rep_sd[1] * p$rep_dist^2 + rep_sd[2] * ssd^2 / (p$n_ord + 1)))
    }
    # LANE D1 (type_sd): the uncounted early / postal / absent... units' unknown swing against the ordinary booths,
    # shrinking as each type reports (project_seat_from_booths()'s type_var): sd^2 = sd^2 + type_var.
    if (!is.null(type_k)) sdj <- sqrt(sdj^2 + p$type_var)
    j <- match(names(proj), cls_all); ok <- !is.na(j)
    if (isTRUE(keep_proj)) {
      pr <- data.table::data.table(seat = s, cls = names(proj), proj = unname(proj), counted_share = cs,
                                   n_units = length(units), has_ref = names(proj) %in% unique(rd$cls), sd_proj = sdj,
                                   in_prior = ok, prior = ifelse(ok, post[s, pmax(j, 1L)], NA_real_),
                                   prior_sd = ifelse(ok, psd[s, pmax(j, 1L)], NA_real_))
      if (lane_diag)
        pr[, `:=`(sd_table = sd_base, n_ord = p$n_ord, swing_sd = p$swing_sd, rep_dist = p$rep_dist, unc_frac = p$unc_frac)]
      proj_rows[[s]] <- pr
    }
    if (!any(ok)) next
    # A class standing now that the projection does not see (no booth votes) keeps its prior;
    # a class the projection sees that the forecast does not model is left out (rows renormalise).
    # LANE D2 (proj_tails = "t"): Student-t projection error with the same variance as sdj (lane C's df), so a projection
    # far from the prior is down-weighted instead of trusted; "normal" (default) is the normal-normal combine, unchanged.
    cm <- if (proj_tails == "t") combine_prior_projection_t(post[s, j[ok]], proj[ok], psd[s, j[ok]], sdj[ok] * sqrt((.NIGHT_T_DF - 2) / .NIGHT_T_DF), .NIGHT_T_DF) else
      combine_prior_projection(post[s, j[ok]], proj[ok], psd[s, j[ok]], sdj[ok])
    res <- c(res, 1 - cm$sd / psd[s, j[ok]])
    post[s, j[ok]] <- cm$mean; psd[s, j[ok]] <- cm$sd
    post[s, ] <- 100 * post[s, ] / sum(post[s, ])
    n_up <- n_up + 1L
  }
  out <- list(shares = post, sd = psd, counted = counted,
       resolved = if (length(res)) mean(res) else 0, n_updated = n_up, units = units_by_seat, type_gap = type_gap,
       fallback_projected = fallback_projected, proj_total = proj_total, n_cand_ref = n_cand_ref)
  if (isTRUE(keep_proj)) out$proj_detail <- data.table::rbindlist(proj_rows)   # only when asked: the default list is unchanged
  if (!is.null(BH)) out$booth_hist_units <- nrow(unique(BH[, list(district, unit)]))   # lane E: live units given a history (only when on)
  out
}

# Lane D1 constants: k per vote type, sigma_type(class) = k * sqrt(p (1 - p)) points, p the projected share (fraction).
# scripts/fit_night_type_sd.R, 28 Nov 2026, on vic2010->14, vic2014->18, wa2008->13, wa2013->17, wa2017->21 (5,255 type
# gaps over 325 district-pairs; within-pair spread plus between-pair spread of the mean gap). All pairs end before the
# earliest replayed night (fed2022), so no screened night is in its own fit. Inventoried in docs/CONSTANTS.md; refit, do not hand-tune.
.NIGHT_TYPE_SD <- c(absent = 8.739, early = 8.158, marked_as_voted = 236.177, postal = 9.858, provisional = 49.911)
.night_type_sd_k <- function(x) {
  if (is.null(x) || identical(x, "off")) return(NULL)
  if (identical(x, "on")) return(.NIGHT_TYPE_SD)
  if (is.character(x)) x <- suppressWarnings(as.numeric(x))
  if (!is.numeric(x) || !length(x) || any(!is.finite(x)) || any(x < 0))
    stop("NX31! type_sd must be NULL, \"off\", \"on\", one number >= 0 or a named numeric by booth type", call. = FALSE)
  if (is.null(names(x))) { if (length(x) != 1L) stop("NX31! an unnamed type_sd must be one number", call. = FALSE)
    x <- stats::setNames(rep(x, length(.NIGHT_TYPE_SD)), names(.NIGHT_TYPE_SD)) }
  x
}

# Lane A1: slope of a counted ordinary booth's swing on its own reference share, per class, pooled over every seat's
# counted ordinary booths (both demeaned within seat, weighted by this year's booth totals). Only what is counted now.
.night_booth_slope <- function(Lc, Rk, units_by_seat) {
  rows <- list()
  for (s in names(units_by_seat)) {
    u <- units_by_seat[[s]]
    ld <- Lc[Lc$district == s & Lc$unit %in% u & Lc$booth_type == "ordinary"]
    rd <- Rk[Rk$district == s & Rk$unit %in% u & Rk$booth_type == "ordinary"]
    if (!nrow(rd) || !nrow(ld)) next
    lt <- ld[, list(lt = sum(v)), by = "unit"]; rt <- rd[, list(rt = sum(v)), by = "unit"]
    mc <- merge(ld, rd[, list(unit, cls, rv = v)], by = c("unit", "cls"))
    mc <- merge(merge(mc, lt, by = "unit"), rt, by = "unit")
    if (!nrow(mc)) next
    mc[, `:=`(x = rv / pmax(rt, 1), y = v / pmax(lt, 1) - rv / pmax(rt, 1))]
    mc[, `:=`(xc = x - sum(lt * x) / sum(lt), yc = y - sum(lt * y) / sum(lt)), by = "cls"]
    rows[[s]] <- mc[, list(cls, lt, xc, yc)]
  }
  G <- data.table::rbindlist(rows)
  if (!nrow(G)) return(NULL)
  G[, list(beta = if (sum(lt * xc^2) > 1e-10) sum(lt * xc * yc) / sum(lt * xc^2) else 0, n_booths = .N), by = "cls"]
}

# Pooled swing gap of each non-ordinary booth type against ordinary booths, per class, over the
# seats where both are counted, shrunk by n / (n + k). Swings are share-point changes on matched
# units, the same arithmetic as project_seat_from_booths().
.night_type_gap <- function(Lc, Rk, units_by_seat, k) {
  stopifnot(is.numeric(k), length(k) == 1L, k >= 0)
  rows <- list()
  for (s in names(units_by_seat)) {
    u <- units_by_seat[[s]]
    ld <- Lc[Lc$district == s & Lc$unit %in% u]; rd <- Rk[Rk$district == s & Rk$unit %in% u]
    if (!nrow(rd)) next
    lt <- ld[, list(lt = sum(v)), by = "unit"]; rt <- rd[, list(rt = sum(v)), by = "unit"]
    mc <- merge(ld, rd[, list(unit, cls, rv = v)], by = c("unit", "cls"))
    mc <- merge(merge(mc, lt, by = "unit"), rt, by = "unit")
    # SWT, not `sw`: a table named like its own column binds to the COLUMN inside `[` (CLAUDE.md's
    # data.table trap; it failed exactly that way on its first run, 2026-10-28).
    SWT <- mc[, list(sw = sum(v) / sum(lt) - sum(rv) / sum(rt), w = sum(v)), by = c("booth_type", "cls")]
    o <- SWT[SWT$booth_type == "ordinary", list(cls, sw_o = sw)]
    g <- merge(SWT[SWT$booth_type != "ordinary"], o, by = "cls")
    if (nrow(g)) rows[[s]] <- g[, list(seat = s, booth_type, cls, gap = sw - sw_o, w)]
  }
  G <- data.table::rbindlist(rows)
  if (!nrow(G)) return(NULL)
  G[, list(gap = (data.table::uniqueN(seat) / (data.table::uniqueN(seat) + k)) * sum(gap * w) / sum(w),
           n_seats = data.table::uniqueN(seat)), by = c("booth_type", "cls")]
}

#' The VEC's two-candidate count, turned into a projected final 2CP per seat
#'
#' The counted booths are not a random sample of the seat (small booths report first), so their
#' raw 2CP share is biased; tried first on 2026-10-28 and it made the replay WORSE (vic2022 log loss
#' 0.1112 -> 0.1661 at half counted). What the counted booths do measure well is the PREFERENCE FLOW:
#' of the votes for neither of the pair, the share that went to `a`. That flow is applied to the seat's
#' updated first preferences: `share_a = (fp_a + flow * (100 - fp_a - fp_b)) / 100`.
#'
#' @param tcp Booth 2CP rows (`district, booth, vote_type, party_raw, votes`), e.g.
#'   `output/booths/vic2022-booth-tcp.csv`. A unit is the booth for ordinary votes, else the vote type.
#' @param fp Booth first-preference rows for the same election (`district, booth, booth_type, party,
#'   votes`), e.g. `output/booths-vic2022.csv`.
#' @param units Named list: the counted units per seat ([night_booth_update()]'s `units`).
#' @param post Seat x class matrix of updated first preferences (percent).
#' @param cand_level `FALSE` (default, unchanged) or `TRUE` (switch `same_class`, B1): `a` and `b` are each class's
#'   SENIOR candidate (most counted votes in the units with a 2CP), so its other candidates' votes join the others
#'   whose flow is measured, and `fp_a` / `fp_b` are the senior's share (the class's share times the counted senior
#'   fraction). Needs a `candidate` column in `fp`; without one it is the class-level count.
#' @param by_type `NULL` (default, unchanged) or the reference election's booth table (`district, booth_type, party,
#'   votes`; switch `tcp_by_type`, B3): the flow becomes the mix of per-vote-type flows (ordinary, early, postal, ...)
#'   weighted by each type's share of the others' votes at the reference election, a type's gap to the ordinary flow
#'   partial-pooled across the night's seats (`.night_tcp_type_mix()`); columns `flow_class_mix` (the flow before)
#'   and `type_mix` are added.
#' @return data.table `seat, a, b, flow` (share of the others' votes reaching `a`, 0-1), `share_a`
#'   (projected final 2CP share of `a`, 0-1), `raw_share_a` (the RAW counted 2CP share of `a` over `a` + `b` in the counted units, no projection), `votes` (2CP votes counted). Seats with no counted
#'   2CP, not exactly two classes, a class missing from `post`, or no other votes, are absent.
#' @param opv Logical; `TRUE` for Optional Preferential Voting (NSW), where `tv < fv` in a
#'   booth reflects ballot exhaustion rather than a partly-counted unit. Defaults to `FALSE`
#'   (or `TRUE` when `NIGHT_OPV=1` or `isTRUE(attr(tcp, "opv"))`).
#' @export
night_tcp_obs <- function(tcp, fp, units, post, cand_level = FALSE, by_type = NULL, opv = FALSE) {
  opv_on <- isTRUE(opv) || isTRUE(attr(tcp, "opv")) || identical(Sys.getenv("NIGHT_OPV"), "1")
  PT <- list()
  # vote-type labels differ between the two files ("marked as voted" / "marked_as_voted"): one spelling
  .vt <- function(x) gsub("[^a-z]+", "_", tolower(x))
  TT <- data.table::as.data.table(tcp)
  TT[is.na(votes), votes := 0]
  TT[, cls := classify_party(party_raw)]
  TT[, unit := ifelse(vote_type == "ordinary", booth, .vt(vote_type))]
  FF <- data.table::as.data.table(fp)
  FF[is.na(votes), votes := 0]
  FF[, cls := classify_party(party)]
  FF[, unit := ifelse(booth_type == "ordinary", booth, .vt(booth_type))]
  out <- list(); not_used <- character()
  # VOTE-TYPE OFFSETS (30 Nov 2026 7:45pm, Pete: "does it adjust by vote type? ... let the data decide"). Other parties'
  # postal and early voters send preferences differently from the same seat's election-day voters, by pair: tonight
  # postals gave Labor 14 points less in Labor v Liberal seats. Estimated from this count across seats, each pair's
  # offset shrunk toward its type's mean by how much pairs differ (scripts/night_side/what_swung/type_flow_test.R:
  # postal 2CP error 4.96 -> 2.36 points tonight, 1.36 -> 1.20 on 2022's final count; early 2.48 -> 2.22).
  # NIGHT_TCP_TYPE_OFFSET=0 turns it off.
  tofs <- if (identical(Sys.getenv("NIGHT_TCP_TYPE_OFFSET"), "0")) NULL else
    tryCatch(.night_type_offsets(TT, FF, units, FF$booth[FF$booth_type == "ordinary"]), error = function(e) { message("NTO1! vote-type offsets skipped: ", conditionMessage(e)); NULL })
  for (s in intersect(names(units), rownames(post))) {
    u <- units[[s]]
    if (!length(u)) next
    u <- ifelse(u %in% FF$booth[FF$district == s & FF$booth_type == "ordinary"], u, .vt(u))
    x <- TT[TT$district == s & TT$unit %in% u, list(v = sum(votes)), by = "cls"]
    # no usable booth-level 2CP (page never fetched): fall back to the SEAT-LEVEL totals when there are any (10:35pm, 28 Nov)
    seat_only <- FALSE
    if (nrow(x) != 2L || sum(x$v) <= 0) {
      z0 <- .night_tcp_seat_totals(); z0 <- if (is.null(z0)) NULL else z0[[.night_dkey(s)]]
      if (is.null(z0) || z0$votes < 1000 || identical(z0$a, z0$b)) next
      x <- data.table::data.table(cls = c(z0$a, z0$b), v = c(z0$a_share, 1 - z0$a_share) * z0$votes); seat_only <- TRUE
    }
    x <- x[order(cls)]
    x_raw <- x   # the VEC's own counted totals: what the page shows as the raw count (review 30 Nov: the flow block below adjusts x)
    a <- x$cls[1]; b <- x$cls[2]
    if (!all(c(a, b) %in% colnames(post))) next
    # first preferences in the SAME counted units the 2CP covers
    # ELECTION NIGHT 28 Nov 2026, 8:25pm: ONLY units whose two-candidate count has votes. The 2026 pages list every
    # booth on the 2CP page with zeros until its 2CP is counted (and the VEC's 2CP pages froze at 7:48pm while first
    # preferences kept arriving), so `tu` held booths with first preferences but no 2CP votes: fa and rest were too big
    # and the flow to class a came out far too low (0.23 to Labor v the Coalition, 0.36 to the Coalition v One Nation,
    # while the counted 2CP had a 8-13 points ABOVE the model in every pairing).
    tu0 <- TT[TT$district == s & TT$unit %in% u, list(tv = sum(votes)), by = "unit"]
    tu <- tu0$unit[tu0$tv > 0]
    if (seat_only) tu <- unique(FF$unit[FF$district == s & FF$unit %in% u])   # every counted unit: the seat totals are not by booth
    # PARTLY RE-COUNTED UNITS (CPV) vs BALLOT EXHAUSTION (OPV)
    exh_hat <- 0
    tcp_counted_v <- NA_real_; seen_a_v <- NA_real_; cfa_counted_v <- NA_real_; cfb_counted_v <- NA_real_
    if (!seat_only && length(tu)) {
      tt_u <- TT[TT$district == s & TT$unit %in% tu, list(ta = sum(votes[cls == a]), tb = sum(votes[cls == b]), tv = sum(votes)), by = "unit"]
      ff_u <- FF[FF$district == s & FF$unit %in% tu, list(fv = sum(votes)), by = "unit"]
      sc <- merge(tt_u, ff_u, by = "unit"); sc <- sc[sc$tv > 0 & sc$fv > 0]
      if (!opv_on) {
        part <- sc[sc$tv < 0.95 * sc$fv]
        if (nrow(part)) message(sprintf("NTS5 %s: %d unit(s) only partly in the two-candidate count, scaled to their first preferences: %s", s, nrow(part),
                                        paste(sprintf("%s %s of %s", part$unit, format(part$tv, big.mark = ","), format(part$fv, big.mark = ",")), collapse = "; ")))
      }
      fab <- FF[FF$district == s & FF$unit %in% sc$unit, list(fa_u = sum(votes[cls == a]), fb_u = sum(votes[cls == b])), by = "unit"]
      sc <- merge(sc, fab, by = "unit"); sc[, rst_u := fv - fa_u - fb_u]; sc <- sc[sc$rst_u > 0]
      if (nrow(sc)) {
        if (opv_on) {
          # Under OPV (NSW), fv - tv is exhausted ballots (NOT partial counting).
          # Measure live preference flow to a and b separately, plus exhaustion rate among other votes.
          sc[, live_rst := pmax(0, tv - fa_u - fb_u)]
          sc[, exh_u := pmin(1, pmax(0, (fv - tv) / rst_u))]
          sc[, f_u := ifelse(live_rst > 0, (ta - fa_u) / live_rst, 0.5)]
          wu_exh <- sc$rst_u
          exh_hat <- min(0.95, max(0, sum(wu_exh * sc$exh_u) / sum(wu_exh)))
          wu <- sc$live_rst
          fhat <- if (sum(wu) > 0) sum(wu * sc$f_u) / sum(wu) else 0.5
          tcp_counted_v <- sum(sc$fv); seen_a_v <- sum(sc$ta)
          cfa_counted_v <- sum(sc$fa_u); cfb_counted_v <- sum(sc$fb_u)
          # Store effective live-basis totals in x for downstream consistency
          live_tot <- sum(sc$fa_u) + sum(sc$fb_u) + (1 - exh_hat) * sum(sc$rst_u)
          xa <- sum(sc$fa_u) + fhat * (1 - exh_hat) * sum(sc$rst_u)
          x <- data.table::data.table(cls = c(a, b), v = c(xa, max(0, live_tot - xa)))
          tu <- sc$unit
        } else {
          sc[, f_u := (ta / tv - fa_u / fv) / (rst_u / fv)]   # not clamped here: a fully counted unit must give back its exact count (the flow is clamped below)
          wu <- sc$tv * sc$rst_u / sc$fv
          fhat <- sum(wu * sc$f_u) / sum(wu)
          # Exact counted-unit carry (A0): track actual 2CP-counted votes & pro-rated FP per unit
          frac_u <- pmin(1, sc$tv / sc$fv)
          tcp_counted_v <- sum(pmin(sc$tv, sc$fv))
          seen_a_v <- sum(sc$ta)
          cfa_counted_v <- sum(sc$fa_u * frac_u)
          cfb_counted_v <- sum(sc$fb_u * frac_u)
          # vote types: read each unit as an election-day flow (minus its type's offset), then apply the seat's own mix
          # of types among ALL its counted first preferences, attenuated smoothly by 2CP-to-FP coverage so lagging 2CP
          # counts never extrapolate early type offsets onto huge un-2CP-counted blocks.
          if (!is.null(tofs)) {
            pk <- paste(a, b, sep = "|"); ord_b <- FF$booth[FF$district == s & FF$booth_type == "ordinary"]
            dl <- function(ty) { z <- tofs$delta[tofs$delta$pair == pk & tofs$delta$type == ty]; if (nrow(z)) z$delta[1] else 0 }
            sc[, ty := ifelse(unit %in% ord_b, "ordinary", unit)]
            dd <- vapply(sc$ty, function(ty) if (ty == "ordinary") 0 else dl(ty), 0)
            f_ord <- sum(wu * (sc$f_u - dd)) / sum(wu)
            mix <- FF[FF$district == s & FF$unit %in% u, list(rs = sum(votes) - sum(votes[cls == a]) - sum(votes[cls == b])), by = "unit"]
            mix[, ty := ifelse(unit %in% ord_b, "ordinary", unit)]; mix <- mix[mix$rs > 0, list(rs = sum(rs)), by = "ty"]
            if (nrow(mix)) {
              fhat_raw <- f_ord + sum(mix$rs * vapply(mix$ty, function(ty) if (ty == "ordinary") 0 else dl(ty), 0)) / sum(mix$rs)
              fp_all_s <- sum(FF$votes[FF$district == s & FF$unit %in% u])
              cov_2cp <- if (fp_all_s > 0) min(1, sum(sc$tv) / fp_all_s) else 1
              fhat_t <- fhat + cov_2cp * (fhat_raw - fhat)
              if (abs(fhat_t - fhat) > 0.005) message(sprintf("NTO2 %s %s: flow to %s %.3f from the count as it stands, %.3f with each vote type's offset and the seat's own type mix (2CP cover %.0f%%)", s, pk, a, fhat, fhat_t, 100 * cov_2cp))
              fhat <- fhat_t
            }
          }
          xt <- sum(sc$fv); xa <- sum(sc$fa_u) + fhat * sum(sc$rst_u)
          x <- data.table::data.table(cls = c(a, b), v = c(xa, xt - xa))
          tu <- sc$unit
        }
      }
    }
    f <- FF[FF$district == s & FF$unit %in% tu, list(v = sum(votes)), by = "cls"]
    tot <- sum(f$v); fa <- sum(f$v[f$cls == a]); fb <- sum(f$v[f$cls == b])
    # cand_level (same_class, B1): only the class's SENIOR candidate is in the pair; its other candidates' votes join
    # the others, whose flow is what the count measures (Mildura vic2022: two other independents beside Cupper)
    sen_a <- NULL; sen_b <- NULL; ra <- 1; rb <- 1
    if (isTRUE(cand_level) && "candidate" %in% names(FF)) {
      fc <- FF[FF$district == s & FF$unit %in% tu & !is.na(FF$candidate), list(v = sum(votes)), by = c("cls", "candidate")]
      top <- function(k) { z <- fc[fc$cls == k]; if (nrow(z)) z$candidate[which.max(z$v)] else NA_character_ }
      sen_a <- top(a); sen_b <- top(b)
      if (!is.na(sen_a) && fa > 0) { va <- sum(fc$v[fc$cls == a & fc$candidate == sen_a]); ra <- va / fa; fa <- va }
      if (!is.na(sen_b) && fb > 0) { vb <- sum(fc$v[fc$cls == b & fc$candidate == sen_b]); rb <- vb / fb; fb <- vb }
    }
    rest <- tot - fa - fb
    if (rest <= 0) next
    live_rest <- rest * (1 - exh_hat)
    flow <- if (live_rest > 0) min(1, max(0, (x$v[1] - fa) / live_rest)) else 0.5
    # Its standard error from the spread of the flow between counted booths, weighted by their
    # other-party votes: flows differ booth to booth far more than sampling alone implies, and that
    # heterogeneity is what an early count does not pin down. Unbiased weighted form (divides by
    # 1 - sum(w^2)); under 3 booths the spread cannot be measured, so the flow is held loosely (0.25).
    # Review of #161: the biased form gave 0.01 for two equal booths and the flow ~99% weight.
    pb_t <- TT[TT$district == s & TT$unit %in% tu, list(ta = sum(votes[cls == a]), tv = sum(votes)), by = "unit"]
    if (!seat_only && !opv_on) {   # the per-unit spread on the same scaled basis as above (CPV only)
      fvu <- FF[FF$district == s & FF$unit %in% tu, list(fv = sum(votes)), by = "unit"]
      pb_t <- merge(pb_t, fvu, by = "unit"); pb_t[, ta := ifelse(tv > 0, ta / tv * fv, ta)]
    }
    pb_t <- pb_t[, list(unit, ta, tv)]
    pb_f <- if (!is.null(sen_a) && !is.na(sen_a) && !is.na(sen_b)) {
      sa_ <- sen_a; sb_ <- sen_b
      FF[FF$district == s & FF$unit %in% tu, list(fa = sum(votes[cls == a & candidate %in% sa_]), fb = sum(votes[cls == b & candidate %in% sb_]), tot = sum(votes)), by = "unit"]
    } else FF[FF$district == s & FF$unit %in% tu, list(fa = sum(votes[cls == a]), fb = sum(votes[cls == b]), tot = sum(votes)), by = "unit"]
    pbk <- merge(pb_t, pb_f, by = "unit"); pbk[, rst := if (opv_on) pmax(0, tv - fa - fb) else tot - fa - fb]; pbk <- pbk[pbk$rst > 0]
    se <- if (nrow(pbk) >= 3L) {
      fj <- pmin(1, pmax(0, (pbk$ta - pbk$fa) / pbk$rst)); w <- pbk$rst / sum(pbk$rst)
      sqrt(sum(w * (fj - sum(w * fj))^2) * sum(w^2) / max(1 - sum(w^2), 1e-6))
    } else 0.25
    if (!is.null(by_type) && nrow(pbk)) {
      ord_u <- unique(FF$booth[FF$district == s & FF$booth_type == "ordinary"])
      pty <- ifelse(pbk$unit %in% ord_u, "ordinary", pbk$unit)
      PT[[s]] <- data.table::data.table(seat = s, a = a, b = b, vtype = pty, ta = pbk$ta, fa = pbk$fa, rst = pbk$rst)[,
        list(ta = sum(ta), fa = sum(fa), rst = sum(rst)), by = c("seat", "a", "b", "vtype")]
    }
    # ELECTION NIGHT 28 Nov 2026, 10:30pm: SEAT-LEVEL two-candidate totals (the VEC's by-booth 2CP pages have been down
    # since 7:48pm, so the booth-level flow above is frozen on a few hundred votes while the district pages keep
    # counting: Murray Plains was called One Nation 99.5% with the Nationals ahead 50.5-49.5 on 17,007 votes). When
    # NIGHT_TCP_SEAT_TOTALS names a JSON of those totals (check_tcp.py), the seat's pair is the same two classes, the
    # totals hold 1,000+ votes and cover 40%+ of the seat's counted first preferences, the flow is re-read from them:
    # (a's 2CP share - a's first-preference share) / (the others' share), shares over ALL counted units, with a
    # standard error that tightens as the 2CP count covers more of the counted first preferences. Unset: unchanged.
    used_seat <- FALSE
    stt <- .night_tcp_seat_totals()
    if (!is.null(stt) && !is.null(stt[[.night_dkey(s)]])) {
      z <- stt[[.night_dkey(s)]]
      fall <- FF[FF$district == s & FF$unit %in% u, list(v = sum(votes)), by = "cls"]; tall <- sum(fall$v)
      fa_all <- sum(fall$v[fall$cls == a]) * ra; fb_all <- sum(fall$v[fall$cls == b]) * rb; rest_all <- tall - fa_all - fb_all
      cover <- if (tall > 0) z$votes / tall else 0
      # NO COVER CLIFF (30 Nov 6:40pm, Pete: "Surely we should use it?"). Was: used only at 40%+ cover (25%+ with no booth
      # count), a threshold set in a 10:35pm election-night fix and never tested. Now a booth-level count, which matches
      # its own units' first preferences, is preferred whenever it covers more votes; otherwise the seat totals are used at
      # any cover, with a standard error that widens as cover falls (0.046 at 12%, 0.014 at 90%).
      # 'More votes' means 5% more: the by-booth page and the seat total come from the same VEC count, and the booth
      # count is the one matched to its own units, so it wins a near-tie.
      booth_votes <- if (seat_only) 0 else sum(TT$votes[TT$district == s & TT$unit %in% tu])
      if (identical(sort(c(z$a, z$b)), sort(c(a, b))) && z$votes >= 1000 && z$votes > 1.05 * booth_votes && cover <= 1.05 && rest_all > 0) {
        # cover <= 1.05 (review, 29 Nov 3:45am): totals holding MORE votes than the counted first preferences are from
        # a later moment than this snapshot, and the difference in booth mix would be read as flow at the smallest SE
        used_seat <- TRUE
        pa2 <- if (identical(z$a, a)) z$a_share else 1 - z$a_share
        flow <- min(1, max(0, (pa2 - fa_all / tall) / (rest_all / tall)))
        se <- 0.01 + 0.04 * max(0, 1 - min(1, cover))   # 0.027 at 58% cover, 0.014 at 90%
        x <- data.table::data.table(cls = c(a, b), v = c(pa2, 1 - pa2) * z$votes); x_raw <- x
      } else {
        # totals were there and NOT used: say which seat and why (review, 29 Nov 4:40pm; before this the seat fell back
        # to the frozen booth count, or lost its 2CP reading altogether, with nothing in the log)
        why <- if (!identical(sort(c(z$a, z$b)), sort(c(a, b)))) sprintf("pair %s v %s is not the model's %s v %s", z$a, z$b, a, b)
               else if (z$votes < 1000) sprintf("%.0f votes, under 1,000", z$votes)
               else if (cover > 1.05) sprintf("covers %.0f%% of counted first preferences: newer than this snapshot", 100 * cover)
               else if (rest_all <= 0) "no votes for other candidates"
               else sprintf("%s votes, not 5%% more than the booth-level count's %s, which matches its own units", format(z$votes, big.mark = ","), format(booth_votes, big.mark = ","))
        not_used <- c(not_used, sprintf("%s (%s; %s)", s, why, if (seat_only) "no 2CP reading for the seat" else "booth-level count kept"))
      }
    }
    if (seat_only && !used_seat) next   # seat totals too thin to stand in for a booth-level count
    pa <- post[s, a] * ra; pb <- post[s, b] * rb
    proj_live_den <- pa + pb + (1 - exh_hat) * (100 - pa - pb)
    proj_share_a <- if (proj_live_den > 0) (pa + flow * (1 - exh_hat) * (100 - pa - pb)) / proj_live_den else 0.5
    fp_v_s <- sum(FF$votes[FF$district == s & FF$unit %in% tu])
    cfa_s <- ra * sum(FF$votes[FF$district == s & FF$unit %in% tu & FF$cls == a])
    cfb_s <- rb * sum(FF$votes[FF$district == s & FF$unit %in% tu & FF$cls == b])
    out[[s]] <- data.table::data.table(seat = s, a = a, b = b, flow = flow, flow_se = max(se, if (used_seat) 0.01 else 0.02),
                                       exhaust = exh_hat, booths = nrow(pbk),
                                       fp_a = pa, fp_b = pb,
                                       share_a = proj_share_a, raw_share_a = x_raw$v[1] / sum(x_raw$v), votes = sum(x_raw$v),
                                       # first preferences in the counted units (all, and the pair's), for the unseen-votes projection
                                       fp_votes = fp_v_s,
                                       fp_all = sum(FF$votes[FF$district == s & FF$unit %in% u]),   # every counted unit, 2CP or not
                                       # the pair's votes in the 2CP units, on the same footing as fp_a / fp_b (ra, rb: the senior candidate's share of the class under cand_level, else 1)
                                       cfa = cfa_s, cfb = cfb_s,
                                       # Exact 2CP-counted unit totals (A0: keeps un-2CP-counted portion of partly-counted units in unseen)
                                       tcp_counted_votes = if (is.finite(tcp_counted_v) && !used_seat) tcp_counted_v else fp_v_s,
                                       seen_a = if (is.finite(seen_a_v) && !used_seat) seen_a_v else x_raw$v[1],
                                       cfa_counted = if (is.finite(cfa_counted_v) && !used_seat) ra * cfa_counted_v else cfa_s,
                                       cfb_counted = if (is.finite(cfb_counted_v) && !used_seat) rb * cfb_counted_v else cfb_s)
  }
  if (length(not_used)) message(sprintf("NTS2! seat-level two-candidate totals present but NOT used in %d seat(s): %s", length(not_used),
                                        paste(utils::head(not_used, 12), collapse = "; ")), if (length(not_used) > 12) " ..." else "")
  out <- data.table::rbindlist(out)
  if (!is.null(by_type) && length(PT) && nrow(out)) out <- .night_tcp_type_mix(out, data.table::rbindlist(PT), by_type, .vt)
  out
}

# tcp_by_type (B3): the seat's flow as the mix, over vote types, of each type's flow, weighted by the type's share of
# the others' votes at the reference election. A type's flow is the seat's ordinary flow plus a gap: the seat's own
# counted gap partial-pooled toward the night's mean gap for that type (method of moments over the seats counting
# both; tau^2 = spread of gaps less sampling), or the mean gap alone where the type is not yet counted. Every term is
# estimated from the night's counts (no fitted constant). Seats with no counted ordinary booth keep their flow.
.night_tcp_type_mix <- function(out, G, ref, .vt) {
  G <- data.table::copy(G)
  G$flow <- pmin(1, pmax(0, (G$ta - G$fa) / G$rst))
  G$v <- pmax(G$flow * (1 - G$flow), 0.01) / pmax(G$rst, 1)
  O <- G[G$vtype == "ordinary", c("seat", "flow", "v")]; data.table::setnames(O, c("flow", "v"), c("f_ord", "v_ord"))
  X <- merge(G[G$vtype != "ordinary"], O, by = "seat")
  X$gap <- X$flow - X$f_ord; X$vg <- X$v + X$v_ord
  gt <- if (nrow(X)) X[, list(n = .N, tau2 = if (.N >= 2L) max(0, stats::var(gap) - mean(vg)) else 0, mg = mean(gap)), by = "vtype"] else
    data.table::data.table(vtype = character(), n = integer(), tau2 = numeric(), mg = numeric())
  if (nrow(gt)) gt$gbar <- vapply(seq_len(nrow(gt)), function(i) { x <- X[X$vtype == gt$vtype[i]]; w <- 1 / (gt$tau2[i] + x$vg); sum(w * x$gap) / sum(w) }, 0)
  Rf <- data.table::as.data.table(ref)
  rty <- ifelse(Rf$booth_type == "ordinary", "ordinary", .vt(Rf$booth_type)); rcl <- classify_party(Rf$party)
  Rf <- data.table::data.table(seat = Rf$district, vtype = rty, cls = rcl, v = Rf$votes)
  Rf$v[!is.finite(Rf$v)] <- 0
  out$flow_class_mix <- out$flow; out$type_mix <- FALSE
  for (k in seq_len(nrow(out))) {
    s <- out$seat[k]; a <- out$a[k]; b <- out$b[k]
    fo <- O$f_ord[O$seat == s]; if (!length(fo)) next
    rs <- Rf[Rf$seat == s]
    if (!nrow(rs)) next
    wt <- rs[, list(rest = sum(v[!cls %in% c(a, b)])), by = "vtype"]
    wt <- wt[wt$rest > 0]; if (!nrow(wt)) next
    fh <- vapply(wt$vtype, function(t) {
      if (t == "ordinary") return(fo[1])
      gi <- match(t, gt$vtype); gb <- if (is.na(gi)) 0 else gt$gbar[gi]; ta2 <- if (is.na(gi)) 0 else gt$tau2[gi]
      own <- X[X$seat == s & X$vtype == t]
      if (nrow(own)) { w <- if (ta2 > 0) ta2 / (ta2 + own$vg[1]) else 0; fo[1] + w * own$gap[1] + (1 - w) * gb } else fo[1] + gb
    }, 0)
    nf <- min(1, max(0, sum(wt$rest * fh) / sum(wt$rest)))
    out$flow[k] <- nf; out$type_mix[k] <- TRUE
    out$share_a[k] <- (out$fp_a[k] + nf * (100 - out$fp_a[k] - out$fp_b[k])) / 100
  }
  attr(out, "type_gaps") <- gt
  out
}

#' Condition simulated draws on the VEC's two-candidate count
#'
#' For each seat with an observed pair: the draws whose final two are that pair are found;
#' if the pair occurs in fewer than `pair_min` of draws the count is ignored and the seat is
#' flagged (the VEC's pair is probably not the real contest). Otherwise only the PREFERENCE FLOW
#' is updated: each draw's implied flow to `a` (its 2CP share minus `a`'s updated first preference,
#' over the others' share) is combined, precision-weighted, with the flow counted in the booths
#' (`flow`, `flow_se` from [night_tcp_obs()]), and every draw shifts by the change in mean flow
#' times the others' share. The first preferences are not used a second time. Winners, `totals`
#' and `win_prob` are updated for the draws whose winner changes.
#' Replay, vic2022, 1,000 sims: seat log loss 0.1556 -> 0.1146 at 10% counted, 0.1112 -> 0.0970 at 50%
#' (first-preference update alone -> plus this); an earlier version that combined 2CP SHARES made it
#' worse (0.1661), by counting the first preferences twice.
#'
#' Approximation: the draw's credited winner is taken to be its count winner (`tcp_winner`); the
#' per-draw calibration shrink toss (1% at the published setting) is not redone for a changed draw.
#' @param sim Output of [simulate_seat_contests()].
#' @param obs [night_tcp_obs()] output. An optional logical column `pair_evidence`: `FALSE` on a row means its pair is
#'   not the commission's pick of the final two (the seat's two-candidate count was replaced by a three-candidate one),
#'   so `pair_r` and `pair_cal` move no draws onto it for that row; absent or `TRUE` is unchanged.
#' @param pair_min Smallest share of draws with the VEC's pair for its count to be used.
#' @param center `"mean"` (default, unchanged) or `"median"`: which draw the counted flow is lined up
#'   against. `"median"` stops a minority of outlying draws (an unfaded surge) moving every other draw.
#' @param flow_sd_floor Floor on the prior flow sd (the draws' own flow spread is near zero with `flow_sd = 0`).
#'   0.01 (default) is unchanged; 0.065 is the measured between-seat flow error, 2010-2025
#'   (docs/reviews/aec-preference-data-2026-10-30.md), which gives the count most of the weight.
#' @param own_fp `TRUE` reads each draw's implied flow from that draw's OWN first preferences
#'   (`sim$fp_draws`, from `simulate_seat_contests(keep_fp = TRUE)`) instead of the counted ones, and
#'   shifts each draw by its own remainder. With the counted primaries, a draw whose primaries sit far
#'   from the count reads as an impossible flow (Wentworth fed2022 surge draws: 1.05) and skews the
#'   centre. `FALSE` (default) is unchanged. Stops (NX11) if `TRUE` and `sim$fp_draws` is missing.
#' @param pair_r `NULL` (default, unchanged) or the commission's night-pair reliability in (0, 1): the
#'   share of seats whose counted pair turns out to be the real final two. With it set, `pair_min` no
#'   longer applies, and the counted pair is evidence about WHICH two are in the final count: with `p`
#'   the share of draws holding that pair, its posterior is `q = p r / (p r + (1 - p)(1 - r))`, and a
#'   share `(q - p) / (1 - p)` of the other draws (an evenly spaced subset) takes the outcome of a
#'   corrected pair draw (cycled in order). Monash fed2025: the AEC counted Labor v Liberal, the real
#'   final two, while most draws had the independent in it, so the count was thrown away and the seat
#'   ended at independent 0.99 (`docs/plans/prereg-night-pair-trust-2026-11-11.md`).
#' @param pair_cal `NULL` (default, unchanged) or `c(alpha, beta)`: the calibrated version of `pair_r`
#'   (`docs/plans/prereg-night-pair-cal-2026-11-11.md`). The counted pair's probability of being the final two is
#'   `q = plogis(alpha + beta * qlogis(p_s))`, `p_s = (h + 0.5) / (n + 1)` with `h` the draws holding it, so a pair
#'   the model gives almost no draws can still be believed (`beta < 1`: the model's pair share is over-confident;
#'   `beta = 1, alpha = qlogis(r)` is `pair_r`'s rule). The other draws moved onto the pair are BUILT from the count,
#'   not copied: a's share `fp_a + f * rest`, `f` at evenly spaced normal quantiles around the corrected flow (or the
#'   count's own flow when fewer than 2 draws hold the pair) with sd `obs$flow_se` (floored at `flow_sd_floor`).
#'   `pair_min` and the fewer-than-2-draws skip do not apply. Cannot be combined with `pair_r`.
#' @param unseen `NULL` (default: `NIGHT_TCP_UNSEEN=1` turns it on, else off) or `TRUE`/`FALSE`. When on, the votes already
#'   in the two-candidate count keep their own result and only the unseen votes are projected: their first preferences from the
#'   seat's projected final votes less the counted ones (the lean shrunk toward the counted mix, `NIGHT_TCP_UNSEEN_E_SD`, default 0.02,
#'   the relative error in the expected votes), their flow a vote-weighted mix of the counted flow and each draw's pre-election flow.
#'   Needs `obs` columns `counted_frac`, `fp_votes`, `fp_all`, `cfa`, `cfb` (see [night_tcp_obs()]); a seat without them is unchanged.
#'   The draws keep their spread, times `NIGHT_TCP_UNSEEN_SPREAD` (default 1).
#' @param unseen_kappa Pseudo-votes of weight on each draw's pre-election flow in the unseen votes' flow (default
#'   `NIGHT_TCP_UNSEEN_KAPPA`, else 1000: a starting value, not fitted).
#' @return `sim`, updated, with attribute `night_tcp`: one row per observed seat (pair share
#'   of draws, prior and posterior mean of a's share, draws changed, `flag`; with `pair_r` or `pair_cal`, also
#'   `pair_post` (q) and `moved`, the other draws given the counted pair).
#' @export
night_apply_tcp <- function(sim, obs, pair_min = 0.2, center = c("mean", "median"), flow_sd_floor = 0.01, own_fp = FALSE,
                            pair_r = NULL, pair_cal = NULL, unseen = NULL, unseen_kappa = NULL) {
  center <- match.arg(center)
  # UNSEEN-VOTES PROJECTION (2 Dec 2026, Pete: "we only have to predict the flow for the remaining 17%"). Off unless
  # unseen = TRUE or NIGHT_TCP_UNSEEN=1. The counted votes keep their own two-candidate result; only the votes still to
  # come are projected: their first preferences from each draw (so the unseen booths' lean away from each party), their
  # flow a vote-weighted mix of the flow counted so far (weight: the other-party votes counted) and the draw's
  # pre-election flow (weight: unseen_kappa pseudo-votes, NIGHT_TCP_UNSEEN_KAPPA, default 1000: a starting value, not fitted).
  if (is.null(unseen)) unseen <- identical(Sys.getenv("NIGHT_TCP_UNSEEN"), "1")
  e_sd <- suppressWarnings(as.numeric(Sys.getenv("NIGHT_TCP_UNSEEN_E_SD", "0.02"))); if (!is.finite(e_sd) || e_sd < 0) e_sd <- 0.02
  sp_k <- suppressWarnings(as.numeric(Sys.getenv("NIGHT_TCP_UNSEEN_SPREAD", "1"))); if (!is.finite(sp_k) || sp_k < 0) sp_k <- 1
  flow_tau2 <- suppressWarnings(as.numeric(Sys.getenv("NIGHT_TCP_FLOW_TAU2", "0.028"))); if (!is.finite(flow_tau2) || flow_tau2 < 0) flow_tau2 <- 0.028
  # NIGHT_TCP_LATE_SPREAD="tau,u_min,p_corr" (e.g. "0.055,0.02,0.0167"): the late-count spread, see the unseen block. Unset = off.
  late <- NULL; ls_env <- Sys.getenv("NIGHT_TCP_LATE_SPREAD")
  if (nzchar(ls_env)) {
    late <- suppressWarnings(as.numeric(strsplit(ls_env, ",", fixed = TRUE)[[1]]))
    if (length(late) != 3L || !all(is.finite(late)) || late[1] <= 0 || late[2] < 0 || late[2] >= 0.5 || late[3] < 0 || late[3] > 0.5)
      stop("NX34! NIGHT_TCP_LATE_SPREAD must be \"tau,u_min,p_corr\" (tau > 0, 0 <= u_min < 0.5, 0 <= p_corr <= 0.5), got ", ls_env, call. = FALSE)
  }
  if (is.null(unseen_kappa)) { unseen_kappa <- suppressWarnings(as.numeric(Sys.getenv("NIGHT_TCP_UNSEEN_KAPPA", "1000"))); if (!is.finite(unseen_kappa) || unseen_kappa < 0) unseen_kappa <- 1000 }
  if (!is.null(pair_r) && (!is.numeric(pair_r) || length(pair_r) != 1L || !is.finite(pair_r) || pair_r <= 0 || pair_r >= 1))
    stop("NX12! pair_r must be NULL or one number strictly between 0 and 1 (got ", paste(format(pair_r), collapse = ", "), ")", call. = FALSE)
  if (!is.null(pair_cal) && (!is.numeric(pair_cal) || length(pair_cal) != 2L || !all(is.finite(pair_cal))))
    stop("NX14! pair_cal must be NULL or c(alpha, beta), two finite numbers (got ", paste(format(pair_cal), collapse = ", "), ")", call. = FALSE)
  if (!is.null(pair_r) && !is.null(pair_cal)) stop("NX14! set pair_r or pair_cal, not both", call. = FALSE)
  if (isTRUE(own_fp) && is.null(sim$fp_draws))
    stop("NX11! own_fp = TRUE needs sim$fp_draws: simulate with keep_fp = TRUE", call. = FALSE)
  if (is.null(obs) || !nrow(obs)) return(sim)
  seats <- colnames(sim$tcp_winner)
  if (is.null(seats)) stop("NX5! sim$tcp_winner has no seat names: cannot match the VEC's 2CP to seats", call. = FALSE)
  n <- nrow(sim$tcp_winner); parties <- colnames(sim$totals)
  wp <- sim$win_prob; rep <- list()
  # Move draws `rows` of seat column j from count winners oldW to newW: totals (only where the old party holds
  # a seat in that draw: after the shrink toss the credited winner can differ from the count winner, and an
  # unmatched increment would double count) and win_prob (renormalised to the seat's total before the move).
  move_draws <- function(rows, oldW, newW, s) {
    ch <- which(newW != oldW)
    for (d in ch) {
      i_old <- match(oldW[d], parties); i_new <- match(newW[d], parties); r <- rows[d]
      if (is.na(i_old) || is.na(i_new)) stop("NX13! party ", oldW[d], " or ", newW[d], " not in sim$totals (seat ", s, ", draw ", rows[d], ")", call. = FALSE)
      if (sim$totals[r, i_old] > 0) {
        sim$totals[r, i_old] <<- sim$totals[r, i_old] - 1L
        sim$totals[r, i_new] <<- sim$totals[r, i_new] + 1L
      }
    }
    if (length(ch)) {
      delta <- table(factor(newW[ch], parties)) - table(factor(oldW[ch], parties))
      tot_before <- sum(wp$prob[wp$seat == s])
      for (p in parties[delta != 0]) {
        row <- which(wp$seat == s & wp$party == p)
        if (length(row)) wp$prob[row] <<- max(0, wp$prob[row] + delta[[p]] / n)
        else wp <<- rbind(wp, data.frame(seat = s, party = p, prob = max(0, delta[[p]] / n), stringsAsFactors = FALSE))
      }
      # The deltas move COUNT winners, but win_prob counts the CREDITED winner, which the shrink toss can make differ;
      # a flip into a party already credited in that draw (or out of one that was not) left the seat summing above 1
      # (Finniss sa2026 replay, 1.003; review 2026-10-30). Keep the seat's total where it was.
      rows_s <- which(wp$seat == s); tot_after <- sum(wp$prob[rows_s])
      if (tot_after > 0) wp$prob[rows_s] <<- wp$prob[rows_s] * tot_before / tot_after
    }
    length(ch)
  }
  # pair_cal: give a share (q - p)/(1 - p) of the draws NOT holding the counted pair that pair as their final two,
  # with a's share built from the count (fp_a + flow * rest), the flow at evenly spaced normal quantiles of
  # N(fmu, flow_se) so no random numbers are drawn. q <= p moves nothing (v2 never takes draws OFF the pair).
  build_pair_draws <- function(hit, q, p, fmu, s, j, a, b, k, rest) {
    none <- list(changed = 0L, moved = 0L)
    if (!is.finite(q) || !is.finite(fmu) || q <= p || length(hit) >= n) return(none)
    oth <- setdiff(seq_len(n), hit)
    n_mv <- as.integer(round(length(oth) * (q - p) / (1 - p)))
    if (n_mv <= 0L) return(none)
    mv <- oth[unique(round(seq(1, length(oth), length.out = n_mv)))]
    fsd <- obs$flow_se[k]; if (!is.finite(fsd)) fsd <- 0; fsd <- max(fsd, flow_sd_floor)
    # quantiles in a fixed per-seat order (a sine hash of draw rank and seat column, no RNG): in index order every
    # seat would give its lowest flow to the same draws, tying the moved draws' outcomes across seats (review 11 Nov)
    perm <- order((sin(seq_along(mv) * 12.9898 + j * 78.233) * 43758.5453) %% 1)
    f <- fmu + fsd * stats::qnorm((perm - 0.5) / length(mv))
    sa <- pmin(1, pmax(0, obs$fp_a[k] / 100 + f * rest))
    newW <- ifelse(sa > 0.5, a, b); oldW <- sim$tcp_winner[mv, j]
    ch <- move_draws(mv, oldW, newW, s)
    sim$tcp_winner[mv, j] <<- newW
    sim$tcp_runnerup[mv, j] <<- ifelse(newW == a, b, a)
    sim$tcp_share[mv, j] <<- ifelse(newW == a, sa, 1 - sa)
    list(changed = ch, moved = length(mv))
  }
  for (k in seq_len(nrow(obs))) {
    s <- obs$seat[k]; a <- obs$a[k]; b <- obs$b[k]
    raw_k <- if ("raw_share_a" %in% names(obs)) obs$raw_share_a[k] else NA_real_   # raw counted 2CP share of a, not the flow projection
    j <- match(s, seats); if (is.na(j)) next
    W <- sim$tcp_winner[, j]; R <- sim$tcp_runnerup[, j]
    hit <- which((W == a & R == b) | (W == b & R == a))
    frac_pair <- length(hit) / n
    # obs$pair_evidence FALSE (a seat whose two-candidate count the commission replaced with a three-candidate one,
    # night_run_update): the pair is not the commission's pick of the final two, so pair_r / pair_cal move no draws onto
    # it and the pair_min rule applies; the counted flow still updates the draws that hold the pair
    pe_k <- !("pair_evidence" %in% names(obs)) || !isFALSE(obs$pair_evidence[k])
    pair_r_k <- if (pe_k) pair_r else NULL
    cal_on <- !is.null(pair_cal) && pe_k
    if (cal_on && length(hit) < 2L) {
      # pair_cal: too few pair draws to correct, so build the pair's draws from the count alone
      q <- stats::plogis(pair_cal[1] + pair_cal[2] * stats::qlogis((length(hit) + 0.5) / (n + 1)))
      rest <- (100 - obs$fp_a[k] - obs$fp_b[k]) / 100; if (!is.finite(rest) || rest <= 0.005) rest <- 0.005
      mv_out <- build_pair_draws(hit, q, frac_pair, obs$flow[k], s, j, a, b, k, rest)
      rep[[k]] <- data.table::data.table(seat = s, a = a, b = b, pair_share = frac_pair, prior_a = NA_real_,
                                         post_a = NA_real_, obs_a = obs$share_a[k], raw_a = raw_k, changed = mv_out$changed,
                                         flag = FALSE, pair_post = q, moved = mv_out$moved)
      next
    }
    if ((!cal_on && is.null(pair_r_k) && frac_pair < pair_min) || length(hit) < 2L) {
      rep[[k]] <- data.table::data.table(seat = s, a = a, b = b, pair_share = frac_pair, prior_a = NA_real_,
                                         post_a = NA_real_, obs_a = obs$share_a[k], raw_a = raw_k, changed = 0L, flag = TRUE)
      next
    }
    sh <- sim$tcp_share[hit, j]
    pa <- ifelse(W[hit] == a, sh, 1 - sh)                      # a's share of the pair, 0-1
    pm <- mean(pa)
    # FLOW ONLY. The draws already carry the updated first preferences, so the count's evidence on
    # those must not be used twice: the 2CP updates the preference FLOW, and every draw shifts by
    # the change in flow times the other parties' share. (Combining 2CP shares directly double-
    # counted the first preferences and over-sharpened close seats: Mornington 0.69 -> 0.04.)
    exh_k <- if ("exhaust" %in% names(obs) && is.finite(obs$exhaust[k])) max(0, min(0.95, obs$exhaust[k])) else 0
    if (isTRUE(own_fp)) {
      # each draw's own primaries: its implied flow and its own remainder (not the count's)
      fa <- sim$fp_draws[hit, j, a] / 100; fb <- sim$fp_draws[hit, j, b] / 100
      rest <- pmax(0.005, 1 - fa - fb); rest[!is.finite(rest)] <- 0.005
      live_rest <- pmax(0.002, (1 - exh_k) * rest)
      live_den <- pmax(0.01, fa + fb + live_rest)
      fi <- (pa * live_den - fa) / live_rest
    } else {
      rest <- (100 - obs$fp_a[k] - obs$fp_b[k]) / 100
      if (!is.finite(rest) || rest <= 0.005) rest <- 0.005
      live_rest <- pmax(0.002, (1 - exh_k) * rest)
      live_den <- pmax(0.01, (obs$fp_a[k] + obs$fp_b[k]) / 100 + live_rest)
      fi <- (pa * live_den - obs$fp_a[k] / 100) / live_rest                   # each draw's implied live flow to a
    }
    fm <- if (center == "median") stats::median(fi) else mean(fi); fsd <- max(stats::sd(fi), flow_sd_floor)
    if (flow_tau2 > 0) fsd <- sqrt(fsd^2 + flow_tau2 * 100 / (100 + length(hit)))
    cm <- combine_prior_projection(fm, obs$flow[k], fsd, obs$flow_se[k])
    flow_post <- cm$mean                                        # kept for pair_cal: cm is overwritten below
    na <- pmin(1, pmax(0, pa + (cm$mean - fm) * (live_rest / live_den)))
    if (isTRUE(unseen) && all(c("counted_frac", "fp_votes", "fp_all", "cfa", "cfb") %in% names(obs))) {
      # Exact counted-unit carry (A0): when tcp_counted_votes is present and NIGHT_TCP_UNSEEN_EXACT != "0",
      # partly-2CP-counted units carry only their actual 2CP-counted fraction into seen, leaving the rest in unseen.
      use_exact_a0 <- !identical(Sys.getenv("NIGHT_TCP_UNSEEN_EXACT", "1"), "0") &&
        all(c("tcp_counted_votes", "cfa_counted", "cfb_counted") %in% names(obs)) &&
        is.finite(obs$tcp_counted_votes[k]) && obs$tcp_counted_votes[k] > 0
      tall_k <- if (use_exact_a0) obs$tcp_counted_votes[k] else obs$fp_votes[k]
      cfa_k <- if (use_exact_a0) obs$cfa_counted[k] else obs$cfa[k]
      cfb_k <- if (use_exact_a0) obs$cfb_counted[k] else obs$cfb[k]
      E_k <- obs$fp_all[k] / obs$counted_frac[k]; cfr <- tall_k / E_k
      # LATE SPREAD (late = c(tau, u_min, p_corr), NIGHT_TCP_LATE_SPREAD): a seat is never read as more than 1 - u_min counted
      # (Prahran, 6 Dec: 39,711 votes in the count against 39,836 expected, with postal and absent votes still to come), so
      # a seat at or past its expected total still projects its last votes here.
      # obs$unseen_known ([night_unseen_known()]: the VEC's early votes taken and postal votes returned less those counted,
      # plus last time's absent and provisional votes less those counted) is a floor on the unseen votes, with the votes
      # counted on first preferences but not yet in the two-candidate count.
      if (!is.null(late) && is.finite(cfr) && is.finite(tall_k) && tall_k > 0) {
        uk <- if ("unseen_known" %in% names(obs)) obs$unseen_known[k] else NA_real_
        if (is.finite(uk)) { E_k <- tall_k + max(E_k - tall_k, uk + max(0, obs$fp_all[k] - tall_k)); cfr <- tall_k / E_k }
        if (cfr > 1 - late[2]) { cfr <- 1 - late[2]; E_k <- tall_k / cfr }
      }
      if (all(is.finite(c(cfr, E_k, tall_k, cfa_k, cfb_k, raw_k, obs$flow[k]))) && cfr > 0.05 && cfr < 0.999 && tall_k > 0) {
        U_k <- E_k - tall_k
        # the draws' own first preferences when kept (own_fp), else the seat's projected final first preferences
        fa_u <- if (isTRUE(own_fp)) fa else obs$fp_a[k] / 100; fb_u <- if (isTRUE(own_fp)) fb else obs$fp_b[k] / 100
        # The unseen votes' first preferences are the seat's projected final votes minus the votes already counted: a
        # difference of two big numbers whose error is the error in E (Benambra, 2 Dec: projected final Independent votes
        # 12,479 against 12,725 already counted gave the 2,142 unseen votes ZERO Independent first preferences and the
        # Liberals the seat). So the lean away from the counted mix is SHRUNK toward no lean: weight
        # (prior sd of the lean)^2 / (that + (error in E)^2), prior sd 25% of the unseen votes, error in E
        # NIGHT_TCP_UNSEEN_E_SD (default 2%) of E.
        w_l <- (0.25 * U_k)^2 / ((0.25 * U_k)^2 + (e_sd * E_k)^2)
        ca_s <- cfa_k / tall_k; cb_s <- cfb_k / tall_k
        ua <- pmax(0, U_k * ca_s + w_l * (fa_u * E_k - cfa_k - U_k * ca_s))
        ub <- pmax(0, U_k * cb_s + w_l * (fb_u * E_k - cfb_k - U_k * cb_s))   # first preferences of the unseen votes
        ru <- pmax(0, U_k - ua - ub)
        ua <- rep_len(ua, length(fi)); ub <- rep_len(ub, length(fi)); ru <- rep_len(ru, length(fi))
        ru_live <- (1 - exh_k) * ru
        den <- ua + ub + ru_live   # live (non-exhausted) unseen two-candidate votes per draw
        nc <- max(0, (tall_k - cfa_k - cfb_k) * (1 - exh_k))                    # live other-party votes whose preferences are counted
        f_u <- (nc * obs$flow[k] + unseen_kappa * fi) / (nc + unseen_kappa)     # counted flow and the draw's own prior flow
        su <- ifelse(den > 0, (ua + f_u * ru_live) / den, raw_k)
        cfr_live <- if (exh_k > 0 && is.finite(obs$votes[k]) && obs$votes[k] > 0) obs$votes[k] / (obs$votes[k] + den) else cfr
        na_u <- pmin(1, pmax(0, cfr_live * raw_k + (1 - cfr_live) * su))         # counted votes keep their own result
        if (any(!is.finite(na_u))) message(sprintf("NTU1! %s: %d of %d draws had no unseen-votes share (kept the blended-flow share for them)", s, sum(!is.finite(na_u)), length(na_u)))
        na_u <- ifelse(is.finite(na_u), na_u, na)
        if (s %in% strsplit(Sys.getenv("NIGHT_TRACE_SEAT"), ";", fixed = TRUE)[[1]]) message(sprintf(
          "NTT2 %s unseen: counted fp votes %.0f of expected %.0f (%.1f%%); counted %s %.0f / %s %.0f; unseen %.0f votes, first preferences %s %.0f / %s %.0f, other %.0f; counted others %.0f; unseen flow %.4f; unseen share of %s %.4f; raw counted %.4f",
          s, tall_k, E_k, 100 * cfr, a, cfa_k, b, cfb_k, U_k, a, mean(ua), b, mean(ub), mean(ru), nc, mean(f_u), a, mean(su), raw_k))
        # The MEAN moves to the unseen-votes projection; the draws keep the spread they had (the old rule's calibrated
        # spread, times unseen_spread, NIGHT_TCP_UNSEEN_SPREAD, default 1). First run with the spread dropped (all draws of a
        # seat on one blended flow) put St Albans at 0.999 and Prahran at 0.997 from 0.52 and 0.68: far too sure.
        # LATE SPREAD: the counted votes are fixed, so the spread left is the unseen votes' share times how many there are:
        # sd (1 - cfr) * tau, never wider than the draws already are. tau 0.055 is measured (C:/night28/trace_ag/late2.py,
        # 33 archived VEC snapshots 28 Nov - 6 Dec 2026, 83 seats): the later votes' two-candidate share sat 4.6-5.7 points
        # (rms) from the share counted at the time at every counted level from 50% up, and the share moved 0.92 points after
        # 80-90% counted, 0.39 after 90-95%, 0.24 after 95-98%, against the draws' fixed ~1.2. One seat in 60 moved 4 points
        # after 98% (Narracan, a count correction), so one draw in round(1 / p_corr) keeps its full spread.
        dev <- na - mean(na); sc <- rep(1, length(dev))
        if (!is.null(late)) {
          sdd <- stats::sd(dev); tgt <- (1 - cfr) * late[1]
          if (is.finite(sdd) && sdd > 0) sc <- rep(min(1, tgt / sdd), length(dev))
          if (late[3] > 0) sc[(seq_along(dev) + j) %% max(1L, as.integer(round(1 / late[3]))) == 0L] <- 1
          if (s %in% strsplit(Sys.getenv("NIGHT_TRACE_SEAT"), ";", fixed = TRUE)[[1]]) message(sprintf(
            "NTT3 %s late spread: %.0f votes unseen, counted share %.4f, draws' sd %.4f, target sd %.4f, %d of %d draws keep the full spread",
            s, U_k, cfr, sdd, tgt, sum(sc == 1 & tgt < sdd), length(sc)))
        }
        na <- pmin(1, pmax(0, mean(na_u) + sp_k * sc * dev))
      }
    }
    cm <- list(mean = mean(na))
    newW <- ifelse(na > 0.5, a, b); oldW <- W[hit]
    n_ch <- move_draws(hit, oldW, newW, s)
    sim$tcp_winner[hit, j] <- newW
    sim$tcp_runnerup[hit, j] <- ifelse(newW == a, b, a)
    sim$tcp_share[hit, j] <- ifelse(newW == a, na, 1 - na)
    q <- NA_real_; n_mv <- 0L
    if (cal_on && length(hit) < n) {
      q <- stats::plogis(pair_cal[1] + pair_cal[2] * stats::qlogis((length(hit) + 0.5) / (n + 1)))
      rest_c <- (100 - obs$fp_a[k] - obs$fp_b[k]) / 100; if (!is.finite(rest_c) || rest_c <= 0.005) rest_c <- 0.005
      mv_out <- build_pair_draws(hit, q, frac_pair, flow_post, s, j, a, b, k, rest_c)
      n_ch <- n_ch + mv_out$changed; n_mv <- mv_out$moved
    }
    if (!is.null(pair_r_k) && length(hit) < n) {
      # The counted pair is evidence about which two are in the final count (pair right in ~95% of seats).
      q <- frac_pair * pair_r / (frac_pair * pair_r + (1 - frac_pair) * (1 - pair_r))
      oth <- setdiff(seq_len(n), hit)
      n_mv <- as.integer(round(length(oth) * (q - frac_pair) / (1 - frac_pair)))
      if (n_mv > 0L) {
        mv <- oth[unique(round(seq(1, length(oth), length.out = n_mv)))]
        donor <- hit[(seq_along(mv) - 1L) %% length(hit) + 1L]
        oldM <- sim$tcp_winner[mv, j]; newM <- sim$tcp_winner[donor, j]
        n_ch <- n_ch + move_draws(mv, oldM, newM, s)
        sim$tcp_winner[mv, j] <- newM
        sim$tcp_runnerup[mv, j] <- sim$tcp_runnerup[donor, j]
        sim$tcp_share[mv, j] <- sim$tcp_share[donor, j]
        n_mv <- length(mv)
      }
    }
    rep[[k]] <- data.table::data.table(seat = s, a = a, b = b, pair_share = frac_pair, prior_a = pm,
                                       post_a = cm$mean, obs_a = obs$share_a[k], raw_a = raw_k, changed = n_ch, flag = FALSE)
    if (!is.null(pair_r) || !is.null(pair_cal)) rep[[k]][, `:=`(pair_post = q, moved = n_mv)]
    # NIGHT_TRACE_SEAT=<seat>: print this seat's numbers (2 Dec 2026, the St Albans 52.9% count v 50.0% model question).
    # Read-only; unset by default.
    if (s %in% strsplit(Sys.getenv("NIGHT_TRACE_SEAT"), ";", fixed = TRUE)[[1]]) message(sprintf(
      "NTT1 %s %s v %s: pair draws %d of %d; draws' prior share of %s %.4f, implied prior flow %.4f (sd %.4f); counted flow %.4f (se %.4f); combined flow %.4f; first preferences %.2f / %.2f; count-based share %.4f; raw counted share %.4f; final mean share of the pair draws %.4f",
      s, a, b, length(hit), n, a, pm, fm, fsd, obs$flow[k], obs$flow_se[k], flow_post, obs$fp_a[k], obs$fp_b[k], obs$share_a[k], raw_k, cm$mean))
  }
  sim$win_prob <- wp[wp$prob > 0, ]
  attr(sim, "night_tcp") <- data.table::rbindlist(rep, fill = TRUE)
  sim
}

#' Fade each seat's pre-election surge hazard by the share of its vote counted
#'
#' The surge is a pre-election chance of an insurgent jump; once a seat's vote is counted the jump is
#' either in the count or it did not happen, so the hazard is multiplied by `1 - counted`. Unfaded, it
#' fired at 97% counted in Wentworth fed2022 (305 of 1,000 draws +36 points; review 2026-10-30).
#' @param surge_h Surge hazard: length 1, one per seat in `seats` order, or named by seat.
#' @param counted Named numeric, share of each seat's vote counted (0-1); seats absent count as 0.
#' @param seats Seat names in the order the simulation uses.
#' @return A named numeric hazard per seat.
#' @export
night_surge_fade <- function(surge_h, counted, seats) {
  h <- if (!is.null(names(surge_h))) unname(surge_h[seats])
       else if (length(surge_h) == 1L) rep(unname(surge_h), length(seats))
       else if (length(surge_h) == length(seats)) unname(surge_h)
       else stop("NX10! surge_h must be length 1, one per seat, or named by seat", call. = FALSE)
  if (anyNA(h)) stop("NX10! surge_h has no value for ", sum(is.na(h)), " seat(s)", call. = FALSE)
  cs <- unname(counted[seats]); cs[is.na(cs)] <- 0
  stats::setNames(h * (1 - pmin(1, pmax(0, cs))), seats)
}

#' Shrink statewide draws around their own centre
#' @param draws `n_sims` x parties matrix (or `NULL`, returned as is).
#' @param keep Share of the spread kept, in \[0, 1\].
#' @export
night_shrink_draws <- function(draws, keep) {
  if (is.null(draws)) return(NULL)
  stopifnot(is.finite(keep), keep >= 0, keep <= 1)
  ctr <- colMeans(draws)
  out <- sweep(sweep(draws, 2L, ctr) * keep, 2L, ctr, `+`)
  dimnames(out) <- dimnames(draws)
  out
}

#' Lane A switches from night-script flags
#'
#' Turns the strings of `--booth-reg=<k>`, `--booth-reg-all=1`, `--type-pool=<k>` and `--rep-sd=<a>,<b>` into the
#' `lane_a` list [night_run_update()] passes to [night_booth_update()] (`docs/plans/prereg-night-lane-a-2026-11-27.md`).
#' Every flag absent gives `NULL`, the run without lane A.
#' Lane D adds `--type-sd=<on|off|k>` (`type_sd`, D1) and `--proj-tails=<normal|t>` (`proj_tails`, D2;
#' `docs/plans/prereg-night-lane-d-2026-11-28.md`); `off` and `normal` add nothing.
#' Lane F adds `--booth-knn=h,k,size_w,types` (`booth_knn`, e.g. `10,1,10,1`; `docs/plans/prereg-night-booth-guess-2026-11-28.md`);
#' `off` adds nothing.
#' @param booth_reg,booth_reg_all,type_pool,rep_sd,type_sd,proj_tails,booth_knn Flag values as strings, or `NULL` when not given.
#' @return `NULL` or a named list.
#' @export
night_lane_a_args <- function(booth_reg = NULL, booth_reg_all = NULL, type_pool = NULL, rep_sd = NULL, type_sd = NULL, proj_tails = NULL, booth_knn = NULL) {
  num1 <- function(x, nm) { v <- suppressWarnings(as.numeric(x)); if (length(v) != 1L || !is.finite(v) || v < 0) stop("NX30! --", nm, " must be one number >= 0", call. = FALSE); v }
  out <- list()
  if (!is.null(booth_reg)) out$booth_reg_k <- num1(booth_reg, "booth-reg")
  if (identical(booth_reg_all, "1")) {
    if (is.null(booth_reg)) stop("NX30! --booth-reg-all needs --booth-reg", call. = FALSE)
    out$booth_reg_all <- TRUE
  }
  if (!is.null(type_pool)) out$type_pool_k <- num1(type_pool, "type-pool")
  if (!is.null(rep_sd)) {
    v <- suppressWarnings(as.numeric(strsplit(rep_sd, ",")[[1]]))
    if (length(v) != 2L || any(!is.finite(v)) || any(v < 0)) stop("NX30! --rep-sd must be two numbers >= 0, a,b", call. = FALSE)
    out$rep_sd <- v
  }
  if (!is.null(type_sd) && !identical(type_sd, "off")) { .night_type_sd_k(type_sd); out$type_sd <- type_sd }
  if (!is.null(proj_tails)) {
    if (!proj_tails %in% c("normal", "t")) stop("NX30! --proj-tails must be normal or t", call. = FALSE)
    if (proj_tails == "t") out$proj_tails <- "t"
  }
  if (!is.null(booth_knn) && !identical(booth_knn, "off")) out$booth_knn <- .night_booth_knn_cfg(booth_knn)
  if (length(out)) out else NULL
}

# Lane F flag `--booth-knn=h,k,size_w,types` (types 1 or 0) -> project_seat_from_booths()'s booth_knn list.
.night_booth_knn_cfg <- function(x) {
  v <- suppressWarnings(as.numeric(strsplit(as.character(x), ",", fixed = TRUE)[[1]]))
  if (length(v) != 4L || any(!is.finite(v)) || any(v < 0) || v[1] <= 0 || !v[4] %in% c(0, 1, 2))
    stop("NX33! --booth-knn must be h,k,size_w,types with h > 0, k and size_w >= 0, types 0, 1 or 2 (2 = vote types matched to similar booths; e.g. 10,1,10,2)", call. = FALSE)
  list(h = v[1], k = v[2], size_w = v[3], types = if (v[4] == 2) "knn" else v[4] == 1)
}

# Seat-level two-candidate totals for night_tcp_obs() (28 Nov 2026, election night): NULL unless the environment variable
# NIGHT_TCP_SEAT_TOTALS names a readable JSON written by check_tcp.py ({seats: {<seat>: [{party_class, votes, pct}, x2]}}).
# Returns a list keyed by the district key: a, b (classes), a_share (0-1), votes. Re-read when the file changes.
.night_tcp_seat_cache <- new.env()
.night_tcp_seat_totals <- function() {
  f <- Sys.getenv("NIGHT_TCP_SEAT_TOTALS", "")
  if (!nzchar(f)) return(NULL)
  C <- .night_tcp_seat_cache
  if (!file.exists(f)) {   # asked for and not there (deleted, or a mistyped path): say so once, not never (review 29 Nov)
    if (!isTRUE(C$missing)) { message(sprintf("NTS3! %s does not exist: no seat-level two-candidate totals", f)); C$missing <- TRUE }
    C$mt <- NULL   # a file that comes back is always re-read, even with the same timestamp (review round 2)
    return(NULL) }
  C$missing <- FALSE
  # re-read when the file changes. A read that fails (half-written, not JSON, no seats) keeps the LAST GOOD totals and
  # says so; the age test below is on the totals being served, so a broken file with a new timestamp cannot make old
  # totals look fresh (review, 29 Nov 4:40pm: the age used to be the file's own, whatever was in it)
  mt <- as.numeric(file.mtime(f))
  if (!identical(C$mt, mt)) {
    C$mt <- mt
    d <- tryCatch(jsonlite::fromJSON(f, simplifyVector = FALSE), error = function(e) NULL)
    if (is.null(d) || is.null(d$seats)) {
      message(sprintf("NTS3! %s could not be read (half-written or not the totals file): %s", f,
                      if (is.null(C$val)) "no seat-level totals" else "keeping the last good read"))
    } else {
      out <- list(); odd <- character()
      for (nm in names(d$seats)) { r <- d$seats[[nm]]
        if (length(r) != 2L) { odd <- c(odd, nm); next }
        v <- c(r[[1]]$votes, r[[2]]$votes); pc <- c(r[[1]]$party_class, r[[2]]$party_class)
        if (length(v) != 2L || !all(is.finite(v)) || sum(v) <= 0 || length(pc) != 2L || !is.character(pc) || anyNA(pc) || !all(nzchar(pc))) { odd <- c(odd, nm); next }
        out[[gsub("[^a-z0-9]", "", tolower(nm))]] <- list(a = pc[1], b = pc[2], a_share = v[1] / sum(v), votes = sum(v)) }
      # when the totals were FETCHED: the writer's built_at if it gave one, else the file's time
      bt <- suppressWarnings(as.POSIXct(substr(as.character(d$built_at %||% ""), 1L, 19L), format = "%Y-%m-%dT%H:%M:%S", tz = "Australia/Sydney"))
      C$val <- out; C$built <- if (length(bt) == 1L && !is.na(bt)) bt else file.mtime(f); C$warned <- FALSE
      failed <- unlist(d$failed); kept <- unlist(d$carried)   # carried = last good totals kept for a page that failed (check_tcp.py)
      if (length(odd) || length(failed) || length(kept)) message(sprintf("NTS4  seat totals read: %d seat(s); %d entry(ies) unusable%s; %d district page(s) failed at the source and dropped%s; %d carried from the last good read%s",
        length(out), length(odd), if (length(odd)) paste0(" (", paste(utils::head(odd, 6), collapse = ", "), ")") else "",
        length(failed), if (length(failed)) paste0(" (", paste(utils::head(failed, 6), collapse = ", "), ")") else "",
        length(kept), if (length(kept)) paste0(" (", paste(utils::head(kept, 6), collapse = ", "), ")") else ""))
    }
  }
  if (is.null(C$val)) return(NULL)
  # totals nobody has refreshed are not evidence about THIS snapshot (review, 29 Nov 3:45am): older than
  # NIGHT_TCP_SEAT_MAX_AGE minutes (default 45; "Inf" for a replay of saved files) they are ignored, and said so once
  max_age <- suppressWarnings(as.numeric(Sys.getenv("NIGHT_TCP_SEAT_MAX_AGE", "45"))); if (is.na(max_age)) max_age <- 45
  age <- as.numeric(difftime(Sys.time(), C$built, units = "mins"))
  if (is.finite(age) && age > max_age) {
    if (!isTRUE(C$warned)) { message(sprintf("NTS1! the totals in %s are %.0f minutes old (limit %.0f): seat-level two-candidate totals ignored", f, age, max_age)); C$warned <- TRUE }
    return(NULL) }
  C$val
}

#' Vote-type offsets to the counted preference flow, by pair, shrunk (internal)
#'
#' For each seat whose two-candidate count has election-day booths and another vote type: the flow (share of the votes
#' for neither of the pair reaching the first-named class) per type, read from the units the count covers and those
#' units' own first preferences. d = type flow - election-day flow. Per type, the precision-weighted mean of d with a
#' between-seat spread tau^2 (method of moments); per pair, its own mean shrunk toward the type mean by the estimated
#' spread between pairs. Everything from tonight's count: no fitted constant.
#' @param TT,FF The two-candidate and first-preference tables of [night_tcp_obs()] (with `cls`, `unit`).
#' @param units Named list, seat -> counted units.
#' @param ord_booths Election-day booth names.
#' @return list(delta = data.table(pair, type, delta, n_seats), detail = per seat and type).
#' @keywords internal
.night_type_offsets <- function(TT, FF, units, ord_booths) {
  rows <- list()
  for (s in names(units)) {
    t <- TT[TT$district == s & TT$votes > 0]
    if (!nrow(t)) next
    pr <- t[, list(v = sum(votes)), by = "cls"]
    if (nrow(pr) != 2L) next
    ab <- sort(pr$cls); a1 <- ab[1]; b1 <- ab[2]
    t[, ty := ifelse(t$unit %in% ord_booths, "ordinary", t$unit)]
    tu <- t[, list(ta = sum(votes[cls == a1]), tv = sum(votes)), by = c("unit", "ty")]
    fu <- FF[FF$district == s & FF$unit %in% tu$unit, list(fa = sum(votes[cls == a1]), fb = sum(votes[cls == b1]), fv = sum(votes)), by = "unit"]
    m <- merge(tu, fu, by = "unit"); m <- m[m$tv > 0 & m$fv > 0]; m[, rst := fv - fa - fb]; m <- m[m$rst > 0]
    if (!nrow(m)) next
    # per type: each unit read from its own batch, units weighted by counted votes times others' share
    m[, f := (ta / tv - fa / fv) / (rst / fv)]; m[, w := tv * rst / fv]
    g <- m[, list(f = sum(w * f) / sum(w), n = sum(tv * rst / fv)), by = "ty"]
    if (!"ordinary" %in% g$ty) next
    o <- g[g$ty == "ordinary"]
    for (k in which(g$ty != "ordinary")) if (g$n[k] >= 50)
      rows[[length(rows) + 1]] <- data.table::data.table(seat = s, pair = paste(a1, b1, sep = "|"), type = g$ty[k], d = g$f[k] - o$f,
                                                          # Add conservative between-unit heterogeneity (5pp SD = 0.0025 var) so
                                                          # small mobile early booths never masquerade as low-SE measurements.
                                                          se2 = 0.25 / g$n[k] + 0.25 / o$n + 0.0025)
  }
  if (!length(rows)) return(NULL)
  D <- data.table::rbindlist(rows); D <- D[is.finite(D$d)]
  out <- list()
  # Empirical-Bayes shrinkage of mu_type toward 0 (prior SD 8pp -> prior_var = 0.0064) and conservative
  # between-seat tau2 floor (5pp SD = 0.0025) when few seats have reported (fixes early-night NTO2 noise).
  prior_mu_var <- 0.0064
  for (ty in unique(D$type)) {
    x <- D[D$type == ty]
    tau2 <- if (nrow(x) >= 5) max(0, stats::var(x$d) - mean(x$se2)) else max(0.0025, if (nrow(x) >= 3) max(0, stats::var(x$d) - mean(x$se2)) else 0.0025)
    w <- 1 / (tau2 + x$se2)
    v_mu <- 1 / sum(w)
    mu_raw <- sum(w * x$d) * v_mu
    mu_type <- (prior_mu_var / (prior_mu_var + v_mu)) * mu_raw
    pm <- x[, list(mu_pair = sum(d / (tau2 + se2)) / sum(1 / (tau2 + se2)), v = 1 / sum(1 / (tau2 + se2)), n_seats = .N), by = "pair"]
    t2p <- if (nrow(pm) >= 2) max(0, stats::var(pm$mu_pair) - mean(pm$v)) else 0
    if (!is.finite(t2p)) t2p <- 0
    shrink_w <- if (t2p > 0) t2p / (t2p + pm$v) else rep(0, nrow(pm))   # computed outside [ ]: no NSE (CLAUDE.md)
    out[[ty]] <- data.table::data.table(pair = pm$pair, type = ty, delta = mu_type + shrink_w * (pm$mu_pair - mu_type), n_seats = pm$n_seats)
  }
  dl <- data.table::rbindlist(out)
  message(sprintf("NTO3 vote-type offsets (flow to the first-named party, type minus election day), %d seats: %s", data.table::uniqueN(D$seat),
                  paste(sprintf("%s %s %+.3f (%d)", dl$type, dl$pair, dl$delta, dl$n_seats), collapse = "; ")))
  list(delta = dl, detail = D)
}
