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
#' @param opv Logical; `TRUE` for Optional Preferential Voting (NSW), allowing `V < 0.9 * fsum`
#'   due to ballot exhaustion and converting live regressions `(b_a, b_b)` to conditional share
#'   `b_a / (b_a + b_b)`.
#' @export
night_class_flow_est <- function(tcp, fp, units, min_units = 30L, min_votes = 1000, opv = FALSE) {
  empty <- data.table::data.table(pair = character(), a = character(), b = character(), from = character(), share_a = numeric(), se = numeric(), units = integer(), votes = numeric())
  if (is.null(tcp) || !nrow(tcp) || is.null(fp) || !nrow(fp) || !length(units)) return(empty)
  vt <- function(x) gsub("[^a-z]+", "_", tolower(x))
  TT <- data.table::as.data.table(tcp); TT[is.na(votes), votes := 0]; TT[, cls := classify_party(party_raw)]
  TT[, unit := ifelse(vote_type == "ordinary", booth, vt(vote_type))]
  FF <- data.table::as.data.table(fp); FF[is.na(votes), votes := 0]; FF[, cls := classify_party(party)]
  FF[, unit := ifelse(booth_type == "ordinary", booth, vt(booth_type))]
  maj <- c("ALP", "LNP", "ONP"); rows <- list()
  min_ratio <- if (isTRUE(opv)) 0.25 else 0.9
  for (s in names(units)) {
    u <- units[[s]]; if (!length(u)) next
    u <- ifelse(u %in% FF$booth[FF$district == s & FF$booth_type == "ordinary"], u, vt(u))
    ts <- TT[TT$district == s & TT$unit %in% u & TT$votes > 0]; if (!nrow(ts)) next
    fs <- FF[FF$district == s & FF$unit %in% u]; if (!nrow(fs)) next
    tw <- tapply(ts$votes, list(ts$unit, ts$cls), sum); fw <- tapply(fs$votes, list(fs$unit, fs$cls), sum)
    for (un in intersect(rownames(tw), rownames(fw))) {
      tv <- tw[un, ]; tv <- tv[!is.na(tv) & tv > 0]; if (length(tv) != 2L || !all(names(tv) %in% maj)) next
      fv <- fw[un, ]; fv[is.na(fv)] <- 0; V <- sum(tv); fsum <- sum(fv)
      if (!is.finite(V) || V < 50 || fsum <= 0 || V / fsum < min_ratio || V / fsum > 1.1) next
      A <- sort(names(tv))[1]; B <- sort(names(tv))[2]; g <- function(k) if (k %in% names(fv)) fv[[k]] else 0
      oth <- setdiff(maj, c(A, B))
      rows[[length(rows) + 1L]] <- data.frame(A = A, B = B, third = oth, z = tv[[A]] - g(A), zb = tv[[B]] - g(B), GRN = g("GRN"), O1 = g(oth), OTHER = fsum - g(A) - g(B) - g("GRN") - g(oth), w = 1 / V)
    }
  }
  if (!length(rows)) return(empty)
  d <- do.call(rbind, rows); out <- list()
  for (pr in unique(paste(d$A, d$B, sep = "|"))) {
    x <- d[paste(d$A, d$B, sep = "|") == pr, ]
    if (nrow(x) < min_units) next
    f <- tryCatch(stats::lm(z ~ 0 + GRN + O1 + OTHER, data = x, weights = w), error = function(e) NULL)
    if (is.null(f)) next
    fb_mod <- if (isTRUE(opv)) tryCatch(stats::lm(zb ~ 0 + GRN + O1 + OTHER, data = x, weights = w), error = function(e) NULL) else NULL
    sm <- tryCatch(suppressWarnings(summary(f)$coefficients), error = function(e) NULL)
    ab <- strsplit(pr, "|", fixed = TRUE)[[1]]; third <- x$third[1]
    for (cf in list(c("GRN", "GRN"), c("O1", third))) {
      b0 <- stats::coef(f)[[cf[1]]]; vv <- sum(x[[cf[1]]])
      if (is.na(b0) || vv < min_votes) next
      se <- if (is.null(sm) || !cf[1] %in% rownames(sm)) NA_real_ else sm[cf[1], 2]
      if (isTRUE(opv) && !is.null(fb_mod)) {
        bb <- stats::coef(fb_mod)[[cf[1]]]
        if (is.finite(bb) && (max(0, b0) + max(0, bb)) > 0.05) {
          live_tot <- max(0, b0) + max(0, bb)
          b0 <- max(0, b0) / live_tot
          if (is.finite(se)) se <- se / live_tot
        }
      }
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
#' @param a,b The pair's classes: booths whose two-candidate count is `a` v `b`, and the estimate is the share going to
#'   `a` over `b` (default Labor over the Greens; the Greens v Liberal flow passes `"GRN", "LNP"`).
#' @return data.table as [night_class_flow_est()] (`pair` "ALP|GRN", `a` "ALP", `b` "GRN") plus `seats`; zero rows when
#'   fewer than `min_units` booths or 2 seats count Labor v Greens.
#' @param opv Logical; `TRUE` for Optional Preferential Voting (NSW).
#' @export
night_ag_flow_est <- function(tcp, fp, units, min_units = 30L, min_votes = 1000, n_boot = 200L, a = "ALP", b = "GRN", opv = FALSE) {
  empty <- data.table::data.table(pair = character(), a = character(), b = character(), from = character(), share_a = numeric(), se = numeric(), units = integer(), votes = numeric(), seats = integer())
  if (is.null(tcp) || !nrow(tcp) || is.null(fp) || !nrow(fp) || !length(units)) return(empty)
  vt <- function(x) gsub("[^a-z]+", "_", tolower(x))
  TT <- data.table::as.data.table(tcp); TT[is.na(votes), votes := 0]; TT[, cls := classify_party(party_raw)]
  TT[, unit := ifelse(vote_type == "ordinary", booth, vt(vote_type))]
  FF <- data.table::as.data.table(fp); FF[is.na(votes), votes := 0]; FF[, cls := classify_party(party)]
  FF[, unit := ifelse(booth_type == "ordinary", booth, vt(booth_type))]
  xc <- setdiff(c("ALP", "GRN", "LNP", "ONP", "OTH", "IND", "OTH_RIGHT"), c(a, b)); rows <- list()
  min_ratio <- if (isTRUE(opv)) 0.25 else 0.9
  for (s in names(units)) {
    u <- units[[s]]; if (!length(u)) next
    u <- ifelse(u %in% FF$booth[FF$district == s & FF$booth_type == "ordinary"], u, vt(u))
    ts <- TT[TT$district == s & TT$unit %in% u & TT$votes > 0]; if (!nrow(ts)) next
    fs <- FF[FF$district == s & FF$unit %in% u]; if (!nrow(fs)) next
    tw <- tapply(ts$votes, list(ts$unit, ts$cls), sum); fw <- tapply(fs$votes, list(fs$unit, fs$cls), sum)
    for (un in intersect(rownames(tw), rownames(fw))) {
      tv <- tw[un, ]; tv <- tv[!is.na(tv) & tv > 0]; if (length(tv) != 2L || !setequal(names(tv), c(a, b))) next
      fv <- fw[un, ]; fv[is.na(fv)] <- 0; V <- sum(tv); fsum <- sum(fv)
      if (!is.finite(V) || V < 50 || fsum <= 0 || V / fsum < min_ratio || V / fsum > 1.1) next
      g <- function(k) if (k %in% names(fv)) fv[[k]] else 0
      r <- data.frame(seat = s, z = tv[[a]] - g(a), zb = tv[[b]] - g(b), w = 1 / V)
      for (k in xc) r[[k]] <- g(k)
      r$OTH <- r$OTH + (fsum - g(a) - g(b) - sum(vapply(xc, g, numeric(1))))   # a class outside the list counts as others
      rows[[length(rows) + 1L]] <- r
    }
  }
  if (!length(rows)) return(empty)
  d <- do.call(rbind, rows); seats <- unique(d$seat)
  if (nrow(d) < min_units || length(seats) < 2L) return(empty)
  xs <- xc[colSums(d[xc]) >= min_votes]; if (!length(xs)) return(empty)
  fit <- function(dd) {
    X <- as.matrix(dd[xs]); sw <- sqrt(dd$w)
    ba <- tryCatch(qr.coef(qr(X * sw), dd$z * sw), error = function(e) NULL)
    if (is.null(ba)) return(rep(NA_real_, length(xs)))
    ba <- unname(ba)
    if (!isTRUE(opv)) return(ba)
    bb <- tryCatch(qr.coef(qr(X * sw), dd$zb * sw), error = function(e) NULL)
    if (is.null(bb)) return(ba)
    bb <- unname(bb)
    live <- pmax(0, ba) + pmax(0, bb)
    ifelse(live > 0.05, pmax(0, ba) / live, ba)
  }
  b0 <- fit(d)
  old_seed <- if (exists(".Random.seed", envir = globalenv())) get(".Random.seed", envir = globalenv()) else NULL
  on.exit(if (is.null(old_seed)) suppressWarnings(rm(".Random.seed", envir = globalenv())) else assign(".Random.seed", old_seed, envir = globalenv()), add = TRUE)
  set.seed(20261205L)
  bs <- t(vapply(seq_len(n_boot), function(i) { idx <- unlist(lapply(sample(seats, replace = TRUE), function(s) which(d$seat == s))); fit(d[idx, , drop = FALSE]) }, numeric(length(xs))))
  # (the caller's random-number stream is put back by the on.exit above, on an error too)
  out <- lapply(seq_along(xs), function(j) {
    if (is.na(b0[j])) return(NULL)
    data.table::data.table(pair = paste(a, b, sep = "|"), a = a, b = b, from = xs[j], share_a = min(0.99, max(0.01, b0[j])),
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

#' Where each class's votes go between three survivors, from the commission's three-candidate counts by voting centre
#'
#' The only direct evidence of a three-way split (6 Dec 2026). The pair flows above cannot see it: the Labor v Greens booths
#' gave One Nation to Labor over the Greens 0.14 (se 0.31), while the Ivanhoe and Williamstown three-candidate counts show
#' One Nation's votes going 0.95 to the Liberal, and the others' and independents' votes 0.72 and 0.64 to the Greens. Each
#' centre's votes passed to a survivor are regressed on the excluded candidates' first preferences by class (no intercept,
#' weights 1 / votes thrown), over every workbook whose three candidates are exactly `tri`.
#' @param books List of [night_3cp_booth_read()] tables (`seat, unit, cand, party, fp, flow`), or a folder of the workbooks.
#' @param live The live first-preference table (`district, booth, party, votes`).
#' @param tri The three surviving classes.
#' @param min_units Fewest matched centres.
#' @param n_boot Bootstrap draws for the se (centres resampled; `set.seed` fixed, the caller's stream restored).
#' @return data.table `from, to, share, se, votes` (the class's first preferences in the matched centres), `units, seats`;
#'   shares are the raw coefficients (can sit a little outside 0-1). Empty when too few centres match.
#' @export
night_3way_flow_est <- function(books, live, tri = c("ALP", "GRN", "LNP"), min_units = 20L, n_boot = 200L) {
  empty <- data.table::data.table(from = character(), to = character(), share = numeric(), se = numeric(), votes = numeric(), units = integer(), seats = integer())
  if (is.character(books)) books <- lapply(list.files(books, pattern = "[.]xlsx?$", full.names = TRUE), function(f) tryCatch(night_3cp_booth_read(f), error = function(e) { message("T3W9! ", basename(f), " not read for the three-way flow: ", conditionMessage(e)); NULL }))
  books <- Filter(function(b) !is.null(b) && nrow(b), books)
  if (!length(books) || is.null(live) || !nrow(live)) return(empty)
  L <- data.table::as.data.table(live); L[is.na(votes), votes := 0]; L[, cls := classify_party(party)]
  rows <- list()
  for (b in books) {
    b <- data.table::as.data.table(b); b[, cls := classify_party(party)]
    if (!setequal(unique(b$cls), tri) || data.table::uniqueN(b$cand) != 3L) next
    sx <- b$seat[1]; Ls <- L[L$district == sx & !L$cls %in% tri]
    for (u in intersect(unique(b$unit), unique(Ls$booth))) {
      bu <- b[b$unit == u]; lu <- Ls[Ls$booth == u, list(v = sum(votes)), by = "cls"]
      thrown <- sum(lu$v); got <- sum(bu$flow)
      # a centre whose three-candidate count is on older figures than the first preferences is left out, not rescaled
      if (!is.finite(thrown) || thrown < 20 || !is.finite(got) || abs(got - thrown) / thrown > 0.15) next
      rows[[length(rows) + 1L]] <- c(list(seat = sx, unit = u, thrown = thrown), as.list(stats::setNames(bu$flow[match(tri, bu$cls)], paste0("to_", tri))),
                                     as.list(stats::setNames(lu$v, paste0("x_", lu$cls))))
    }
  }
  if (length(rows) < min_units) { message(sprintf("N3W4  three-way flow: %d workbook(s) read, %d voting centre(s) matched to first preferences (needs %d): nothing learned", length(books), length(rows), as.integer(min_units))); return(empty) }
  M <- data.table::rbindlist(rows, fill = TRUE); xc <- grep("^x_", names(M), value = TRUE)
  for (j in xc) data.table::set(M, which(is.na(M[[j]])), j, 0)
  xc <- xc[vapply(xc, function(j) sum(M[[j]]) > 0, TRUE)]
  if (!length(xc) || nrow(M) <= length(xc)) return(empty)
  fit <- function(d) { X <- as.matrix(d[, xc, with = FALSE]); w <- sqrt(1 / pmax(d$thrown, 1))
    vapply(paste0("to_", tri), function(y) { co <- qr.coef(qr(X * w), d[[y]] * w); co[is.na(co)] <- NA_real_; co }, numeric(length(xc))) }
  est <- matrix(fit(M), nrow = length(xc), dimnames = list(xc, tri))
  old_seed <- if (exists(".Random.seed", envir = globalenv(), inherits = FALSE)) get(".Random.seed", envir = globalenv()) else NULL
  on.exit(if (is.null(old_seed)) suppressWarnings(rm(".Random.seed", envir = globalenv())) else assign(".Random.seed", old_seed, envir = globalenv()), add = TRUE)
  set.seed(20261206L)
  B <- vapply(seq_len(n_boot), function(i) c(fit(M[sample.int(nrow(M), replace = TRUE)])), numeric(length(xc) * length(tri)))
  se <- matrix(apply(B, 1L, stats::sd, na.rm = TRUE), nrow = length(xc), dimnames = list(xc, tri))
  out <- data.table::rbindlist(lapply(xc, function(j) data.table::data.table(from = sub("^x_", "", j), to = tri, share = unname(est[j, ]), se = unname(se[j, ]),
                                                                              votes = sum(M[[j]]), units = nrow(M), seats = data.table::uniqueN(M$seat))))
  out[is.finite(out$share) & is.finite(out$se)]
}

#' Move the three-way split inside each preference cell toward the counted one
#'
#' For a cell `"<class>|<survivors>"` whose survivors include all three of the estimate's classes: the votes the cell gives
#' those three keep their total, and their split moves toward [night_3way_flow_est()]'s by precision, not by votes:
#' weight `tau^2 / (tau^2 + (se_mult x se)^2)`, `se` the largest of the class's three. Every other survivor is untouched.
#' @param cells Named list of preference cells (named numeric vectors), as in the flow model.
#' @param est [night_3way_flow_est()] output.
#' @param tau Prior sd of a cell's share (0.15, a starting value).
#' @param se_mult Multiplier on the centre-bootstrap se (2, a starting value: the centres come from a handful of seats).
#' @param classes Classes whose cells move.
#' @return `cells`, moved where an estimate applies; a cell with an NA or a zero total is left alone.
#' @export
night_3way_flow_apply <- function(cells, est, tau = 0.15, se_mult = 2, classes = c("ONP", "OTH", "IND")) {
  if (is.null(est) || !nrow(est) || !length(cells)) return(cells)
  tri <- unique(est$to)
  for (k in names(cells)[grepl("|", names(cells), fixed = TRUE)]) {
    ex <- substr(k, 1L, regexpr("|", k, fixed = TRUE) - 1L); old <- cells[[k]]
    if (!ex %in% classes || !is.numeric(old) || !all(tri %in% names(old))) next
    e <- est[est$from == ex]; e <- e[match(tri, e$to)]
    if (nrow(e) != length(tri) || anyNA(e$share) || anyNA(e$se)) next
    tot <- sum(old[tri]); if (!is.finite(tot) || tot <= 0) next
    p <- pmax(0.005, e$share); p <- p / sum(p)
    # The estimate is where the class's votes END UP among the three. The count passes them on one exclusion at a time, so
    # the share this cell gives another survivor (One Nation, say) later takes THAT class's split (0.95 to the Liberal).
    # So with other survivors in the cell the WHOLE cell moves: where the cell's votes end up now (direct plus passed on)
    # is u, the estimate is t, and each of the three's ratio r = t / u scales its direct share AND the share of any other
    # survivor that feeds it (One Nation's share scales with the Liberal's ratio), so the cell does not change which of
    # those two leads the other. The direct shares are then what is left of t after the passed-on votes.
    w <- tau^2 / (tau^2 + (se_mult * max(e$se))^2)
    xs <- setdiff(names(old), tri); xs <- xs[is.finite(old[xs]) & old[xs] > 0]
    new <- old
    if (!length(xs)) new[tri] <- p * tot else {
      all_t <- tot + sum(old[xs])
      PX <- vapply(xs, function(x) { ex_e <- est[est$from == x]; ex_e <- ex_e[match(tri, ex_e$to)]
        if (nrow(ex_e) == length(tri) && !anyNA(ex_e$share)) { z <- pmax(0.005, ex_e$share); z / sum(z) } else unname(old[tri] / tot) }, numeric(length(tri)))
      PX <- matrix(PX, nrow = length(tri))                       # tri x other survivors: where each other survivor's votes end up
      u <- unname(old[tri]) + as.vector(PX %*% old[xs]); tt <- p * all_t
      r <- ifelse(u > 0, tt / u, 1)
      qx <- old[xs] * as.vector(crossprod(PX, r))                # each other survivor's share, scaled by the ratios of those it feeds
      direct <- pmax(0.005 * all_t, tt - as.vector(PX %*% qx))
      new[xs] <- qx; new[tri] <- direct; new <- new * all_t / sum(new[c(tri, xs)])
    }
    nn <- old; mv <- c(tri, xs); nn[mv] <- w * new[mv] + (1 - w) * old[mv]
    if (all(is.finite(nn))) cells[[k]] <- nn
  }
  cells
}

#' Move one class's split between two survivors toward the counted one, by precision
#'
#' The Greens v Liberal companion of [night_ag_flow_apply()] (6 Dec 2026): `est` is [night_ag_flow_est()] run with
#' `a = "GRN", b = "LNP"` (Labor's votes went 0.745 to the Greens over the Liberal in 211 booths of 10 seats, seat-bootstrap
#' se 0.086). In every cell `"<class>|<survivors>"` where both `a` and `b` survive, the a:b split moves toward the estimate
#' with weight `tau^2 / (tau^2 + se^2)`; their total and every other survivor are kept.
#' @param cells Named list of preference cells.
#' @param est [night_ag_flow_est()] output for one pair.
#' @param classes Classes whose cells move (default Labor's).
#' @param tau Prior sd of a cell's share (0.15, a starting value).
#' @return `cells`, moved where an estimate applies; a cell with an NA or a zero total is left alone.
#' @export
night_pair_flow_apply <- function(cells, est, classes = "ALP", tau = 0.15) {
  if (is.null(est) || !nrow(est) || !length(cells)) return(cells)
  a <- est$a[1]; b <- est$b[1]
  for (k in names(cells)[grepl("|", names(cells), fixed = TRUE)]) {
    ex <- substr(k, 1L, regexpr("|", k, fixed = TRUE) - 1L); old <- cells[[k]]
    if (!ex %in% classes || !is.numeric(old) || !all(c(a, b) %in% names(old))) next
    e <- est[est$from == ex]
    if (nrow(e) != 1L || !is.finite(e$share_a) || !is.finite(e$se)) next
    tot <- old[[a]] + old[[b]]; if (!is.finite(tot) || tot <= 0) next
    w <- tau^2 / (tau^2 + e$se^2)
    p1 <- w * e$share_a + (1 - w) * old[[a]] / tot
    nn <- old; nn[[a]] <- p1 * tot; nn[[b]] <- (1 - p1) * tot
    if (all(is.finite(nn))) cells[[k]] <- nn
  }
  cells
}

#' Estimate live booth-level preference flows across ALL observed finalist pairs
#'
#' Generalizes [night_ag_flow_est()] beyond hardcoded ALP/GRN or ALP/LNP/ONP
#' pairs by discovering every two-candidate pairing present in `tcp` (including
#' `IND`, `ONP`, `GRN`, `ALP`, `LNP` contests) and running seat-bootstrapped
#' booth regression per pair (OPV-aware when `opv = TRUE`).
#'
#' @inheritParams night_ag_flow_est
#' @return Combined `data.table` of pair-specific class flow estimates.
#' @export
night_all_pair_flows_est <- function(tcp, fp, units, min_units = 20L, min_votes = 1000, n_boot = 200L, opv = FALSE) {
  empty <- data.table::data.table(pair = character(), a = character(), b = character(), from = character(), share_a = numeric(), se = numeric(), units = integer(), votes = numeric(), seats = integer())
  if (is.null(tcp) || !nrow(tcp) || is.null(fp) || !nrow(fp) || !length(units)) return(empty)
  TT <- data.table::as.data.table(tcp)
  TT[is.na(votes), votes := 0]
  TT[, cls := classify_party(party_raw)]
  by_seat <- TT[votes > 0, list(v = sum(votes)), by = c("district", "cls")]
  seat_pairs <- by_seat[, if (.N == 2L) list(pair = paste(sort(cls), collapse = "|")) else NULL, by = "district"]
  if (!nrow(seat_pairs)) return(empty)
  pair_counts <- seat_pairs[, list(n_seats = .N), by = "pair"][n_seats >= 2L]
  if (!nrow(pair_counts)) return(empty)
  parts <- lapply(pair_counts$pair, function(pr) {
    ab <- strsplit(pr, "|", fixed = TRUE)[[1]]
    night_ag_flow_est(tcp, fp, units, min_units = min_units, min_votes = min_votes, n_boot = n_boot, a = ab[1], b = ab[2], opv = opv)
  })
  parts <- Filter(function(z) !is.null(z) && nrow(z) > 0L, parts)
  if (!length(parts)) empty else data.table::rbindlist(parts, use.names = TRUE)
}

#' Apply multi-pair precision-weighted flow updates from [night_all_pair_flows_est()]
#'
#' @param cells Named list of preference cells.
#' @param est Combined output of [night_all_pair_flows_est()].
#' @param tau Prior sd of a cell's share (default 0.15).
#' @return Updated `cells`.
#' @export
night_all_pair_flows_apply <- function(cells, est, tau = 0.15) {
  if (is.null(est) || !nrow(est) || !length(cells)) return(cells)
  for (pr in unique(est$pair)) {
    sub <- est[est$pair == pr]
    cells <- night_pair_flow_apply(cells, sub, classes = unique(sub$from), tau = tau)
  }
  cells
}
