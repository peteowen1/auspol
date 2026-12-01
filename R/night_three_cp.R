# THREE-CANDIDATE COUNTS (30 Nov 2026, 10:40pm; Pete: "wait we ignore entirely????? i thought we'd stopped throwing data
# out like that"). In a seat where the VEC has replaced its two-candidate count with a three-candidate one (Ivanhoe and
# Williamstown from 30 Nov), the count says how the other candidates' votes split between the last three. That split
# moves the seat's own preference cells before the simulation: each of the three gets a pull (a log multiplier on its
# share of every cell in the seat where it survives with another of the three), sized so the cells' implied split of the
# others' votes matches the count, shrunk toward the cells' own split by the sample's size (kappa pseudo-votes).
# Off with NIGHT_TCP_3CP=0. File: NIGHT_TCP_3CP (default tcp-3cp.json beside NIGHT_TCP_SEAT_TOTALS), from check_tcp.py.

.night_three_cp_file <- function() {
  f <- Sys.getenv("NIGHT_TCP_3CP")
  if (identical(f, "0")) return(NULL)
  if (!nzchar(f)) { t2 <- Sys.getenv("NIGHT_TCP_SEAT_TOTALS"); if (!nzchar(t2)) return(NULL); f <- file.path(dirname(t2), "tcp-3cp.json") }
  if (!file.exists(f)) return(NULL)
  d <- tryCatch(jsonlite::fromJSON(f, simplifyVector = FALSE), error = function(e) { message("NT3C! ", f, " not read: ", conditionMessage(e)); NULL })
  if (is.null(d) || !length(d$seats)) return(NULL)
  d
}

# NIGHT_3CP_KAPPA, the prior strength in counted votes; an empty or invalid value falls back to 50 rather than NA,
# which would blank every pulled cell (review 1 Dec 2026)
.night_3cp_kappa <- function() {
  k <- suppressWarnings(as.numeric(Sys.getenv("NIGHT_3CP_KAPPA", "50")))
  if (length(k) == 1L && is.finite(k) && k >= 0) k else 50
}

#' Pull a seat's preference cells toward the VEC's three-candidate count
#'
#' @param ov Per-seat cell list (`st$htv_ov`, or one of the how-to-vote mixes), named by seat.
#' @param shares Seat x class matrix of first preferences (percent).
#' @param three The parsed three-candidate file (`seats` -> list of `party`, `fp`, `flow`, `total`).
#' @param kappa Prior strength in votes: the cells' own split counts as this many others' votes.
#' @return `ov` with the seats moved; attribute `detail` (one row per seat and party).
#' @export
night_three_cp_apply <- function(ov, shares, three, kappa = .night_3cp_kappa()) {
  if (is.null(ov) || is.null(three) || !length(three$seats)) return(ov)
  det <- list()
  for (s in intersect(names(three$seats), rownames(shares))) {
    rows <- three$seats[[s]]
    cl <- classify_party(vapply(rows, function(r) as.character(r$party %||% ""), ""))
    if (length(unique(cl)) != 3L || is.null(ov[[s]])) next
    fl <- vapply(rows, function(r) as.numeric(r$flow), 0); n <- sum(fl)
    if (!is.finite(n) || n <= 0) next
    S <- sort(cl); key3 <- paste(S, collapse = "+")
    cells <- ov[[s]]
    # the cells' own split of the others' votes at the three-candidate stage, weighted by each other class's first preferences
    oth <- setdiff(colnames(shares)[shares[s, ] > 0], S)
    g <- stats::setNames(rep(0, 3), S); wsum <- 0
    for (x in oth) { v <- cells[[paste0(x, "|", key3)]]
      if (is.numeric(v) && all(S %in% names(v)) && sum(v[S]) > 0) { g <- g + shares[s, x] * v[S] / sum(v[S]); wsum <- wsum + shares[s, x] } }
    if (wsum <= 0) next
    g <- g / wsum
    q <- stats::setNames(fl[match(S, cl)] / n, S)
    qh <- (n * q + kappa * g) / (n + kappa)
    u <- log(pmax(qh, 1e-6) / pmax(g, 1e-6)); u <- u - mean(u)
    moved <- 0L
    for (nm in names(cells)) {
      v <- cells[[nm]]; if (!is.numeric(v) || is.null(names(v))) next
      inS <- intersect(names(v), S); if (length(inS) < 2L) next
      tot <- sum(v[inS]); if (!is.finite(tot) || tot <= 0) next
      v2 <- v[inS] * exp(u[inS]); v[inS] <- v2 / sum(v2) * tot
      cells[[nm]] <- v; moved <- moved + 1L
    }
    ov[[s]] <- cells
    det[[length(det) + 1]] <- data.table::data.table(seat = s, party = S, sample_others = n, model_split = round(g, 3), count_split = round(q, 3),
                                                     used_split = round(qh, 3), pull = round(u, 3), cells_moved = moved)
  }
  attr(ov, "three_cp") <- if (length(det)) data.table::rbindlist(det) else NULL
  ov
}
