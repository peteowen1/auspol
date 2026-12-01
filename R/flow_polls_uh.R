# Pre-election preference-flow readings from pollsters and upper-house ballots (lane C) -----------------------------
#
# Plan: docs/plans/more-flow-data-2026-12-01.md, sources 5 and 6. Prereg and result:
# docs/plans/prereg-flow-polls-uh-2026-12-01.md. Scored at flow level by scripts/score_flow_polls_uh.R.
#
# Nothing here is wired into the forecast. These are the pure pieces the scoring script uses (and that a wiring step
# would call): reading a respondent-allocated two-party figure as a flow, parsing Poll Bludger sentences that quote
# both two-party measures, turning Senate ballot orders and upper-house counts into a share-to-Labor per party class,
# and the flow-level scores. Internal (not exported) so adding them never touches NAMESPACE.

#' Minor-party voters' pooled share to Labor implied by a two-party figure
#'
#' `100 * (tpp_alp - alp) / (100 - alp - lnp)`, with the primaries renormalised to sum to 100 without the undecided.
#' For a respondent-allocated figure this is what the poll's minor-party voters say they will do.
#' @param tpp_alp Labor's two-party share (percent).
#' @param alp,lnp Primary votes (percent).
#' @param und Undecided share included in the primaries (percent), 0 if already excluded.
#' @return Percent; `NA` where the minor-party share is under 1 point.
#' @keywords internal
#' @noRd
fpu_implied_minor_flow <- function(tpp_alp, alp, lnp, und = 0) {
  und[is.na(und)] <- 0
  k <- 100 / (100 - und)
  a <- alp * k
  l <- lnp * k
  m <- 100 - a - l
  out <- 100 * (tpp_alp - a) / m
  out[!is.finite(out) | m < 1] <- NA_real_
  out
}

#' Last-election pooled minor flow at a poll's own minor-party mix
#'
#' @param fp Named numeric vector of minor-party primaries (names are flow classes, e.g. GRN, ONP, OTH).
#' @param flows Named numeric vector of flows to Labor (percent) for the same classes.
#' @return Percent.
#' @keywords internal
#' @noRd
fpu_prev_at_mix <- function(fp, flows) {
  fp <- fp[!is.na(fp) & fp > 0]
  if (!length(fp)) return(NA_real_)
  miss <- setdiff(names(fp), names(flows))
  if (length(miss)) stop("FPU! no previous flow for class ", paste(miss, collapse = ", "))
  sum(fp * flows[names(fp)]) / sum(fp)
}

#' Shift a set of class flows by one pooled reading
#'
#' One two-party gap is one equation, so the split across classes is a rule: "additive" moves every class by the same
#' `d` flow points (the prereg's primary rule); "logit" moves each by the same amount on the logit scale, sized so the
#' vote-weighted mean moves by `d` (secondary).
#' @param base Named flows (percent).
#' @param d Pooled shift (flow points).
#' @param w Weights for the logit rule (class votes); ignored for "additive".
#' @return Flows clamped to [1, 99].
#' @keywords internal
#' @noRd
fpu_apply_shift <- function(base, d, rule = c("additive", "logit"), w = NULL) {
  rule <- match.arg(rule)
  if (is.na(d)) return(base)
  clamp <- function(x) stats::setNames(pmin(99, pmax(1, x)), names(base))
  if (rule == "additive") return(clamp(base + d))
  if (is.null(w)) w <- rep(1, length(base))
  p <- pmin(0.99, pmax(0.01, base / 100))
  target <- sum(w * p) / sum(w) + d / 100
  f <- function(s) sum(w * stats::plogis(stats::qlogis(p) + s)) / sum(w) - target
  s <- tryCatch(stats::uniroot(f, c(-10, 10))$root, error = function(e) NA_real_)
  if (is.na(s)) return(clamp(base + d))
  clamp(100 * stats::plogis(stats::qlogis(p) + s))
}

#' Per-vote cross-entropy of a predicted flow against the actual one
#'
#' `-[a ln p + (1 - a) ln(1 - p)]`, both as fractions, `p` clamped to `[clamp, 1 - clamp]`. Lower is better; the
#' minimum, at `p = a`, is the entropy of `a`, so only differences between predictions mean anything.
#' @param actual,pred Percent.
#' @keywords internal
#' @noRd
fpu_cross_entropy <- function(actual, pred, clamp = 0.01) {
  a <- actual / 100
  p <- pmin(1 - clamp, pmax(clamp, pred / 100))
  -(a * log(p) + (1 - a) * log(1 - p))
}

# ---- Poll Bludger text: sentences quoting both two-party measures -------------------------------------------------

.fpu_ra_re <- "respondent[- ]allocat|respondent[- ]nominat|respondent[- ]determin|respondent preference|allocated by respondents|respondents.{0,20}(own|nominat|allocat)"
.fpu_prev_re <- "previous[- ]election|last[- ]election|past[- ]election|(?:19|20)[0-9]{2}(?: federal| state)? election (?:preference|flow|result)|election[- ]preference|preference flows? (?:from|at|of) (?:the )?(?:previous|last|past|(?:19|20)[0-9]{2})|as (?:they )?(?:divided|flowed|split) at"

#' Parse one sentence for a respondent-allocated and a last-election two-party figure
#'
#' Rules (the extraction is a measuring instrument, so they are fixed and tested on known sentences):
#' a two-party pair is `NN-NN` (halves allowed, summing to 100; hyphen or en dash); a pair is dropped when it is the
#' earlier value of a change ("from 52-48", "52-48 to 51-49") or is against One Nation; each kept pair takes the label
#' (respondent-allocated or last-election) whose phrase is nearest to it; exactly one pair of each label is needed,
#' except "both ... measures" with a single pair, which reads as no gap. The leader is the party named nearest before
#' the first kept pair (Labor vs Coalition/Liberal/LNP), else after it; both pairs are taken to share that leader.
#' @param s A sentence.
#' @return `NULL` if not parseable, else a list: `ra`, `prev` (the leader's share under each), `leader`
#'   ("ALP", "LNP" or NA when no party is named).
#' @keywords internal
#' @noRd
fpu_parse_ra_sentence <- function(s) {
  low <- tolower(s)
  if (!grepl(.fpu_ra_re, low, perl = TRUE) || !grepl(.fpu_prev_re, low, perl = TRUE)) return(NULL)
  # seat polls are not statewide / national readings
  if (grepl("\\b(seat|electorate|challenger|member for|sitting member|candidate)s?\\b", low, perl = TRUE)) return(NULL)
  low <- gsub("\u2013|\u2014|\u2212", "-", low)   # en dash, em dash, minus sign (escaped: R CMD check warns on non-ASCII code)
  m <- gregexpr("(?<![0-9.])([0-9]{2}(?:\\.5)?)-([0-9]{2}(?:\\.5)?)(?![0-9])", low, perl = TRUE)[[1]]
  if (m[1] == -1) return(NULL)
  st <- as.integer(m); en <- st + attr(m, "match.length") - 1L
  txt <- substring(low, st, en)
  a <- as.numeric(sub("-.*", "", txt)); b <- as.numeric(sub(".*-", "", txt))
  keep <- abs(a + b - 100) < 1e-9
  before <- substring(low, pmax(1L, st - 14L), st - 1L)
  after <- substring(low, en + 1L, en + 24L)
  keep <- keep & !grepl("from $|from \\($", before) & !grepl("^ to [0-9]", after) &
    !grepl("^\\)? ?(over|against|versus|v\\.?|vs\\.?) one nation", after)
  if (!any(keep)) return(NULL)
  st <- st[keep]; en <- en[keep]; a <- a[keep]; b <- b[keep]
  pos_of <- function(re) {
    g <- gregexpr(re, low, perl = TRUE)[[1]]
    if (g[1] == -1) integer(0) else as.integer(g) + attr(g, "match.length") %/% 2L
  }
  p_ra <- pos_of(.fpu_ra_re); p_pv <- pos_of(.fpu_prev_re)
  mid <- (st + en) %/% 2L
  # clause boundaries: a label in the pair's own clause wins; otherwise the nearest label in the sentence
  bd <- gregexpr("[,;()]| while | but | whereas | and ", low, perl = TRUE)[[1]]
  bd <- c(0L, if (bd[1] == -1) integer(0) else as.integer(bd), nchar(low) + 1L)
  # a pair whose own clause is a contest against One Nation is not a Labor-v-Coalition figure
  clause_of <- function(x) substring(low, max(bd[bd < x]) + 1L, min(bd[bd > x]) - 1L)
  onp <- vapply(mid, function(x) grepl("(over|against|versus|v\\.?|vs\\.?) one nation", clause_of(x)), logical(1))
  # ... nor is one quoted as an earlier poll's figure ("the former having been 50-50 in the previous poll")
  earlier <- vapply(mid, function(x) grepl("previous poll|last poll|previous survey|last time|last week|last fortnight|last month|fortnight ago|week ago|month ago|the former having|the latter having|respectively|compar(?:ing|ed) with",
                                           clause_of(x), perl = TRUE), logical(1))
  onp <- onp | earlier
  if (all(onp)) return(NULL)
  st <- st[!onp]; en <- en[!onp]; a <- a[!onp]; b <- b[!onp]; mid <- mid[!onp]
  lab <- vapply(mid, function(x) {
    lo <- max(bd[bd < x]); hi <- min(bd[bd > x])
    in_ra <- any(p_ra > lo & p_ra < hi); in_pv <- any(p_pv > lo & p_pv < hi)
    if (in_ra && !in_pv) return("ra")
    if (in_pv && !in_ra) return("prev")
    d_ra <- min(abs(p_ra - x)); d_pv <- min(abs(p_pv - x))
    if (d_ra < d_pv) "ra" else if (d_pv < d_ra) "prev" else NA_character_
  }, character(1))
  if (length(mid) == 1L && grepl("\\bboth\\b|as well as", low)) {
    ra <- a[1]; pv <- a[1]
  } else {
    if (sum(lab == "ra", na.rm = TRUE) != 1L || sum(lab == "prev", na.rm = TRUE) != 1L) return(NULL)
    ra <- a[which(lab == "ra")]; pv <- a[which(lab == "prev")]
    # the two pairs must share a leader: written leader-first, a leader change shows as one pair under 50
    if (ra < 50 || pv < 50) return(NULL)
  }
  first <- min(st)
  alp_re <- "\\blabor\\b|\\balp\\b"
  lnp_re <- "\\bcoalition\\b|\\bliberals?\\b|\\blnp\\b|\\bl-np\\b|\\bnationals\\b"
  pa <- pos_of(alp_re); pl <- pos_of(lnp_re)
  near_before <- function(p) if (length(p[p < first])) max(p[p < first]) else -Inf
  near_after <- function(p) if (length(p[p > first])) min(p[p > first]) else Inf
  ba <- near_before(pa); bl <- near_before(pl)
  leader <- if (is.finite(ba) || is.finite(bl)) {
    if (ba > bl) "ALP" else "LNP"
  } else {
    aa <- near_after(pa); al <- near_after(pl)
    if (is.finite(aa) || is.finite(al)) (if (aa < al) "ALP" else "LNP") else NA_character_
  }
  list(ra = ra, prev = pv, leader = leader)
}

# ---- Senate ballots: share ranking Labor above the Coalition, by party class --------------------------------------

#' Share of each class's Senate first-preference voters ranking Labor above the Coalition
#'
#' @param counts data.table from scripts/senate_major_order.py (`first_name`, `order`, `n`), one state and election.
#' @param classify Function mapping group names to classes (default [classify_party()]; blank name = independent).
#' @return data.table: `class`, `n` ballots, `to_alp` (percent of those ranking at least one major), `exhaust`
#'   (percent ranking neither).
#' @keywords internal
#' @noRd
fpu_senate_class_flows <- function(counts, classify = NULL) {
  if (is.null(classify)) classify <- function(x) classify_party(x)
  d <- data.table::as.data.table(counts)
  nm <- d$first_name
  nm[is.na(nm) | !nzchar(trimws(nm)) | nm == "Ungrouped"] <- "Independent"
  cls_v <- classify(nm)
  d[, cls := cls_v]
  ord <- d$order
  d[, alp_n := ifelse(ord %in% c("ALP>COAL", "ALP"), n, 0)]
  d[, lnp_n := ifelse(ord %in% c("COAL>ALP", "COAL"), n, 0)]
  d[, none_n := ifelse(ord == "none", n, 0)]
  out <- d[, list(n = sum(n), alp = sum(alp_n), lnp = sum(lnp_n), none = sum(none_n)), by = list(class = cls)]
  out[, `:=`(to_alp = 100 * alp / pmax(alp + lnp, 1), exhaust = 100 * none / n)]
  out[order(-n)]
}

#' Share of each class's Senate voters ranking one group set above another (any pair, from full group orders)
#'
#' @param seqs data.table from scripts/parse_senate_formal_prefs.py (`seq` = group letters joined by ">", `n`).
#' @param groups data.table `letter`, `name`.
#' @param a,b Group letters on each side (e.g. the Coalition's and One Nation's).
#' @param classify Function mapping group names to classes.
#' @return data.table `class`, `n`, `a_n`, `b_n`, `a_share` (percent of ballots ranking at least one of the two).
#' @keywords internal
#' @noRd
fpu_pair_order <- function(seqs, groups, a, b, classify = NULL) {
  if (is.null(classify)) classify <- function(x) classify_party(x)
  g <- data.table::as.data.table(groups)
  nm <- g$name
  nm[is.na(nm) | !nzchar(trimws(nm)) | nm == "Ungrouped"] <- "Independent"
  cls_of <- stats::setNames(classify(nm), g$letter)
  s <- data.table::as.data.table(seqs)
  parts <- strsplit(s$seq, ">", fixed = TRUE)
  first <- vapply(parts, `[`, character(1), 1L)
  pos <- function(p, set) { k <- which(p %in% set); if (length(k)) k[1] else NA_integer_ }
  pa <- vapply(parts, pos, integer(1), set = a)
  pb <- vapply(parts, pos, integer(1), set = b)
  side <- ifelse(is.na(pa) & is.na(pb), "none", ifelse(is.na(pb) | (!is.na(pa) & pa < pb), "a", "b"))
  d <- data.table::data.table(class = unname(cls_of[first]), side = side, n = s$n)
  out <- d[, list(n = sum(n), a_n = sum(n[side == "a"]), b_n = sum(n[side == "b"])), by = class]
  out[, a_share := 100 * a_n / pmax(a_n + b_n, 1)]
  out[order(-n)]
}

# ---- State upper-house first preferences against lower-house ones (ecological) ------------------------------------

#' Where a class's upper-house voters go in the lower house when the class has no lower-house candidate
#'
#' Across districts where class `c` ran no lower-house candidate, regress `lower(k) - upper(k)` on `upper(c)` (shares,
#' district formal votes as weights) for k = ALP and LNP. `r = b_ALP / (b_ALP + b_LNP)` when both slopes are positive.
#' An ecological proxy (first available choice, not a preference order).
#' @param wide data.table, one row per district: `votes`, and share columns `up_<class>`, `lo_<class>` (percent).
#' @param c Class.
#' @return list: `to_alp` (percent or NA), `b_alp`, `b_lnp`, `n` districts.
#' @keywords internal
#' @noRd
fpu_eco_ratio <- function(wide, c) {
  upc <- wide[[paste0("up_", c)]]; loc <- wide[[paste0("lo_", c)]]
  if (is.null(upc)) return(list(to_alp = NA_real_, b_alp = NA_real_, b_lnp = NA_real_, n = 0L))
  if (is.null(loc)) loc <- rep(0, length(upc))
  sel <- which(!is.na(upc) & upc > 0 & (is.na(loc) | loc == 0))
  if (length(sel) < 5L) return(list(to_alp = NA_real_, b_alp = NA_real_, b_lnp = NA_real_, n = length(sel)))
  x <- upc[sel]; w <- wide$votes[sel]
  slope <- function(k) {
    y <- wide[[paste0("lo_", k)]][sel] - wide[[paste0("up_", k)]][sel]
    unname(stats::coef(stats::lm(y ~ x, weights = w))[2])
  }
  ba <- slope("ALP"); bl <- slope("LNP")
  r <- if (is.finite(ba) && is.finite(bl) && ba > 0 && bl > 0) 100 * ba / (ba + bl) else NA_real_
  list(to_alp = r, b_alp = ba, b_lnp = bl, n = length(sel))
}

# ---- Victorian Legislative Council distributions (group-ticket era) -----------------------------------------------

#' Transfers to Labor against the Coalition when a candidate of each class is excluded
#'
#' @param dist data.table of one election's distributions (`region`, `count_no`, `count_details`, `row_type`,
#'   `candidate`, `votes`), as in output/council-dist-<year>.csv.
#' @param cand_class data.table `region`, `candidate`, `class`.
#' @return data.table `class`, `alp`, `lnp` ballot papers, `to_alp` percent, `n_counts`.
#' @keywords internal
#' @noRd
fpu_dop_class_flows <- function(dist, cand_class) {
  d <- data.table::as.data.table(dist)[row_type == "BPs"]
  d <- d[grepl("^Exclusion of", count_details)]
  d[, excluded := trimws(sub("^Exclusion of (.*?),? [0-9,]+ ballot papers.*$", "\\1", count_details))]
  cc <- data.table::as.data.table(cand_class)
  d <- merge(d, cc, by = c("region", "candidate"), all.x = TRUE)
  ex <- data.table::copy(cc)
  data.table::setnames(ex, c("candidate", "class"), c("excluded", "ex_class"))
  d <- merge(d, ex, by = c("region", "excluded"), all.x = TRUE)
  tr <- d[votes > 0, list(alp = sum(votes[class %in% "ALP"]), lnp = sum(votes[class %in% "LNP"])),
          by = list(region, count_no, ex_class)]
  tr <- tr[!is.na(ex_class) & !(ex_class %in% c("ALP", "LNP")) & alp + lnp > 0]
  out <- tr[, list(alp = sum(alp), lnp = sum(lnp), n_counts = .N), by = list(class = ex_class)]
  out[, to_alp := 100 * alp / (alp + lnp)]
  out[]
}
