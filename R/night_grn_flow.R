# The Greens' preference flow on election night, learned from THIS election's counted booths (3 Dec 2026, Pete: "we know
# how often Greens go to Labor and Labor goes to Coalition over One Nation and everything else pretty well now for this
# election"). Switch: NIGHT_GRN_FLOW=1 (OFF by default). Reads the live count; writes nothing.
#
# Why: the exclusions before the final two decide who reaches it, and the Greens' split between Labor, the Coalition
# and One Nation in those cells came from past elections (68% to Labor with all three alive, 78% against the
# Coalition alone). The counted booths said 86% to Labor over the Coalition (253,000 Greens votes, 912 booths), 99% over One
# Nation (14,000 votes) and 85% to the Coalition over One Nation (49,000). At Melton that decides which of three
# parties near a third each finishes third: with the observed split the model's One Nation chance went 20% to 61%
# (scratch run on the 2:19pm snapshot, C:/night28/trace/fn_u_grn2.json).
#
# How: in every counted booth whose two-candidate pair is A v B, the votes reaching A beyond A's own first preferences
# are regressed on the booth's Greens votes, the third major party's votes and everyone else's (no intercept, weights
# 1 / booth votes), pooled over all seats with that pair. The Greens coefficient is the share of Greens votes reaching
# A. Each pair's observed share is shrunk toward the cell's own pre-election split on the logit scale by
# w = G / (G + kappa), G the Greens votes behind it, kappa NIGHT_GRN_FLOW_KAPPA (20,000 Greens votes: a starting value,
# not fitted). A cell with three survivors takes the weights that best fit its three pair shares (Bradley-Terry).

.NGF_KAPPA <- 20000

#' Greens flow by pair from the counted booths
#'
#' @param tcp Booth 2CP rows (`district, booth, vote_type, party_raw, votes`), as [night_tcp_obs()] reads them.
#' @param fp Booth first-preference rows (`district, booth, booth_type, party, votes`).
#' @param units Named list: the counted units per seat (`night_booth_update()`'s `units`).
#' @param min_units,min_greens A pair with fewer counted booths or fewer Greens votes than these is left out.
#' @return data.table, one row per pair (`pair` "ALP|LNP" sorted, `a`, `b`): `share_a` (Greens votes reaching `a` over
#'   `b`, 0-1), `se`, `units`, `greens` (Greens votes behind it); zero rows when nothing qualifies.
#' @export
night_grn_flow_est <- function(tcp, fp, units, min_units = 30L, min_greens = 1000) {
  empty <- data.table::data.table(pair = character(), a = character(), b = character(), share_a = numeric(), se = numeric(), units = integer(), greens = numeric())
  if (is.null(tcp) || !nrow(tcp) || is.null(fp) || !nrow(fp) || !length(units)) return(empty)
  vt <- function(x) gsub("[^a-z]+", "_", tolower(x))
  TT <- data.table::as.data.table(tcp); TT[is.na(votes), votes := 0]; TT[, cls := classify_party(party_raw)]
  TT[, unit := ifelse(vote_type == "ordinary", booth, vt(vote_type))]
  FF <- data.table::as.data.table(fp); FF[is.na(votes), votes := 0]; FF[, cls := classify_party(party)]
  FF[, unit := ifelse(booth_type == "ordinary", booth, vt(booth_type))]
  maj <- c("ALP", "LNP", "ONP"); rows <- list()
  for (s in names(units)) {
    u <- units[[s]]; if (!length(u)) next
    u <- ifelse(u %in% FF$booth[FF$district == s & FF$booth_type == "ordinary"], u, vt(u))
    ts <- TT[TT$district == s & TT$unit %in% u & TT$votes > 0]; if (!nrow(ts)) next
    fs <- FF[FF$district == s & FF$unit %in% u]; if (!nrow(fs)) next
    tw <- tapply(ts$votes, list(ts$unit, ts$cls), sum); fw <- tapply(fs$votes, list(fs$unit, fs$cls), sum)
    for (un in intersect(rownames(tw), rownames(fw))) {
      tv <- tw[un, ]; tv <- tv[!is.na(tv) & tv > 0]; if (length(tv) != 2L || !all(names(tv) %in% maj)) next
      fv <- fw[un, ]; fv[is.na(fv)] <- 0; V <- sum(tv); fsum <- sum(fv)
      if (!is.finite(V) || V < 50 || fsum <= 0 || V / fsum < 0.9 || V / fsum > 1.1) next   # the 2CP must cover the unit's first preferences
      A <- sort(names(tv))[1]; B <- sort(names(tv))[2]; g <- function(k) if (k %in% names(fv)) fv[[k]] else 0
      oth <- setdiff(maj, c(A, B))
      rows[[length(rows) + 1L]] <- data.frame(A = A, B = B, z = tv[[A]] - g(A), GRN = g("GRN"), O1 = g(oth), OTHER = fsum - g(A) - g(B) - g("GRN") - g(oth), w = 1 / V)
    }
  }
  if (!length(rows)) return(empty)
  d <- do.call(rbind, rows); out <- list()
  for (pr in unique(paste(d$A, d$B, sep = "|"))) {
    x <- d[paste(d$A, d$B, sep = "|") == pr, ]
    if (nrow(x) < min_units || sum(x$GRN) < min_greens) next
    f <- tryCatch(stats::lm(z ~ 0 + GRN + O1 + OTHER, data = x, weights = w), error = function(e) NULL)
    if (is.null(f) || is.na(stats::coef(f)[["GRN"]])) next
    se <- tryCatch(suppressWarnings(summary(f)$coefficients["GRN", 2]), error = function(e) NA_real_)
    ab <- strsplit(pr, "|", fixed = TRUE)[[1]]
    out[[pr]] <- data.table::data.table(pair = pr, a = ab[1], b = ab[2], share_a = min(0.99, max(0.01, stats::coef(f)[["GRN"]])),
                                        se = se, units = nrow(x), greens = sum(x$GRN))
  }
  if (!length(out)) empty else data.table::rbindlist(out)
}

#' Move the Greens' cells toward the flow counted in this election
#'
#' @param cells Named list of flow cells (`"GRN|ALP+LNP+ONP"` = percent of the Greens' votes to each survivor), e.g. a seat's
#'   `htv_ov` entry or `fm$conditional`. Cells that are not the Greens' or have a survivor outside Labor, the Coalition and One Nation
#'   are left alone.
#' @param est [night_grn_flow_est()] output.
#' @param kappa Greens votes of prior weight (`NIGHT_GRN_FLOW_KAPPA`, default 20,000).
#' @return `cells`, moved; every moved cell keeps its total over the survivors.
#' @export
night_grn_flow_apply <- function(cells, est, kappa = .NGF_KAPPA) {
  if (is.null(est) || !nrow(est) || !length(cells)) return(cells)
  lg <- function(p) stats::qlogis(pmin(0.995, pmax(0.005, p)))
  for (k in names(cells)[startsWith(names(cells), "GRN|")]) {
    sv <- sort(strsplit(substring(k, 5), "+", fixed = TRUE)[[1]]); old <- cells[[k]]
    if (length(sv) < 2L || !all(sv %in% c("ALP", "LNP", "ONP")) || !is.numeric(old) || !all(sv %in% names(old)) || sum(old[sv]) <= 0) next
    # each pair's share to the first-named, observed shrunk toward the cell's own split
    pairs <- utils::combn(sv, 2L, simplify = FALSE); lo <- list(); moved <- FALSE
    for (p in pairs) {
      p0 <- old[[p[1]]] / (old[[p[1]]] + old[[p[2]]]); e <- est[est$a == p[1] & est$b == p[2], ]
      if (nrow(e) == 1L && is.finite(e$greens) && e$greens > 0) { w <- e$greens / (e$greens + kappa); lo[[paste(p, collapse = "|")]] <- w * lg(e$share_a) + (1 - w) * lg(p0); moved <- TRUE }
      else lo[[paste(p, collapse = "|")]] <- lg(p0)
    }
    if (!moved) next
    if (length(sv) == 2L) { lw <- c(lo[[1]], 0); names(lw) <- sv }
    else {   # Bradley-Terry weights from the three pair logits (sv sorted: a < b < c): log w_c = 0
      l_ab <- lo[[paste(sv[1:2], collapse = "|")]]; l_ac <- lo[[paste(sv[c(1, 3)], collapse = "|")]]; l_bc <- lo[[paste(sv[2:3], collapse = "|")]]
      # least squares over the three pair logits (log w_c = 0): symmetric in the three pairs, not exact on any one
      lw <- c((2 * l_ac + l_ab + l_bc) / 3, (2 * l_bc + l_ac - l_ab) / 3, 0); names(lw) <- sv
    }
    wt <- exp(lw - max(lw)); nn <- old; nn[sv] <- wt / sum(wt) * sum(old[sv]); cells[[k]] <- nn
  }
  cells
}
