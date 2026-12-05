# Preference flows on election night, learned from THIS election's counted booths (3 Dec 2026, Pete: "we know how often
# Greens go to Labor and Labor goes to Coalition over One Nation and everything else pretty well now for this election",
# then "surely logic that works for one should work for all?"). Switch: NIGHT_CLASS_FLOW=1 (OFF by default). Reads the
# live count; writes nothing.
#
# Why: the exclusions before the final two decide who reaches it, and the cells for them came from past elections
# (68% of Greens votes to Labor with Labor, the Coalition and One Nation alive; the counted booths said 86% over the
# Coalition, 253,000 Greens votes, 912 booths). At Melton that decides which of three parties near a third each finishes
# third: with the observed Greens split the model's One Nation chance went 20% to 62% (scratch run, 2:27pm snapshot).
#
# How: in every counted booth whose two-candidate pair is A v B, the votes reaching A beyond A's own first preferences
# are regressed on the booth's Greens votes, the third major party's votes and everyone else's (no intercept, weights
# 1 / booth votes), pooled over all seats with that pair. Each coefficient is the share of that class's votes reaching
# A: the Greens' for the cells that exclude the Greens, the third major party's for the cells that exclude it (Labor
# out in Coalition v One Nation booths, and so on). Each is shrunk toward the cell's own pre-election split on the logit
# scale by w = V / (V + kappa), V the votes of that class behind it, kappa NIGHT_CLASS_FLOW_KAPPA (20,000 votes: a
# starting value, not fitted). A cell with three survivors takes the weights that best fit its three pair shares
# (least squares on the logits). NOT done: the independents and others (one pooled coefficient for classes that differ).
# LIVE DEFAULT IS THE GREENS ONLY (NIGHT_CLASS_FLOW_CLASSES=GRN): on 3 Dec the major parties' coefficients came out extreme
# (One Nation to Labor over the Coalition 3.8%, se 0.009, against a prior of 32%; Liberal to Labor over One Nation 2.5%), and a
# booth regression with correlated party shares can do that; not yet checked against a full distribution of preferences.
# NIGHT_CLASS_FLOW_CLASSES=GRN,ALP,LNP,ONP turns them on.

.NCF_KAPPA <- 20000

#' Preference flow of each class by pair, from the counted booths
#'
#' @param tcp Booth 2CP rows (`district, booth, vote_type, party_raw, votes`), as [night_tcp_obs()] reads them.
#' @param fp Booth first-preference rows (`district, booth, booth_type, party, votes`).
#' @param units Named list: the counted units per seat (`night_booth_update()`'s `units`).
#' @param min_units,min_votes A pair or class with fewer counted booths or fewer votes than these is left out.
#' @return data.table, one row per pair and class (`pair` "ALP|LNP" sorted, `a`, `b`, `from` the class excluded: "GRN" or the
#'   pair's third major party): `share_a` (its votes reaching `a` over `b`, 0-1), `se`, `units`, `votes` (its votes behind
#'   it); zero rows when nothing qualifies.
#' @export
night_class_flow_est <- function(tcp, fp, units, min_units = 30L, min_votes = 1000) {
  empty <- data.table::data.table(pair = character(), a = character(), b = character(), from = character(), share_a = numeric(), se = numeric(), units = integer(), votes = numeric())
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
      rows[[length(rows) + 1L]] <- data.frame(A = A, B = B, third = oth, z = tv[[A]] - g(A), GRN = g("GRN"), O1 = g(oth), OTHER = fsum - g(A) - g(B) - g("GRN") - g(oth), w = 1 / V)
    }
  }
  if (!length(rows)) return(empty)
  d <- do.call(rbind, rows); out <- list()
  for (pr in unique(paste(d$A, d$B, sep = "|"))) {
    x <- d[paste(d$A, d$B, sep = "|") == pr, ]
    if (nrow(x) < min_units) next
    f <- tryCatch(stats::lm(z ~ 0 + GRN + O1 + OTHER, data = x, weights = w), error = function(e) NULL)
    if (is.null(f)) next
    sm <- tryCatch(suppressWarnings(summary(f)$coefficients), error = function(e) NULL)
    ab <- strsplit(pr, "|", fixed = TRUE)[[1]]; third <- x$third[1]
    for (cf in list(c("GRN", "GRN"), c("O1", third))) {
      b0 <- stats::coef(f)[[cf[1]]]; vv <- sum(x[[cf[1]]])
      if (is.na(b0) || vv < min_votes) next
      se <- if (is.null(sm) || !cf[1] %in% rownames(sm)) NA_real_ else sm[cf[1], 2]
      out[[paste(pr, cf[2])]] <- data.table::data.table(pair = pr, a = ab[1], b = ab[2], from = cf[2], share_a = min(0.99, max(0.01, b0)), se = se, units = nrow(x), votes = vv)
    }
  }
  if (!length(out)) empty else data.table::rbindlist(out)
}

#' Labor's share over the Greens of each other class's votes, from the Labor v Greens booths
#'
#' Same booth regression as [night_class_flow_est()], for the pair the major-party estimator skips (5 Dec 2026: the VEC's
#' three-candidate counts in Ivanhoe and Williamstown sent 13% and 14% of the passed-on votes to Labor where the model sent 23%;
#' the Labor v Greens booths say the others, mostly the Victorian Socialists, give Labor 0.11 over the Greens against a prior
#' near 0.27). One coefficient per class (Coalition, One Nation, others, independents, minor right), no intercept, weights
#' 1 / booth votes; `se` from a seat bootstrap (the seats, not the booths, are the independent units).
#'
#' @inheritParams night_class_flow_est
#' @param n_boot Seat-bootstrap draws for `se` (fixed seed, so a cycle is reproducible).
#' @return data.table as [night_class_flow_est()] (`pair` "ALP|GRN", `a` "ALP", `b` "GRN") plus `seats`; zero rows when
#'   fewer than `min_units` booths or 2 seats count Labor v Greens.
#' @export
night_ag_flow_est <- function(tcp, fp, units, min_units = 30L, min_votes = 1000, n_boot = 200L) {
  empty <- data.table::data.table(pair = character(), a = character(), b = character(), from = character(), share_a = numeric(), se = numeric(), units = integer(), votes = numeric(), seats = integer())
  if (is.null(tcp) || !nrow(tcp) || is.null(fp) || !nrow(fp) || !length(units)) return(empty)
  vt <- function(x) gsub("[^a-z]+", "_", tolower(x))
  TT <- data.table::as.data.table(tcp); TT[is.na(votes), votes := 0]; TT[, cls := classify_party(party_raw)]
  TT[, unit := ifelse(vote_type == "ordinary", booth, vt(vote_type))]
  FF <- data.table::as.data.table(fp); FF[is.na(votes), votes := 0]; FF[, cls := classify_party(party)]
  FF[, unit := ifelse(booth_type == "ordinary", booth, vt(booth_type))]
  xc <- c("LNP", "ONP", "OTH", "IND", "OTH_RIGHT"); rows <- list()
  for (s in names(units)) {
    u <- units[[s]]; if (!length(u)) next
    u <- ifelse(u %in% FF$booth[FF$district == s & FF$booth_type == "ordinary"], u, vt(u))
    ts <- TT[TT$district == s & TT$unit %in% u & TT$votes > 0]; if (!nrow(ts)) next
    fs <- FF[FF$district == s & FF$unit %in% u]; if (!nrow(fs)) next
    tw <- tapply(ts$votes, list(ts$unit, ts$cls), sum); fw <- tapply(fs$votes, list(fs$unit, fs$cls), sum)
    for (un in intersect(rownames(tw), rownames(fw))) {
      tv <- tw[un, ]; tv <- tv[!is.na(tv) & tv > 0]; if (length(tv) != 2L || !setequal(names(tv), c("ALP", "GRN"))) next
      fv <- fw[un, ]; fv[is.na(fv)] <- 0; V <- sum(tv); fsum <- sum(fv)
      if (!is.finite(V) || V < 50 || fsum <= 0 || V / fsum < 0.9 || V / fsum > 1.1) next
      g <- function(k) if (k %in% names(fv)) fv[[k]] else 0
      r <- data.frame(seat = s, z = tv[["ALP"]] - g("ALP"), w = 1 / V)
      for (k in xc) r[[k]] <- g(k)
      r$OTH <- r$OTH + (fsum - g("ALP") - g("GRN") - sum(vapply(xc, g, numeric(1))))   # a class outside the list counts as others
      rows[[length(rows) + 1L]] <- r
    }
  }
  if (!length(rows)) return(empty)
  d <- do.call(rbind, rows); seats <- unique(d$seat)
  if (nrow(d) < min_units || length(seats) < 2L) return(empty)
  xs <- xc[colSums(d[xc]) >= min_votes]; if (!length(xs)) return(empty)
  fit <- function(dd) { X <- as.matrix(dd[xs]); sw <- sqrt(dd$w); b <- tryCatch(qr.coef(qr(X * sw), dd$z * sw), error = function(e) NULL); if (is.null(b)) rep(NA_real_, length(xs)) else unname(b) }
  b0 <- fit(d)
  old_seed <- if (exists(".Random.seed", envir = globalenv())) get(".Random.seed", envir = globalenv()) else NULL
  set.seed(20261205L)
  bs <- t(vapply(seq_len(n_boot), function(i) { idx <- unlist(lapply(sample(seats, replace = TRUE), function(s) which(d$seat == s))); fit(d[idx, , drop = FALSE]) }, numeric(length(xs))))
  if (is.null(old_seed)) rm(".Random.seed", envir = globalenv()) else assign(".Random.seed", old_seed, envir = globalenv())
  out <- lapply(seq_along(xs), function(j) {
    if (is.na(b0[j])) return(NULL)
    data.table::data.table(pair = "ALP|GRN", a = "ALP", b = "GRN", from = xs[j], share_a = min(0.99, max(0.01, b0[j])),
                           se = stats::sd(bs[, j], na.rm = TRUE), units = nrow(d), votes = sum(d[[xs[j]]]), seats = length(seats))
  })
  out <- out[!vapply(out, is.null, logical(1))]
  if (!length(out)) empty else data.table::rbindlist(out)
}

#' Move Labor's share over the Greens inside each cell toward the Labor v Greens count
#'
#' For a cell whose excluded class has an estimate and in which Labor and the Greens both survive, only the split
#' between the two moves: their combined share and every other survivor's share are kept. The split is shrunk toward the
#' cell's own on the logit scale by w = V / (V + kappa), as [night_class_flow_apply()]. The estimate is a final-pair
#' flow; applying it inside cells where the Coalition or others also survive assumes the voters who pass Labor and the
#' Greens over the others split between them the same way.
#'
#' @param cells Named list of flow cells (`"OTH|ALP+GRN+LNP"`).
#' @param est [night_ag_flow_est()] output.
#' @param kappa Votes of prior weight.
#' @param classes Excluded classes whose cells may move (live switch `NIGHT_AG_FLOW_CLASSES`, default "OTH,ONP").
#' @return `cells`, moved.
#' @export
night_ag_flow_apply <- function(cells, est, kappa = .NCF_KAPPA, classes = c("OTH", "ONP")) {
  if (is.null(est) || !nrow(est) || !length(cells)) return(cells)
  lg <- function(p) stats::qlogis(pmin(0.995, pmax(0.005, p)))
  for (k in names(cells)[grepl("|", names(cells), fixed = TRUE)]) {
    ex <- substr(k, 1L, regexpr("|", k, fixed = TRUE) - 1L); old <- cells[[k]]
    if (!ex %in% classes || !is.numeric(old) || !all(c("ALP", "GRN") %in% names(old))) next
    e <- est[est$from == ex & est$a == "ALP" & est$b == "GRN", ]
    if (nrow(e) != 1L || !is.finite(e$votes) || e$votes <= 0) next
    pa <- old[["ALP"]]; pg <- old[["GRN"]]; tot <- pa + pg
    if (!is.finite(tot) || tot <= 0 || !is.finite(pa) || !is.finite(pg)) next
    w <- e$votes / (e$votes + kappa)
    p1 <- stats::plogis(w * lg(e$share_a) + (1 - w) * lg(pa / tot))
    nn <- old; nn[["ALP"]] <- p1 * tot; nn[["GRN"]] <- (1 - p1) * tot
    if (all(is.finite(nn))) cells[[k]] <- nn
  }
  cells
}

#' Move the cells toward the flow counted in this election
#'
#' @param cells Named list of flow cells (`"GRN|ALP+LNP+ONP"` = percent of the excluded class's votes to each survivor), e.g. a
#'   seat's `htv_ov` entry or `fm$conditional`. Only cells whose survivors are all Labor, the Coalition or One Nation, and whose excluded
#'   class is the Greens or one of those three, are moved; the rest are left alone.
#' @param est [night_class_flow_est()] output.
#' @param kappa Votes of prior weight (`NIGHT_CLASS_FLOW_KAPPA`, default 20,000).
#' @param classes The excluded classes whose cells may move (the function's default is all four; the live switch passes
#'   `NIGHT_CLASS_FLOW_CLASSES`, default "GRN").
#' @return `cells`, moved; every moved cell keeps its total over the survivors.
#' @export
night_class_flow_apply <- function(cells, est, kappa = .NCF_KAPPA, classes = c("GRN", "ALP", "LNP", "ONP")) {
  if (is.null(est) || !nrow(est) || !length(cells)) return(cells)
  lg <- function(p) stats::qlogis(pmin(0.995, pmax(0.005, p)))
  maj <- c("ALP", "LNP", "ONP")
  for (k in names(cells)[grepl("|", names(cells), fixed = TRUE)]) {
    ex <- substr(k, 1L, regexpr("|", k, fixed = TRUE) - 1L); sv <- sort(strsplit(substring(k, nchar(ex) + 2L), "+", fixed = TRUE)[[1]]); old <- cells[[k]]
    if (!ex %in% intersect(classes, c("GRN", maj)) || length(sv) < 2L || !all(sv %in% maj) || ex %in% sv || !is.numeric(old) || !all(sv %in% names(old)) || !all(is.finite(old[sv])) || sum(old[sv]) <= 0) next
    if (any(utils::combn(old[sv], 2L, sum) <= 0)) next   # a pair with no weight at all (a sparse table's 0, 0): its split is 0/0, so the cell is left as it was
    # each pair's share to the first-named, observed shrunk toward the cell's own split. A three-survivor cell with only some
    # pairs observed keeps the others at their prior logits inside the least-squares fit, so an unobserved survivor can still move a little
    # (Melton: ONP 7.4% to about 6.5% from the ALP|LNP evidence alone): smoothing, by design.
    pairs <- utils::combn(sv, 2L, simplify = FALSE); lo <- list(); moved <- FALSE
    for (p in pairs) {
      p0 <- old[[p[1]]] / (old[[p[1]]] + old[[p[2]]]); e <- est[est$a == p[1] & est$b == p[2] & est$from == ex, ]
      if (nrow(e) == 1L && is.finite(e$votes) && e$votes > 0) { w <- e$votes / (e$votes + kappa); lo[[paste(p, collapse = "|")]] <- w * lg(e$share_a) + (1 - w) * lg(p0); moved <- TRUE }
      else lo[[paste(p, collapse = "|")]] <- lg(p0)
    }
    if (!moved) next
    if (length(sv) == 2L) { lw <- c(lo[[1]], 0); names(lw) <- sv }
    else {   # three survivors (sv sorted: a < b < c): log w_c = 0, least squares over the three pair logits
      l_ab <- lo[[paste(sv[1:2], collapse = "|")]]; l_ac <- lo[[paste(sv[c(1, 3)], collapse = "|")]]; l_bc <- lo[[paste(sv[2:3], collapse = "|")]]
      lw <- c((2 * l_ac + l_ab + l_bc) / 3, (2 * l_bc + l_ac - l_ab) / 3, 0); names(lw) <- sv
    }
    wt <- exp(lw - max(lw)); nn <- old; nn[sv] <- wt / sum(wt) * sum(old[sv])
    if (all(is.finite(nn))) cells[[k]] <- nn   # never store a NaN cell
  }
  cells
}
