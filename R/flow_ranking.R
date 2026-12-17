# ONE RANKING MODEL FOR PREFERENCE FLOWS (AUSPOL_FLOW_RANKING; docs/plans/prereg-flow-ranking-model-2026-12-01.md).
#
# Pete, 1 Dec 2026: replace the fallback chain (exact cell, superset, pairwise, pooled) with ONE fitted model of each
# party's voters' full ranking of the candidates, so every exclusion at every stage and the Senate ballot orders are
# evidence about the same rankings.
#
# For each excluded class X its voters are a MIXTURE of G groups. Group g has a share pi_g and a worth per class,
# theta_g[k] = mu[k] + delta_g[k]; a group-g voter choosing among survivors S picks k with probability
# exp(theta_g[k]) / sum over S (Plackett-Luce). The predicted split over S is the pi-weighted sum of the groups'
# splits. G = 1 is "drop and rescale" (independence of irrelevant alternatives); with G > 1 the split between B and C
# depends on whether A is still alive, because the voters who would have chosen A are not a random sample.
#
# Evidence for X, one likelihood:
#   House   every exclusion of X at every stage: the observed split over its survivors, weighted
#           votes^alpha * 0.5^(age / hl) * place (same jurisdiction) * stage_w (4+ survivors)
#   Senate  ballots whose first preference is class X: the order in which they rank Labor, the Coalition, the Greens
#           and One Nation (own party removed, unranked = not observed), a chain of choices under the same groups;
#           each (Senate election, state) block weighted lambda * ballots^alpha * the same recency / place factors.
#           Senate worths carry an offset gamma[k], shrunk to 0: Senate papers are first-preference voters, a House
#           pile also holds inherited ballots.
# Shrinkage, no cliffs: delta toward 0 (thin evidence falls back to G = 1), mu toward a pooled all-classes vector plus
# an own-class term, gamma toward 0, mixing logits toward equal. Deterministic: fixed start, L-BFGS.
#
# TIME-FORWARD: flow_ranking_fit() stops (FRK9!) if any event or Senate block is dated on or after the target's polling
# day; flow_ranking_for() does the filtering for callers.

.FR_CLASSES <- c("ALP", "LNP", "GRN", "ONP", "IND", "OTH", "OTH_RIGHT")
.FR_SEN_TOKENS <- c(ALP = "ALP", COAL = "LNP", GRN = "GRN", ONP = "ONP")
# Prior sds (logit scale), fixed in the prereg before any score; docs/CONSTANTS.md.
.FR_PRIOR <- list(sd_delta = 0.5, sd_mu = 1, sd_gamma = 0.5, sd_mix = 1.5, sd_mu0 = 3)
# Fixed, deterministic starting directions for the groups (a mixture has local optima; every refit must be identical):
# group 1 leans left, group 2 right, group 3 away from the major parties.
.FR_INIT <- rbind(c(ALP = 1, LNP = -1, GRN = 1, ONP = -1, IND = 0, OTH = 0.3, OTH_RIGHT = -0.6),
                  c(ALP = -1, LNP = 1, GRN = -1, ONP = 1, IND = 0, OTH = -0.3, OTH_RIGHT = 0.6),
                  c(ALP = -0.5, LNP = -0.5, GRN = 0, ONP = 0.5, IND = 1, OTH = 0.5, OTH_RIGHT = 0.5)) * 0.5
.fr_cache <- new.env(parent = emptyenv())

# NAT is read as LNP (the transfer files carry no NAT destination; the feature file and the simulator can).
.fr_class <- function(x) { x <- as.character(x); x[x == "NAT"] <- "LNP"; x }

#' Exclusion events for the ranking model, from transfer rows
#'
#' One event per (election, seat, round, excluded class): the votes each surviving class received. Exhausted votes
#' are left out; an event needs two or more receiving classes (the 30 Nov framework's event, scripts/flow_baseline_blend.py).
#' @param tx data.frame `election`, `seat`, `round`, `from`, `to`, `votes`.
#' @return list `key` (data.frame election, seat, round, from), `V` (events x classes votes matrix, columns
#'   `.FR_CLASSES`), `day` (Date), `region`.
#' @keywords internal
flow_ranking_events <- function(tx) {
  need <- c("election", "seat", "round", "from", "to", "votes")
  miss <- setdiff(need, names(tx))
  if (length(miss)) stop("FRK9! transfers missing column(s): ", paste(miss, collapse = ", "), call. = FALSE)
  d <- data.frame(election = as.character(tx$election), seat = as.character(tx$seat), round = as.character(tx$round),
                  from = .fr_class(tx$from), to = .fr_class(tx$to), votes = as.numeric(tx$votes), stringsAsFactors = FALSE)
  d <- d[!(d$to %in% c("EXH", "EXHAUSTED", "")) & is.finite(d$votes) & d$votes > 0, , drop = FALSE]
  bad <- setdiff(unique(c(d$from, d$to)), .FR_CLASSES)
  if (length(bad)) stop("FRK9! unknown class(es) in transfers: ", paste(bad, collapse = ", "), call. = FALSE)
  ev_id <- paste(d$election, d$seat, d$round, d$from, sep = "\r")
  ids <- unique(ev_id)
  V <- matrix(0, length(ids), length(.FR_CLASSES), dimnames = list(NULL, .FR_CLASSES))
  ri <- match(ev_id, ids); ci <- match(d$to, .FR_CLASSES)
  agg <- tapply(d$votes, list(ri, ci), sum)
  rr <- as.integer(rownames(agg)); cc <- as.integer(colnames(agg))
  agg[is.na(agg)] <- 0
  V[rr, cc] <- agg
  first <- match(ids, ev_id)
  key <- data.frame(election = d$election[first], seat = d$seat[first], round = d$round[first], from = d$from[first],
                    stringsAsFactors = FALSE)
  keep <- rowSums(V > 0) >= 2L
  key <- key[keep, , drop = FALSE]; rownames(key) <- NULL
  list(key = key, V = V[keep, , drop = FALSE], day = .fc_dates(key$election), region = sub("[0-9]+$", "", key$election))
}

#' Every transfer file's exclusion events (the 13 files of the flow research), memoised on the files' stamps
#' @return [flow_ranking_events()] output.
#' @keywords internal
flow_ranking_events_all <- function() {
  req_files <- election_data_path(.FC_FILES)
  if (!all(file.exists(req_files))) stop("FRK9! missing transfer file(s): ", paste(basename(req_files[!file.exists(req_files)]), collapse = ", "), call. = FALSE)
  files <- .fc_transfer_paths()
  stamp <- paste(files, file.size(files), as.numeric(file.mtime(files)), collapse = "|")
  if (!identical(.fr_cache$ev_stamp, stamp)) {
    tx <- data.table::rbindlist(lapply(files, function(f) data.table::fread(f, showProgress = FALSE,
                                                                             select = c("election", "seat", "round", "from", "to", "votes"))))
    .fr_cache$ev <- flow_ranking_events(tx); .fr_cache$ev_stamp <- stamp
  }
  .fr_cache$ev
}

#' Senate ballot orders by first-preference class, every four-order file
#'
#' @param dir Directory of `senate-four-order-<year>-<STATE>.csv` (scripts/senate_four_order.py).
#' @return data.frame `election` (e.g. "fed2022"), `state`, `from` (our class), `ord` (classes ranked, own party
#'   removed, joined by ">"), `n` (ballots), `day`; rows with nothing ranked beyond the own party dropped.
#' @keywords internal
flow_ranking_senate <- function(dir = file.path(pkg_root(), "external", "reference", "upper-house", "derived")) {
  files <- sort(list.files(dir, pattern = "^senate-four-order-[0-9]{4}-[A-Z]+[.]csv$", full.names = TRUE))
  if (!length(files)) stop("FRK9! no senate-four-order files in ", dir, " -- run scripts/senate_four_order_all.sh", call. = FALSE)
  stamp <- paste(files, file.size(files), as.numeric(file.mtime(files)), collapse = "|")
  if (identical(.fr_cache$sen_stamp, stamp)) return(.fr_cache$sen)
  out <- lapply(files, function(f) {
    B <- data.table::fread(f, colClasses = c(order = "character"), showProgress = FALSE)
    B <- as.data.frame(B)
    B$order[is.na(B$order)] <- ""
    yr <- sub("^senate-four-order-([0-9]{4})-.*$", "\\1", basename(f))
    fr <- .fr_class(classify_party(B$first_name))
    ord <- vapply(seq_len(nrow(B)), function(i) {
      tk <- strsplit(B$order[i], ">", fixed = TRUE)[[1]]
      cl <- unname(.FR_SEN_TOKENS[tk])
      if (anyNA(cl)) stop("FRK9! unknown Senate token in ", basename(f), ": ", B$order[i], call. = FALSE)
      paste(cl[cl != fr[i]], collapse = ">")
    }, "")
    a <- stats::aggregate(B$n, list(state = B$state, from = fr, ord = ord), sum)
    names(a)[4] <- "n"
    a$election <- paste0("fed", yr)
    a[nzchar(a$ord) & a$from %in% .FR_CLASSES, c("election", "state", "from", "ord", "n")]
  })
  S <- do.call(rbind, out)
  S$day <- .fc_dates(S$election)
  rownames(S) <- NULL
  .fr_cache$sen <- S; .fr_cache$sen_stamp <- stamp
  S
}

# Choice steps of a set of rankings for excluded class X: one row per choice that had two or more options.
.fr_steps <- function(ords, from) {
  avail0 <- setdiff(unname(.FR_SEN_TOKENS), from)
  so <- integer(0); ch <- integer(0); mk <- list()
  for (o in seq_along(ords)) {
    v <- strsplit(ords[o], ">", fixed = TRUE)[[1]]
    if (anyDuplicated(v) || !all(v %in% avail0)) stop("FRK9! bad Senate order for ", from, ": ", ords[o], call. = FALSE)
    rem <- avail0
    for (x in v) {
      if (length(rem) >= 2L) {
        so <- c(so, o); ch <- c(ch, match(x, .FR_CLASSES)); mk[[length(mk) + 1L]] <- .FR_CLASSES %in% rem
      }
      rem <- setdiff(rem, x)
    }
  }
  list(ord = so, ch = ch, mask = if (length(mk)) do.call(rbind, mk) else matrix(FALSE, 0, length(.FR_CLASSES)))
}

.fr_unpack <- function(par, K, G, n_gam) {
  mu <- par[seq_len(K)]; pos <- K
  if (G > 1L) {
    delta <- matrix(par[pos + seq_len(G * K)], G, K); pos <- pos + G * K
    a <- par[pos + seq_len(G - 1L)]; pos <- pos + G - 1L
  } else { delta <- matrix(0, 1L, K); a <- numeric(0) }
  gam <- if (n_gam) par[pos + seq_len(n_gam)] else numeric(0)
  la <- c(0, a); pi <- exp(la - max(la)); pi <- pi / sum(pi)
  list(mu = mu, delta = delta, a = a, gam = gam, pi = pi)
}

# Rows of a masked softmax: P[e, k] = mask[e, k] exp(u[k]) / sum_k
.fr_softmax <- function(u, mask) {
  E <- mask * rep(exp(u - max(u)), each = nrow(mask))
  E / rowSums(E)
}

# Negative log posterior and its gradient for one excluded class. d: A (shares), M (mask), w (event weights),
# steps (Senate), v (Senate order weights), sen_idx (class columns with a Senate offset), m0 (prior mean of mu), G, pri.
.fr_objective <- function(par, d) {
  K <- ncol(d$M); G <- d$G; n_gam <- length(d$sen_idx)
  p <- .fr_unpack(par, K, G, n_gam)
  g_theta <- matrix(0, G, K); h <- numeric(G); val <- 0; g_gam <- numeric(n_gam)
  if (nrow(d$M)) {
    Pg <- lapply(seq_len(G), function(g) .fr_softmax(p$mu + p$delta[g, ], d$M))
    P <- Reduce(`+`, Map(function(x, y) x * y, Pg, p$pi))
    pos <- d$A > 0
    val <- val - sum((d$w * d$A)[pos] * log(P[pos]))
    R <- matrix(0, nrow(P), K); R[pos] <- (d$w * d$A)[pos] / P[pos]
    for (g in seq_len(G)) {
      rp <- rowSums(R * Pg[[g]])
      g_theta[g, ] <- g_theta[g, ] - p$pi[g] * colSums(Pg[[g]] * (R - rp))
      h[g] <- h[g] + sum(rp)
    }
  }
  if (length(d$v)) {
    st <- d$steps; S <- length(st$ch); O <- length(d$v)
    gfull <- numeric(K); gfull[d$sen_idx] <- p$gam
    oh <- matrix(0, S, K); oh[cbind(seq_len(S), st$ch)] <- 1
    Ps <- vector("list", G); logL <- matrix(0, O, G)
    for (g in seq_len(G)) {
      Ps[[g]] <- .fr_softmax(p$mu + p$delta[g, ] + gfull, st$mask)
      lp <- log(Ps[[g]][cbind(seq_len(S), st$ch)])
      logL[, g] <- as.numeric(rowsum(lp, st$ord, reorder = TRUE))
    }
    mx <- apply(logL, 1, max)
    Lr <- exp(logL - mx)                       # relative likelihood per group
    Lm <- as.numeric(Lr %*% p$pi)
    val <- val - sum(d$v * (log(Lm) + mx))
    for (g in seq_len(G)) {
      rho <- p$pi[g] * Lr[, g] / Lm
      om <- (d$v * rho)[st$ord]
      gs <- -colSums(om * (oh - Ps[[g]]))
      g_theta[g, ] <- g_theta[g, ] + gs
      g_gam <- g_gam + gs[d$sen_idx]
      h[g] <- h[g] + sum(d$v * Lr[, g] / Lm)
    }
  }
  pri <- d$pri
  val <- val + 0.5 * sum((p$mu - d$m0)^2) / pri$sd_mu^2
  grad <- colSums(g_theta) + (p$mu - d$m0) / pri$sd_mu^2
  if (G > 1L) {
    val <- val + 0.5 * sum(p$delta^2) / pri$sd_delta^2 + 0.5 * sum(p$a^2) / pri$sd_mix^2
    g_la <- -p$pi * (h - sum(p$pi * h))
    grad <- c(grad, as.numeric(g_theta + p$delta / pri$sd_delta^2), g_la[-1L] + p$a / pri$sd_mix^2)
  }
  if (n_gam) {
    val <- val + 0.5 * sum(p$gam^2) / pri$sd_gamma^2
    grad <- c(grad, g_gam + p$gam / pri$sd_gamma^2)
  }
  list(value = val, gradient = grad)
}

# L-BFGS on an objective returning value and gradient together (cached so each point is computed once).
.fr_optim <- function(par0, d, scale) {
  last <- new.env(parent = emptyenv())
  ev <- function(par) {
    if (!identical(last$par, par)) { last$o <- .fr_objective(par, d); last$par <- par }
    last$o
  }
  o <- stats::optim(par0, function(p) ev(p)$value / scale, function(p) ev(p)$gradient / scale, method = "L-BFGS-B",
                    control = list(maxit = 1000L, factr = 1e6, pgtol = 0, lmm = 10L))
  o
}

# Pooled stage: one worth vector for every excluded class plus an own-class term (a class's votes reaching another
# candidate of the same class). The prior mean of each class's own mu.
.fr_fit_pooled <- function(A, M, w, own, pri) {
  K <- ncol(M)
  if (!nrow(M)) return(list(mu0 = numeric(K), beta = 0))
  fn <- function(par) {
    U <- rep(par[seq_len(K)], each = nrow(M)) + par[K + 1L] * own
    E <- M * exp(U - max(U)); P <- E / rowSums(E)
    pos <- A > 0
    val <- -sum((w * A)[pos] * log(P[pos])) + 0.5 * sum(par^2) / pri$sd_mu0^2
    D <- w * (P - A)                             # d(-loglik)/dU for a softmax with share targets
    list(value = val, gradient = c(colSums(D), sum(D * own)) + par / pri$sd_mu0^2)
  }
  last <- new.env(parent = emptyenv())
  ev <- function(par) { if (!identical(last$par, par)) { last$o <- fn(par); last$par <- par }; last$o }
  sc <- sum(w) + 1
  o <- stats::optim(numeric(K + 1L), function(p) ev(p)$value / sc, function(p) ev(p)$gradient / sc, method = "L-BFGS-B",
                    control = list(maxit = 1000L, factr = 1e6, pgtol = 0))
  list(mu0 = o$par[seq_len(K)], beta = o$par[K + 1L])
}

#' Fit the ranking model for one target election
#'
#' @param ev Exclusion events ([flow_ranking_events()]), ALL dated before the target's polling day.
#' @param senate Senate orders ([flow_ranking_senate()]) dated before the target, or `NULL` / zero rows for none.
#' @param target_election Label, e.g. "vic2026" (its polling day and jurisdiction set the weights).
#' @param G Number of voter groups per excluded class (1 = plain Plackett-Luce, i.e. drop and rescale).
#' @param lambda Senate weight (0 = House only).
#' @param stage_w Weight multiplier for exclusions with four or more survivors.
#' @param hl Recency half-life, years. `place`: multiplier for the same jurisdiction. `alpha`: votes exponent.
#' @param target_day Polling day; default from the label.
#' @param pri Prior sds.
#' @param sen_level Weight L of the Senate LEVEL rows (prereg amendment 1; 0 = none): for each excluded class other
#'   than One Nation, the latest earlier Senate election's share ranking the Coalition / Labor / the Greens above One
#'   Nation enters as an observed two-way split with no offset, weight L * papers^alpha * place * recency.
#' @param hl_onp Recency half-life for evidence involving One Nation (excluded or among the survivors, and the Senate
#'   level rows); default `hl`.
#' @param sen_own Weight of One Nation voters' OWN Senate level rows (prereg amendment 2; 0 = none): the share of One
#'   Nation papers ranking Labor / the Greens above the Coalition, as observed two-way splits in One Nation's fit.
#' @return list: `by_from` (per excluded class: `mu`, `delta`, `pi`, `gamma`, `n_events`, `w_house`, `sen_ballots`,
#'   `value`, `convergence`), `mu0`, `beta`, `classes`, `config`, `target`, `n_events`, `n_elections`, `senate_used`.
#' @keywords internal
flow_ranking_fit <- function(ev, senate = NULL, target_election, G = 2L, lambda = 1, stage_w = 1, hl = 4, place = 3,
                             alpha = 0.5, target_day = .fc_dates(target_election), pri = .FR_PRIOR, sen_level = 0,
                             hl_onp = hl, sen_own = 0) {
  G <- as.integer(G)
  if (!G %in% 1:3) stop("FRK9! G must be 1, 2 or 3", call. = FALSE)
  target_day <- as.Date(target_day)
  if (length(ev$day) && any(ev$day >= target_day))
    stop("FRK9! ", sum(ev$day >= target_day), " exclusion event(s) dated on or after the target ", target_election, " (",
         paste(utils::head(unique(ev$key$election[ev$day >= target_day]), 4), collapse = ", "), ") reached the ranking fit", call. = FALSE)
  if (!is.null(senate) && nrow(senate) && any(senate$day >= target_day))
    stop("FRK9! Senate ballots dated on or after the target ", target_election, " (",
         paste(unique(senate$election[senate$day >= target_day]), collapse = ", "), ") reached the ranking fit", call. = FALSE)
  senate_all <- senate
  if (is.null(senate) || lambda <= 0) senate <- data.frame(election = character(), state = character(), from = character(),
                                                           ord = character(), n = numeric(), day = as.Date(character()))
  region <- sub("[0-9]+$", "", target_election)
  K <- length(.FR_CLASSES)
  rec <- function(day, h = hl) if (is.finite(h) && h > 0) 0.5^(as.numeric(target_day - day) / 365.25 / h) else rep(1, length(day))
  tot <- rowSums(ev$V)
  A <- ev$V / tot; M <- (ev$V > 0) * 1
  onp_ev <- M[, "ONP"] > 0 | ev$key$from == "ONP"
  w <- tot^alpha * ifelse(onp_ev, rec(ev$day, hl_onp), rec(ev$day)) * ifelse(ev$region == region, place, 1) *
    ifelse(rowSums(M) >= 4, stage_w, 1)
  lev_all <- if (sen_level > 0 || sen_own > 0) flow_ranking_senate_level(senate_all, region) else NULL
  own <- matrix(0, nrow(M), K); if (nrow(M)) own[cbind(seq_len(nrow(M)), match(ev$key$from, .FR_CLASSES))] <- 1
  pooled <- .fr_fit_pooled(A, M, w, own * M, pri)
  by_from <- list()
  for (X in .FR_CLASSES) {
    i <- which(ev$key$from == X)
    sx <- senate[senate$from == X, , drop = FALSE]
    v <- numeric(0); steps <- NULL; sen_ballots <- 0
    if (nrow(sx)) {
      blk <- paste(sx$election, sx$state)
      nb <- tapply(sx$n, blk, sum)[blk]
      same <- region == "fed" | toupper(region) == sx$state
      wb <- lambda * nb^alpha * rec(sx$day) * ifelse(same, place, 1)
      vv <- tapply(wb * sx$n / nb, sx$ord, sum)
      ords <- sort(names(vv)); steps <- .fr_steps(ords, X)
      has <- ords %in% ords[unique(steps$ord)]         # every order has a step by construction (own removed, 3+ options)
      if (!all(has)) stop("FRK9! a Senate order with no choice step for ", X, call. = FALSE)
      v <- as.numeric(vv[ords]); sen_ballots <- sum(sx$n)
    }
    m0 <- pooled$mu0 + pooled$beta * (.FR_CLASSES == X)
    sen_idx <- if (length(v)) match(setdiff(unname(.FR_SEN_TOKENS), X), .FR_CLASSES) else integer(0)
    d <- list(A = A[i, , drop = FALSE], M = M[i, , drop = FALSE], w = w[i], steps = steps, v = v, sen_idx = sen_idx,
              m0 = m0, G = G, pri = pri)
    # SENATE LEVEL ROWS: each is one more observed two-way split between P and One Nation, with no offset.
    lev <- if (is.null(lev_all)) NULL else lev_all[lev_all$from == X, , drop = FALSE]
    lw <- if (X == "ONP") sen_own else sen_level           # One Nation's own rows have their own weight (amendment 2)
    if (!is.null(lev) && !(lw > 0)) lev <- lev[0, , drop = FALSE]
    n_lev <- if (is.null(lev)) 0L else nrow(lev)
    if (n_lev) {
      Al <- matrix(0, n_lev, K, dimnames = list(NULL, .FR_CLASSES)); Ml <- Al
      ip <- cbind(seq_len(n_lev), match(lev$p, .FR_CLASSES)); iq <- cbind(seq_len(n_lev), match(lev$q, .FR_CLASSES))
      Al[ip] <- lev$a; Al[iq] <- 1 - lev$a
      Ml[ip] <- 1; Ml[iq] <- 1
      d$A <- rbind(d$A, Al); d$M <- rbind(d$M, Ml)
      d$w <- c(d$w, lw * lev$n^alpha * place * rec(lev$day, hl_onp))
    }
    par0 <- c(m0, if (G > 1L) c(as.numeric(.FR_INIT[seq_len(G), .FR_CLASSES, drop = FALSE]), numeric(G - 1L)), numeric(length(sen_idx)))
    if (!length(i) && !length(v) && !n_lev) {
      p <- .fr_unpack(par0, K, G, length(sen_idx)); p$delta[] <- 0
      o <- list(value = 0, convergence = NA_integer_)
    } else {
      o <- .fr_optim(par0, d, scale = sum(d$w) + sum(v) + 1)
      p <- .fr_unpack(o$par, K, G, length(sen_idx))
    }
    gam <- stats::setNames(numeric(K), .FR_CLASSES); gam[sen_idx] <- p$gam
    by_from[[X]] <- list(mu = stats::setNames(p$mu, .FR_CLASSES), delta = `colnames<-`(p$delta, .FR_CLASSES), pi = p$pi,
                         gamma = gam, n_events = length(i), w_house = sum(w[i]), sen_ballots = sen_ballots,
                         sen_level = if (n_lev) stats::setNames(lev$a, lev$p) else NULL,
                         w_level = if (n_lev) sum(d$w) - sum(w[i]) else 0,
                         value = o$value, convergence = o$convergence)
  }
  list(by_from = by_from, mu0 = stats::setNames(pooled$mu0, .FR_CLASSES), beta = pooled$beta, classes = .FR_CLASSES,
       config = list(G = G, lambda = lambda, stage_w = stage_w, hl = hl, place = place, alpha = alpha, sen_level = sen_level,
                     hl_onp = hl_onp, sen_own = sen_own),
       level_from = if (is.null(lev_all) || !nrow(lev_all)) NULL else paste(lev_all$election[1], lev_all$states[1]),
       target = target_election, target_day = target_day, n_events = nrow(M), n_elections = length(unique(ev$key$election)),
       senate_used = sort(unique(senate$election)))
}

#' Senate LEVEL rows: share of each class's papers ranking P above One Nation, latest Senate election given
#'
#' The definition of `R/onp_flow_senate.R` (the shipped anchor): among papers ranking P or One Nation, P is "above"
#' when it is ranked and One Nation is unranked or lower. Target's state only (every state for a federal target); a
#' state where no paper ranks One Nation is left out. The caller passes only Senate elections dated before the target.
#' @param senate [flow_ranking_senate()] rows (already cut to before the target), or NULL.
#' @param region Target jurisdiction ("vic", "fed", ...).
#' @return data.frame `from`, `p` (LNP / ALP / GRN), `a` (share ranking p above `q`, +0.5 / +1 smoothed), `n`
#'   (papers ranking either), `q` (the other side: "ONP", or "LNP" on One Nation voters' own rows), `election`,
#'   `states`, `day`; zero rows when there is nothing to use.
#' @keywords internal
flow_ranking_senate_level <- function(senate, region) {
  empty <- data.frame(from = character(), p = character(), a = numeric(), n = numeric(), q = character(), election = character(),
                      states = character(), day = as.Date(character()), stringsAsFactors = FALSE)
  if (is.null(senate) || !nrow(senate)) return(empty)
  s <- senate[senate$day == max(senate$day), , drop = FALSE]
  if (region != "fed") s <- s[s$state == toupper(region), , drop = FALSE]
  if (!nrow(s)) return(empty)
  tk <- strsplit(s$ord, ">", fixed = TRUE)
  pos <- function(cl) vapply(tk, function(v) { j <- match(cl, v); if (is.na(j)) NA_integer_ else j }, 0L)
  po <- pos("ONP")
  has_onp <- tapply(!is.na(po), s$state, any)
  keep <- s$state %in% names(has_onp)[has_onp]
  if (!any(keep)) return(empty)
  out <- list()
  for (p in c("LNP", "ALP", "GRN")) {
    pp <- pos(p)
    either <- keep & (!is.na(pp) | !is.na(po)) & s$from != p & s$from != "ONP"
    if (!any(either)) next
    above <- !is.na(pp) & (is.na(po) | pp < po)
    n <- tapply(s$n[either], s$from[either], sum)
    k <- tapply((s$n * above)[either], s$from[either], sum)
    out[[p]] <- data.frame(from = names(n), p = p, a = as.numeric((k + 0.5) / (n + 1)), n = as.numeric(n), stringsAsFactors = FALSE)
  }
  # ONE NATION'S OWN VOTERS (prereg amendment 2): their papers rank Labor / the Greens against the Coalition. Same
  # definition: among One Nation papers ranking P or the Coalition, P is "above" when ranked and the Coalition is
  # unranked or lower. `q` is the other side of each row ("ONP" for the rows above, "LNP" here).
  for (p in names(out)) out[[p]]$q <- "ONP"
  pl <- pos("LNP")
  for (p in c("ALP", "GRN")) {
    pp <- pos(p)
    either <- keep & s$from == "ONP" & (!is.na(pp) | !is.na(pl))
    if (!any(either)) next
    above <- !is.na(pp) & (is.na(pl) | pp < pl)
    n <- sum(s$n[either]); k <- sum((s$n * above)[either])
    out[[paste0("ONP-", p)]] <- data.frame(from = "ONP", p = p, a = (k + 0.5) / (n + 1), n = n, q = "LNP", stringsAsFactors = FALSE)
  }
  if (!length(out)) return(empty)
  o <- do.call(rbind, out); rownames(o) <- NULL
  o$election <- s$election[1]; o$states <- paste(sort(unique(s$state[keep])), collapse = "+"); o$day <- s$day[1]
  o
}

#' Rows of events / Senate orders dated strictly before a day
#' @param ev [flow_ranking_events()] output. `senate`: [flow_ranking_senate()] output. `day`: Date.
#' @return list `ev`, `senate`, both cut to rows before `day`.
#' @keywords internal
flow_ranking_before <- function(ev, senate, day) {
  day <- as.Date(day)
  k <- ev$day < day
  ev2 <- list(key = ev$key[k, , drop = FALSE], V = ev$V[k, , drop = FALSE], day = ev$day[k], region = ev$region[k])
  rownames(ev2$key) <- NULL
  list(ev = ev2, senate = if (is.null(senate)) NULL else senate[senate$day < day, , drop = FALSE])
}

#' Predicted split of an excluded class's votes over a survivor mask
#'
#' @param fit [flow_ranking_fit()] output.
#' @param from Excluded class per row (NAT read as LNP).
#' @param M Logical / 0-1 matrix, rows = cells, columns = `.FR_CLASSES`: which classes survive.
#' @return Matrix of shares, rows summing to 1 over the survivors (0 elsewhere).
#' @keywords internal
flow_ranking_predict_mask <- function(fit, from, M) {
  from <- .fr_class(from)
  M <- (M > 0) * 1
  if (ncol(M) != length(.FR_CLASSES)) stop("FRK9! mask needs one column per class", call. = FALSE)
  if (any(rowSums(M) < 1)) stop("FRK9! a cell with no survivor", call. = FALSE)
  bad <- setdiff(unique(from), .FR_CLASSES)
  if (length(bad)) stop("FRK9! no ranking model for excluded class ", paste(bad, collapse = ", "), call. = FALSE)
  P <- matrix(0, nrow(M), ncol(M), dimnames = list(NULL, .FR_CLASSES))
  for (X in unique(from)) {
    i <- which(from == X); b <- fit$by_from[[X]]
    for (g in seq_along(b$pi)) P[i, ] <- P[i, ] + b$pi[g] * .fr_softmax(b$mu + b$delta[g, ], M[i, , drop = FALSE])
  }
  P
}

#' Predicted split for one cell
#' @param fit [flow_ranking_fit()] output.
#' @param from Excluded class.
#' @param surv Character vector of surviving classes (NAT allowed: it takes the LNP worth, and with LNP and NAT both
#'   alive each is its own alternative at that worth).
#' @return Named numeric vector over `surv`, summing to 1.
#' @keywords internal
flow_ranking_predict <- function(fit, from, surv) {
  cl <- .fr_class(surv); from <- .fr_class(from)
  if (!length(surv) || anyDuplicated(surv)) stop("FRK9! survivors must be a non-empty set", call. = FALSE)
  if (!all(cl %in% .FR_CLASSES) || !from %in% .FR_CLASSES)
    stop("FRK9! no ranking model for class ", paste(setdiff(c(from, cl), .FR_CLASSES), collapse = ", "), call. = FALSE)
  b <- fit$by_from[[from]]
  p <- numeric(length(cl))
  for (g in seq_along(b$pi)) {
    u <- b$mu[cl] + b$delta[g, cl]
    e <- exp(u - max(u)); p <- p + b$pi[g] * e / sum(e)
  }
  stats::setNames(as.numeric(p), surv)
}

# ---- the switch: AUSPOL_FLOW_RANKING ------------------------------------------------------------------------------
# Production setting: the prereg's c11 (three groups, Senate weight 1, no stage weight), which the nested time-forward
# choice picked for every target from wa2008 on; the model ALONE (no direct-cell blend: RANK-alone scored the same as
# RANK, -0.0003 SE 0.0009, and needs no k constants).
.FR_SHIPPED <- list(G = 3L, lambda = 1, stage_w = 1, hl = 4, place = 3, alpha = 0.5)
# AUSPOL_FLOW_RANKING_SET (prereg amendment 1): "c11" the base; "d2" the Senate sets each class's One Nation level
# (weight 4); "d5" the same with a 2-year half-life on One Nation evidence.
.FR_SETS <- list(c11 = list(sen_level = 0, hl_onp = 4, sen_own = 0), d2 = list(sen_level = 4, hl_onp = 4, sen_own = 0),
                 d5 = list(sen_level = 4, hl_onp = 2, sen_own = 0),
                 # amendment 2: d2 plus One Nation voters' own Labor / Greens v Coalition level from their Senate papers
                 e1 = list(sen_level = 4, hl_onp = 4, sen_own = 4))

#' The ranking setting the switch runs
#' @return `.FR_SHIPPED` plus the `sen_level` / `hl_onp` / `sen_own` of AUSPOL_FLOW_RANKING_SET ("c11", "d2", "d5" or
#'   "e1") and its `name`.
#' @keywords internal
flow_ranking_setting <- function() {
  m <- Sys.getenv("AUSPOL_FLOW_RANKING_SET", "c11")
  if (!m %in% names(.FR_SETS)) stop("AUSPOL_FLOW_RANKING_SET must be one of ", paste(names(.FR_SETS), collapse = ", "), ", not '", m, "'", call. = FALSE)
  c(.FR_SHIPPED, .FR_SETS[[m]], list(name = m))
}

#' Mode of the ranking-model switch
#' @return "0" (off), "fill" (the model replaces the lookup table's fallback: superset, pairwise and pooled rows) or
#'   "all" (the model replaces every shared-table cell; needs the per-seat flow trees off).
#' @keywords internal
flow_ranking_mode <- function() {
  m <- Sys.getenv("AUSPOL_FLOW_RANKING", "0")
  if (!m %in% c("0", "fill", "all")) stop("AUSPOL_FLOW_RANKING must be \"0\", \"fill\" or \"all\", not '", m, "'", call. = FALSE)
  m
}

#' The ranking model fitted for a target election from the tracked inputs, earlier elections only (memoised)
#' @param target_election Label.
#' @param cfg Setting (G, lambda, stage_w, hl, place, alpha).
#' @return [flow_ranking_fit()] output. Prints FRK1 on the first fit of a target.
#' @keywords internal
flow_ranking_for <- function(target_election, cfg = flow_ranking_setting()) {
  ev <- flow_ranking_events_all(); sen <- flow_ranking_senate()
  key <- paste(target_election, paste(unlist(cfg), collapse = "/"), .fr_cache$ev_stamp, .fr_cache$sen_stamp)
  if (!is.null(.fr_cache$fits[[key]])) return(.fr_cache$fits[[key]])
  cut <- flow_ranking_before(ev, sen, .fc_dates(target_election))
  fit <- flow_ranking_fit(cut$ev, cut$senate, target_election, G = cfg$G, lambda = cfg$lambda, stage_w = cfg$stage_w,
                          hl = cfg$hl, place = cfg$place, alpha = cfg$alpha,
                          sen_level = if (is.null(cfg$sen_level)) 0 else cfg$sen_level,
                          hl_onp = if (is.null(cfg$hl_onp)) cfg$hl else cfg$hl_onp,
                          sen_own = if (is.null(cfg$sen_own)) 0 else cfg$sen_own)
  cat(sprintf("FRK1 ranking model for %s (setting %s): %d groups, %d exclusions in %d earlier elections (latest %s), Senate ballots of %s; One Nation level %s; One Nation half-life %s years\n",
              target_election, if (is.null(cfg$name)) "custom" else cfg$name, cfg$G, fit$n_events, fit$n_elections,
              if (nrow(cut$ev$key)) cut$ev$key$election[which.max(cut$ev$day)] else "none",
              if (length(fit$senate_used)) paste(fit$senate_used, collapse = ", ") else "no election",
              if (fit$config$sen_level > 0) sprintf("set by the Senate (weight %g, %s)", fit$config$sen_level,
                                                    if (is.null(fit$level_from)) "NO usable Senate file before this election: none applied" else fit$level_from)
              else "from history only",
              format(fit$config$hl_onp)))
  if (fit$config$sen_own > 0) {
    so <- fit$by_from$ONP$sen_level
    cat(sprintf("FRK4 %s: One Nation voters' own Senate level (weight %g): %s\n", target_election, fit$config$sen_own,
                if (is.null(so)) "NO usable Senate file before this election: none applied"
                else paste(sprintf("%s over the Coalition %.1f%%", names(so), 100 * so), collapse = ", ")))
  }
  if (is.null(.fr_cache$fits)) .fr_cache$fits <- list()
  .fr_cache$fits[[key]] <- fit
  fit
}

#' Every (excluded party, survivor set) cell the simulator can ask for, from the ranking model
#' @param fit [flow_ranking_fit()] output.
#' @param parties The simulation's party columns.
#' @return Named list keyed "FROM|A+B+C" (survivors sorted, two or more), each a named vector of shares in percent,
#'   the shape of `build_flow_matrix()$conditional`. Parties the model has no class for are left out of every key.
#' @keywords internal
flow_ranking_cells <- function(fit, parties) {
  ok <- parties[.fr_class(parties) %in% .FR_CLASSES]
  out <- list()
  for (f in ok) {
    rest <- setdiff(ok, f)
    if (length(rest) < 2L) next
    for (k in seq.int(2L, length(rest))) for (s in utils::combn(rest, k, simplify = FALSE)) {
      s <- sort(s)
      out[[paste0(f, "|", paste(s, collapse = "+"))]] <- 100 * flow_ranking_predict(fit, f, s)
    }
  }
  out
}

#' Put the ranking model's cells into a flow matrix under the current AUSPOL_FLOW_RANKING mode
#'
#' Off: `matrix` returned as given. "fill": cells the shared conditional table lacks are added, so the simulator's
#' superset / pairwise / pooled fallback is never reached for a modelled party. "all": every modelled cell replaces
#' the table's. Per-seat overrides (flow trees, how-to-vote cards) still take precedence in the simulator.
#' @param matrix [build_flow_matrix()] result.
#' @param pair Target election label.
#' @param parties The simulation's party columns.
#' @return The matrix. Prints FRK2 with the cells added and replaced.
#' @keywords internal
flow_ranking_matrix <- function(matrix, pair, parties) {
  mode <- flow_ranking_mode()
  if (mode == "0") return(matrix)
  if (is.null(matrix)) {
    cat(sprintf("FRK2! %s: no flow matrix to fill (AUSPOL_FLOW_RANKING=%s has no effect on this pair)\n", pair, mode))
    return(matrix)
  }
  if (isTRUE(matrix$multiplicity)) stop("FRK9! AUSPOL_FLOW_RANKING cannot fill a multiplicity-keyed flow matrix", call. = FALSE)
  if (mode == "all" && !identical(Sys.getenv("AUSPOL_XGB_FLOWS", "1"), "0"))
    stop("FRK9! AUSPOL_FLOW_RANKING=all needs AUSPOL_XGB_FLOWS=0 (and the flow trees' companion switches off, see published_flags.R): the per-seat ",
         "flow trees take precedence over the shared table, so the arm would run the trees under this name", call. = FALSE)
  cells <- flow_ranking_cells(flow_ranking_for(pair), parties)
  if (!length(cells)) stop("FRK9! the ranking model produced no cell for parties ", paste(parties, collapse = ", "), call. = FALSE)
  had <- names(cells) %in% names(matrix$conditional)
  if (mode == "fill") {
    matrix$conditional <- c(matrix$conditional, cells[!had])
  } else {
    matrix$conditional[names(cells)] <- cells
  }
  cat(sprintf("FRK2 %s AUSPOL_FLOW_RANKING=%s: %d modelled cells over %d parties; %d added to the shared table (fallback rows no longer reached), %d already there %s\n",
              pair, mode, length(cells), length(parties), sum(!had), sum(had), if (mode == "all") "and REPLACED" else "and kept"))
  matrix
}

#' Apply the ranking model to a simulate_seat_contests() argument list (every harness's final call, via seat_state_sim())
#' @param pair Election label.
#' @param args Argument list.
#' @return Argument list; untouched when AUSPOL_FLOW_RANKING is "0".
#' @keywords internal
flow_ranking_args <- function(pair, args) {
  if (flow_ranking_mode() == "0") return(args)
  args <- seat_state_named_args(args)
  if (!is.null(args$shrink_k) && args$shrink_k > 0)
    stop("FRK9! AUSPOL_FLOW_RANKING with shrink_k > 0: the model's cells have no event count for the simulator to shrink by", call. = FALSE)
  old <- args$matrix$conditional
  m <- flow_ranking_matrix(args$matrix, pair, colnames(as.matrix(args$shares)))
  if (!is.null(m)) args$matrix <- m       # assigning NULL would DELETE the argument
  if (!is.null(args$conditional_override) && !is.null(m))
    args$conditional_override <- flow_ranking_unshadow(args$conditional_override, old, m$conditional, pair)
  args
}

#' Stop a per-seat copy of the OLD shared table from hiding the model's cells ("all" mode)
#'
#' The simulator reads a seat's own override before the shared table, and the how-to-vote step, handed no tree
#' override, copies the WHOLE shared table into every seat it touches. Under "all" those copies would hide every cell
#' the model replaced (found 1 Dec 2026: the first "all" screen ran the old table's cells in every seat of the four
#' elections with a card). Here every per-seat cell still IDENTICAL to the old table's cell takes the new one; a cell
#' the card step changed is kept. Any other mode: `ov` returned as given.
#' @param ov Per-seat override list, or NULL.
#' @param old The shared conditional table BEFORE [flow_ranking_matrix()].
#' @param new The shared conditional table after it.
#' @param pair Election label, for the FRK3 line.
#' @return `ov`, with unchanged copies of replaced cells updated. Prints FRK3.
#' @keywords internal
flow_ranking_unshadow <- function(ov, old, new, pair) {
  if (flow_ranking_mode() != "all" || is.null(ov)) return(ov)
  n_rep <- 0L; n_kept <- 0L; n_seats <- 0L
  for (i in seq_along(ov)) {
    so <- ov[[i]]
    if (is.null(so)) next
    hit <- FALSE
    for (k in intersect(names(so), names(new))) {
      if (identical(new[[k]], old[[k]])) next       # a cell the model did not replace: nothing to un-hide, not counted
      if (!is.null(old[[k]]) && identical(so[[k]], old[[k]])) { so[[k]] <- new[[k]]; n_rep <- n_rep + 1L; hit <- TRUE }
      else n_kept <- n_kept + 1L
    }
    if (hit) { ov[[i]] <- so; n_seats <- n_seats + 1L }
  }
  cat(sprintf("FRK3 %s AUSPOL_FLOW_RANKING=all: per-seat overrides: %d copies of old shared-table cells replaced by the model's in %d seat(s); %d modelled cells kept as the seat's own (changed by the how-to-vote step or another override) and so NOT the model's\n",
              pair, n_rep, n_seats, n_kept))
  ov
}
