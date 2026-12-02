# THREE-CANDIDATE COUNTS BY BOOTH (1 Dec 2026, docs/plans/more-flow-data-2026-12-01.md lane D4). For a seat on a
# three-candidate count the VEC also publishes a spreadsheet by voting centre: each centre's first preferences for the
# three, and the flows of everyone else's ballots to them, as the recheck reaches that centre's parcels. The seat total
# (R/night_three_cp.R) pools those flows by ballots counted, so a centre counted only in part, or a few centres counted
# early, speak in proportion to what happened to be counted. Here each centre's split of the others' votes is weighted by
# the centre's whole share of the seat's others' votes (from its first preferences, which the night model holds), and the
# result goes to night_three_cp_apply() in its own shape. Off with NIGHT_TCP_3CP_BOOTH=0 (default); read in night_runner.R.

.t3b_unit <- function(x) gsub("[^a-z0-9]+", "_", tolower(trimws(x)))

#' Parse one VEC "Three Candidate Preferred Summary" sheet
#' @param x Character matrix of the sheet's cells (no header).
#' @param seat Optional seat name (else from the title row).
#' @return data.table `seat, unit, cand, party, fp, flow`: one row per counting unit (booth, early-voting centre, postal ...)
#'   and candidate. Totals and percentage rows are dropped (and checked against the units).
#' @export
night_3cp_booth_parse <- function(x, seat = NULL) {
  x <- as.matrix(x); lab <- as.character(x[, 1]); lab2 <- as.character(x[, 2])
  if (is.null(seat)) {
    tl <- lab[1:6]; tl <- tl[grepl(" District", tl)]
    if (!length(tl)) stop("T3B1! no district title in the first rows", call. = FALSE)
    seat <- trimws(sub(" District.*$", "", tl[1]))
  }
  hr <- which(apply(x, 1, function(r) any(grepl("^Total Formal", r))))[1]
  if (is.na(hr)) stop("T3B2! no 'Total Formal Votes' header in ", seat, call. = FALSE)
  tf <- which(grepl("^Total Formal", x[hr, ]))[1]
  cc <- 3:(tf - 1L)
  if (length(cc) != 3L) stop("T3B3! expected three candidate columns in ", seat, ", found ", length(cc), call. = FALSE)
  cand <- gsub("\\s+", " ", trimws(x[hr, cc])); party <- gsub("\\s+", " ", trimws(x[hr + 1L, cc]))
  num <- function(i) { v <- suppressWarnings(as.numeric(gsub(",", "", x[i, cc]))); v[is.na(v)] <- 0; v }
  is_total <- function(l) grepl("^(total|percentage)", trimws(tolower(l)))
  out <- list(); tot <- NULL; i <- hr + 2L; gaps <- list()
  while (i <= nrow(x)) {
    if (!is.na(lab[i]) && grepl("^percentage", tolower(trimws(lab[i])))) { i <- i + 2L; next }
    if (!is.na(lab2[i]) && lab2[i] == "First preferences" && !is.na(lab[i])) {
      if (!all(c(lab2[i + 1L], lab2[i + 2L]) == c("Preference flows", "3CP"))) stop("T3B4! ", lab[i], " in ", seat, " is not a three-row block", call. = FALSE)
      fp <- num(i); fl <- num(i + 1L); tc <- num(i + 2L)
      # 2 Dec 2026: the VEC's rows need not add up (Williamstown's first preferences plus flows fall 33-87 votes short of
      # its 3CP totals). The 3CP row is the count, so the flow is taken as 3CP minus first preferences and the gap is
      # reported (as check_tcp.py's TCP3~); only a 3CP below its first preferences is refused.
      if (any(tc - fp < -0.5)) stop("T3B5! ", lab[i], " in ", seat, ": a 3CP total is below its first preferences", call. = FALSE)
      gap <- tc - fp - fl
      if (any(abs(gap) > 0.5)) { gaps[[length(gaps) + 1L]] <- sprintf("%s (%s)", lab[i], paste(sprintf("%+d", as.integer(round(gap))), collapse = ", ")); fl <- tc - fp }
      if (is_total(lab[i])) { if (grepl("^TOTAL ALL", lab[i])) tot <- list(fp = fp, flow = fl) }
      else out[[length(out) + 1L]] <- data.table::data.table(seat = seat, unit = lab[i], cand = cand, party = party, fp = fp, flow = fl)
      i <- i + 3L
    } else i <- i + 1L
  }
  if (!length(out)) stop("T3B6! no counting units in ", seat, call. = FALSE)
  if (length(gaps)) message(sprintf("T3B5~ %s: first preferences plus flows differ from the 3CP in %d row(s), flows taken as 3CP minus first preferences: %s",
                                    seat, length(gaps), paste(utils::head(unlist(gaps), 6), collapse = "; ")))
  d <- data.table::rbindlist(out)
  if (!is.null(tot)) {   # the units must add up to the sheet's own total: a mis-read block would show here
    s_fp <- tapply(d$fp, match(d$cand, cand), sum); s_fl <- tapply(d$flow, match(d$cand, cand), sum)
    if (any(abs(as.numeric(s_fp) - tot$fp) > 0.5) || any(abs(as.numeric(s_fl) - tot$flow) > 0.5))
      stop("T3B7! ", seat, ": the units do not add up to the sheet's TOTAL ALL VOTE TYPES", call. = FALSE)
  }
  d
}

#' Read a VEC three-candidate-by-booth workbook
#' @param path .xlsx file.
#' @param seat Optional seat name.
#' @return See [night_3cp_booth_parse()].
#' @export
night_3cp_booth_read <- function(path, seat = NULL) {
  if (!requireNamespace("readxl", quietly = TRUE)) stop("T3B8! the readxl package is needed to read ", path, call. = FALSE)
  x <- suppressMessages(readxl::read_excel(path, sheet = 1, col_names = FALSE, .name_repair = "minimal", col_types = "text"))
  night_3cp_booth_parse(as.matrix(x), seat)
}

#' Reweight a partly counted three-candidate sample by each unit's share of the seat's others' votes
#'
#' Each unit's split of the others' votes (its flows over its flows' total) enters with weight equal to the unit's WHOLE
#' others' votes, not the part counted so far, so a big centre counted for a sliver cannot be outvoted by a small centre
#' counted in full. A unit with no known others' total (no match in `others`) falls back to the flows counted.
#' @param booths One seat's rows of [night_3cp_booth_parse()].
#' @param others Named numeric: unit label (any spelling; matched on lower-case letters and digits) -> the unit's formal
#'   votes for candidates other than the three. `NULL` weights by flows counted (the seat-total pooling).
#' @return list(party, fp, flow, total) per candidate (the shape of the live three-candidate file), with `flow` the
#'   reweighted split times the effective sample size; attribute `detail` (units used, matched, coverage, n_eff).
#' @export
night_3cp_booth_reweight <- function(booths, others = NULL) {
  b <- data.table::as.data.table(booths)
  cands <- unique(b$cand)
  fl <- data.table::dcast(b, unit ~ cand, value.var = "flow", fun.aggregate = sum)
  Fm <- as.matrix(fl[, cands, with = FALSE]); rownames(Fm) <- fl$unit
  Fu <- rowSums(Fm); keep <- Fu > 0
  if (!any(keep)) return(NULL)
  Fm <- Fm[keep, , drop = FALSE]; Fu <- Fu[keep]
  W <- Fu; matched <- rep(FALSE, length(Fu))
  if (!is.null(others) && length(others)) {
    on <- stats::setNames(as.numeric(others), .t3b_unit(names(others)))
    m <- match(.t3b_unit(rownames(Fm)), names(on))
    ok <- !is.na(m) & is.finite(on[m]) & on[m] >= Fu   # an others' total below the flows already counted is a mismatch
    W[ok] <- on[m][ok]; matched <- ok
  }
  q <- colSums(Fm / Fu * W) / sum(W)
  omega <- W / Fu
  n_eff <- sum(Fu * omega)^2 / sum(Fu * omega^2)
  fp <- tapply(b$fp, b$cand, sum)[cands]
  rows <- lapply(seq_along(cands), function(i) list(party = b$party[b$cand == cands[i]][1], candidate = cands[i], fp = as.numeric(fp[i]),
                                                   flow = as.numeric(q[i] * n_eff), total = as.numeric(fp[i] + q[i] * n_eff)))
  attr(rows, "detail") <- data.table::data.table(seat = b$seat[1], units = length(Fu), matched = sum(matched), flows_counted = sum(Fu),
                                                 others_covered = sum(W), n_eff = n_eff, raw_split = list(round(colSums(Fm) / sum(Fm), 4)),
                                                 weighted_split = list(round(q, 4)))
  rows
}

#' Others' votes by unit from the booth first-preference table the night model holds
#' @param live Booth first preferences (`conv$live`: `district, booth, booth_type, party, votes`, optionally `candidate`).
#' @param seat Seat name.
#' @param three_cands The three candidates' names as the sheet prints them (matched on the `candidate`
#'   column when present, else by party class).
#' @param three_parties The three candidates' parties, used to match by party class when `live` has no `candidate`
#'   column; `NULL` matches none.
#' @return Named numeric by unit label, or `NULL` when the seat has no rows.
#' @export
night_3cp_others <- function(live, seat, three_cands, three_parties = NULL) {
  L <- data.table::as.data.table(live)
  keep <- L$district == seat & !is.na(L$votes)
  L <- L[keep]
  if (!nrow(L)) return(NULL)
  unit <- ifelse(L$booth_type == "ordinary", L$booth, L$booth_type)
  is3 <- if ("candidate" %in% names(L) && any(nzchar(L$candidate))) .dop_norm(L$candidate) %in% .dop_norm(three_cands) else
    (if (is.null(three_parties)) rep(FALSE, nrow(L)) else classify_party(L$party) %in% classify_party(three_parties))
  tot <- tapply(L$votes, unit, sum); t3 <- tapply(ifelse(is3, L$votes, 0), unit, sum)
  stats::setNames(as.numeric(tot - t3[names(tot)]), names(tot))
}

#' Three-candidate counts by booth, for every workbook in a directory, as a `three$seats` list
#' @param dir Folder of VEC three-candidate workbooks.
#' @param live Booth first preferences ([night_3cp_others()]).
#' @return list(seats = ...) in the shape of the live three-candidate file, or `NULL` when nothing is readable.
#' @export
night_3cp_booth_seats <- function(dir, live = NULL) {
  fs <- list.files(dir, pattern = "[.]xlsx?$", full.names = TRUE)
  seats <- list(); det <- list()
  for (f in fs) {
    b <- tryCatch(night_3cp_booth_read(f), error = function(e) { message("T3B9! ", basename(f), " not read: ", conditionMessage(e)); NULL })
    if (is.null(b)) next
    s <- b$seat[1]
    ot <- if (is.null(live)) NULL else night_3cp_others(live, s, unique(b$cand), unique(b$party))
    r <- night_3cp_booth_reweight(b, ot)
    if (is.null(r)) next
    seats[[s]] <- r; det[[s]] <- attr(r, "detail")
  }
  if (!length(seats)) return(NULL)
  structure(list(seats = lapply(seats, function(r) { attr(r, "detail") <- NULL; r })), detail = data.table::rbindlist(det))
}

# counting unit -> vote type, from the VEC's labels ("Ivanhoe - EVC 1", "Ivanhoe - MEVC", "Other Early Votes", "Postal",
# "Absent", "Provisional", "MAV" = marked as voted); anything else is a voting centre on the day
.t3b_type <- function(u) {
  l <- tolower(trimws(u))
  ifelse(grepl(" - (evc|mevc)", l) | grepl("early", l), "early",
  ifelse(l == "postal", "postal", ifelse(l == "absent", "absent", ifelse(l == "provisional", "provisional",
  ifelse(l == "mav", "marked_as_voted", "ordinary")))))
}

# one seat's entry in the site document, from night_3cp_booth_parse() rows
.t3b_seat_doc <- function(b, workbook = NULL, fetched_at = NULL, print_time = NULL) {
  b <- data.table::copy(data.table::as.data.table(b))
  b[, cls := classify_party(party)]
  if (anyDuplicated(unique(b[, c("cand", "cls")])$cls)) b[, cls := cand]   # two of one class: key by candidate instead
  tot <- b[, list(fp = sum(fp), flow = sum(flow)), by = c("cand", "party", "cls")]
  tot[, total := fp + flow]; n <- sum(tot$total); tot <- tot[order(-tot$total)]
  cand <- lapply(seq_len(nrow(tot)), function(i) list(party = tot$cls[i], party_name = tot$party[i], candidate = tot$cand[i],
                                                     fp = tot$fp[i], flow = tot$flow[i], total = tot$total[i], share = round(100 * tot$total[i] / n, 2)))
  units <- lapply(unique(b$unit), function(u) { x <- b[b$unit == u]
    list(unit = u, type = .t3b_type(u), fp = as.list(stats::setNames(x$fp, x$cls)), flow = as.list(stats::setNames(x$flow, x$cls)),
         total = as.list(stats::setNames(x$fp + x$flow, x$cls)), votes = sum(x$fp + x$flow)) })
  list(workbook = workbook, fetched_at = fetched_at, print_time = print_time, votes = n, candidates = cand,
       third_out = tot$cls[nrow(tot)], units = units)
}

#' The VEC's three-candidate counts by voting centre, for the site (`3cp-booths-vic2026.json`)
#'
#' A count as published, not a model output: each unit's first preferences, flows and 3CP totals for the three, by party
#' class (flows read as 3CP minus first preferences, [night_3cp_booth_parse()]).
#' @param paths Workbook paths (one per seat).
#' @param fetched Optional named character, file path -> fetch time; default the files' modification times.
#' @return list(built_at, source, seats = list(<seat> = list(workbook, fetched_at, print_time, votes, candidates, units))).
#' @export
night_3cp_booths_doc <- function(paths, fetched = NULL) {
  seats <- list()
  for (f in paths) {
    b <- tryCatch(night_3cp_booth_read(f), error = function(e) { message("T3J1! ", basename(f), " not read: ", conditionMessage(e)); NULL })
    if (is.null(b)) next
    s <- b$seat[1]
    pt <- tryCatch({ x <- suppressMessages(readxl::read_excel(f, sheet = 1, col_names = FALSE, range = paste0("A", 1L, ":A", 4L), col_types = "text"))   # (built, so the cell range is not read as a check code "A1")
                     v <- grep("^Print Date/Time:", unlist(x), value = TRUE); if (length(v)) trimws(sub("^Print Date/Time:", "", v[1])) else NULL },
                   error = function(e) NULL)
    ft <- if (!is.null(fetched) && f %in% names(fetched)) fetched[[f]] else format(file.mtime(f), "%Y-%m-%dT%H:%M:%S%z")
    seats[[s]] <- .t3b_seat_doc(b, basename(f), ft, pt)
  }
  list(built_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
       source = "VEC '3CP results by voting centre' workbooks (indicative three-candidate-preferred count, by counting unit)",
       seats = seats)
}
