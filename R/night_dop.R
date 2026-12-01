# FULL DISTRIBUTIONS OF PREFERENCES (1 Dec 2026, docs/plans/more-flow-data-2026-12-01.md lane D1).
# After a recheck the commission can publish every exclusion of a seat: who was cut, and where each of their ballots went.
# That is the exact preference flow the night model otherwise has to guess. This file turns a published distribution into
#   (1) a tidy table (seat, stage, who was excluded, who received how many votes),
#   (2) exact per-seat flow cells in the format the night model's conditional flows use ("EXCL|SURV1+SURV2" -> percent
#       of the excluded class's ballots reaching each surviving class, summing to 100), and
#   (3) final-pair observations in the format night_tcp_obs() gives, so a seat with a distribution also counts as exact
#       evidence for the other seats' partial pooling (night_flow_pool()).
# Written for any commission whose distribution has the shape "first preferences; then one row per exclusion with the
# recipients' gains": the Victorian sheet parser is the first; another state adds a parser that returns the same tidy table.
# Off with NIGHT_DOP=0 (the default); switch and file are read in R/night_runner.R only.

.dop_norm <- function(x) toupper(trimws(gsub("\\s+", " ", gsub("[\r\n]+", " ", as.character(x)))))
.dop_tap <- function(x, g) { r <- tapply(x, g, sum); stats::setNames(as.numeric(r), names(r)) }
.dop_num <- function(x) suppressWarnings(as.numeric(gsub(",", "", as.character(x))))

#' Parse one Victorian "Indicative Distribution of Preference Votes" sheet
#'
#' @param x Character matrix of the sheet's cells, as read with no header (rows as printed).
#' @param seat Seat name; `NULL` reads it from the sheet's title ("Ovens Valley District").
#' @return data.table `seat, event, type, stage, excluded, cand, votes`: `type` is `fp` (first preferences, stage 0), `transfer`
#'   (stage k >= 1: the votes `excluded` passed to `cand`) or `final` (the declared last count). Stops on any row whose
#'   transfers do not add up to the excluded candidate's votes, or whose progressive totals do not follow from the last.
#' @export
dop_parse_vec_matrix <- function(x, seat = NULL) {
  x <- as.matrix(x)
  lab <- as.character(x[, 1])
  hr <- which(grepl("^Candidates Names", lab))
  if (length(hr) != 1L) stop("DOP1! no single 'Candidates Names' header row (found ", length(hr), ")", call. = FALSE)
  if (is.null(seat)) {
    tl <- lab[1:(hr - 1L)]; tl <- tl[grepl(" District$| District ", tl) | grepl("^[A-Za-z' -]+ District", tl)]
    if (!length(tl)) stop("DOP2! no district title above the header", call. = FALSE)
    seat <- trimws(sub(" District.*$", "", tl[1]))
  }
  ev <- lab[1:(hr - 1L)]; ev <- trimws(ev[grepl("Election", ev, ignore.case = TRUE)]); event <- if (length(ev)) ev[1] else NA_character_
  h <- .dop_norm(x[hr, ]); h[is.na(x[hr, ])] <- NA_character_
  cc <- which(seq_along(h) > 1L & !is.na(h) & nzchar(h) & h != "TOTAL" & !grepl("^TOTAL", h))
  if (length(cc) < 2L) stop("DOP3! fewer than two candidate columns in ", seat, call. = FALSE)
  cand <- h[cc]
  if (anyDuplicated(cand)) stop("DOP4! duplicate candidate names in ", seat, call. = FALSE)
  # a column with numbers but no name would be votes we cannot place (an exhausted-ballots column, say): stop, never drop
  other <- setdiff(seq_len(ncol(x))[-1L], c(cc, which(grepl("^TOTAL", h))))
  rows <- (hr + 1L):nrow(x)
  for (j in other) if (any(!is.na(.dop_num(x[rows, j])) & !is.na(lab[rows]) & grepl("^(Total first|Transfer|Progressive|FINAL)", lab[rows], ignore.case = TRUE)))
    stop("DOP5! unnamed column ", j, " holds numbers in ", seat, call. = FALSE)
  val <- function(i) { v <- .dop_num(x[i, cc]); names(v) <- cand; v }
  i_fp <- which(grepl("^Total first preference", lab, ignore.case = TRUE))
  if (length(i_fp) != 1L) stop("DOP6! no single first-preference row in ", seat, call. = FALSE)
  cur <- val(i_fp)
  if (all(is.na(cur))) stop("DOP7! first-preference row empty in ", seat, call. = FALSE)
  out <- list(data.table::data.table(seat = seat, event = event, type = "fp", stage = 0L, excluded = NA_character_, cand = names(cur)[!is.na(cur)], votes = cur[!is.na(cur)]))
  stage <- 0L; i <- i_fp + 1L; final <- NULL
  while (i <= nrow(x)) {
    l <- lab[i]
    if (is.na(l)) { i <- i + 1L; next }
    if (grepl("^Transfer of", l, ignore.case = TRUE)) {
      n <- .dop_num(sub("^Transfer of ([0-9,]+).*$", "\\1", l, ignore.case = TRUE))
      tr <- val(i)
      # who was excluded: the 2023 by-election sheets show them as -N in the transfer row; the 2022 sheets leave their cell
      # blank in the NEXT progressive total (a survivor who gets nothing has a blank in the transfer row too)
      neg <- names(cur)[!is.na(cur) & !is.na(tr) & tr < 0]
      if (length(neg)) ex <- neg else {
        j <- i + 1L; while (j <= nrow(x) && !grepl("^(Progressive Total|FINAL TOTAL)", lab[j], ignore.case = TRUE)) j <- j + 1L
        if (j > nrow(x)) stop("DOP8! ", seat, ": no progressive total after the transfer in row ", i, call. = FALSE)
        nxt <- val(j)
        ex <- names(cur)[!is.na(cur) & is.na(nxt)]
      }
      if (length(ex) != 1L) stop("DOP8! stage row ", i, " in ", seat, ": ", length(ex), " candidates dropped out, expected 1", call. = FALSE)
      if (!isTRUE(abs(cur[[ex]] - n) < 0.5)) stop("DOP9! ", seat, ": ", ex, " held ", cur[[ex]], " but the row says ", n, call. = FALSE)
      surv <- setdiff(names(cur)[!is.na(cur)], ex)
      tr[setdiff(names(tr), surv)] <- NA_real_
      tsv <- tr[surv]; tsv[is.na(tsv)] <- 0; tr[surv] <- tsv
      if (!isTRUE(abs(sum(tr, na.rm = TRUE) - n) < 0.5)) stop("DOP10! ", seat, ": transfers after ", ex, " sum to ", sum(tr, na.rm = TRUE), ", not ", n, call. = FALSE)
      stage <- stage + 1L
      out[[length(out) + 1L]] <- data.table::data.table(seat = seat, event = event, type = "transfer", stage = stage, excluded = ex, cand = surv, votes = tr[surv])
      cur[surv] <- cur[surv] + tr[surv]; cur[ex] <- NA_real_
    } else if (grepl("^(Progressive Total|FINAL TOTAL)", l, ignore.case = TRUE)) {
      pv <- val(i); pv[is.na(cur) & !is.na(pv) & pv == 0] <- NA_real_   # the by-election sheets show an excluded candidate as 0
      both <- !is.na(cur) & !is.na(pv)
      if (any(is.na(cur) != is.na(pv)) || any(abs(cur[both] - pv[both]) > 0.5))
        stop("DOP11! ", seat, ": progressive totals in row ", i, " do not follow from the transfers before them", call. = FALSE)
      if (grepl("^FINAL", l, ignore.case = TRUE)) final <- pv
    }
    i <- i + 1L
  }
  if (is.null(final)) stop("DOP12! no FINAL TOTAL row in ", seat, call. = FALSE)
  out[[length(out) + 1L]] <- data.table::data.table(seat = seat, event = event, type = "final", stage = stage + 1L, excluded = NA_character_,
                                                   cand = names(final)[!is.na(final)], votes = final[!is.na(final)])
  data.table::rbindlist(out)
}

#' Read a Victorian indicative-distribution workbook (.xls or .xlsx)
#' @param path File path.
#' @param seat Optional seat name.
#' @return See [dop_parse_vec_matrix()].
#' @export
dop_read_vec <- function(path, seat = NULL) {
  if (!requireNamespace("readxl", quietly = TRUE)) stop("DOP13! the readxl package is needed to read ", path, call. = FALSE)
  x <- suppressMessages(readxl::read_excel(path, sheet = 1, col_names = FALSE, .name_repair = "minimal", col_types = "text"))
  dop_parse_vec_matrix(as.matrix(x), seat)
}

#' Candidate -> party table for a commission's candidate list (VEC `vec-candidates-YYYY.csv`)
#' @param csv Path.
#' @param event Optional `event` value to keep (e.g. "State Election 2022"; the by-elections share the file).
#' @return data.table `seat, cand, party` (independents are "Independent").
#' @export
dop_vec_candidates <- function(csv, event = NULL) {
  d <- data.table::fread(csv, encoding = "UTF-8")
  ev <- event   # a bare `event` inside d[...] would be d's own column (data.table NSE): the filter kept every row
  if (!is.null(ev) && "event" %in% names(d)) d <- d[d[["event"]] %in% ev]
  party <- ifelse(tolower(d$independent) == "yes" | !nzchar(trimws(d$registered_name)), "Independent", d$registered_name)
  data.table::data.table(seat = d$district, cand = .dop_norm(d$name), party = party)
}

#' Attach each candidate's party to a tidy distribution (stops when a candidate has no party)
#' @param dop Output of [dop_parse_vec_matrix()].
#' @param cands Output of [dop_vec_candidates()].
#' @return `dop` with `party`, `class` (from [classify_party()]), and `excl_class` columns.
#' @export
dop_attach_party <- function(dop, cands) {
  dop <- data.table::copy(data.table::as.data.table(dop))
  key <- paste(dop$seat, .dop_norm(dop$cand), sep = "\r"); ck <- paste(cands$seat, cands$cand, sep = "\r")
  dop[, party := cands$party[match(key, ck)]]
  miss <- unique(dop[is.na(party), paste(seat, cand)])
  if (length(miss)) stop("DOP14! no party for: ", paste(utils::head(miss, 6), collapse = "; "), call. = FALSE)
  dop[, class := classify_party(party)]
  dop[, excl_class := ifelse(is.na(excluded), NA_character_, class[match(paste(seat, .dop_norm(excluded)), paste(seat, .dop_norm(cand)))])]
  dop
}

#' Exact flow cells from a published distribution
#'
#' One cell per exclusion, keyed `"EXCL|SURV1+SURV2"` (classes, survivors sorted) with the percent of the excluded
#' candidate's ballots reaching each surviving class. Two exclusions with the same key in one seat are added together
#' (by votes) into one cell.
#' @param dop Output of [dop_attach_party()].
#' @return Named list by seat of named cell lists; attribute `votes`: data.table `seat, cell, votes` (ballots behind each cell).
#' @export
dop_cells <- function(dop) {
  dop <- data.table::as.data.table(dop)
  res <- list(); vt <- list()
  for (s in unique(dop$seat)) {
    tr <- dop[dop$seat == s & dop$type == "transfer"]
    if (!nrow(tr)) next
    acc <- list(); nv <- list()
    for (st in sort(unique(tr$stage))) {
      z <- tr[tr$stage == st]
      ex <- z$excl_class[1]
      sv <- .dop_tap(z$votes, z$class); sv <- sv[sort(names(sv))]
      key <- paste0(ex, "|", paste(names(sv), collapse = "+"))
      acc[[key]] <- if (is.null(acc[[key]])) sv else { a <- acc[[key]]; nm <- union(names(a), names(sv)); r <- stats::setNames(numeric(length(nm)), nm); r[names(a)] <- a; r[names(sv)] <- r[names(sv)] + sv; r }
      nv[[key]] <- (if (is.null(nv[[key]])) 0 else nv[[key]]) + sum(z$votes)
    }
    res[[s]] <- lapply(acc, function(v) { v <- v[sort(names(v))]; if (sum(v) > 0) v / sum(v) * 100 else v })
    vt[[s]] <- data.table::data.table(seat = s, cell = names(nv), votes = unlist(nv))
  }
  attr(res, "votes") <- if (length(vt)) data.table::rbindlist(vt) else NULL
  res
}

#' Replay a distribution at class level
#'
#' Starts from the seat's first preferences by class and applies each exclusion's cell to the excluded candidate's votes.
#' With `merged = FALSE` each stage uses its own exact shares (must reproduce the declared count to rounding); with
#' `merged = TRUE` stages that share a key use their pooled cell, as the night model will.
#' @param dop Output of [dop_attach_party()].
#' @param merged See above.
#' @return data.table `seat, class, replayed, declared, diff` (votes by class at the last count; classes still in).
#' @export
dop_replay <- function(dop, merged = TRUE) {
  dop <- data.table::as.data.table(dop); cl <- if (merged) dop_cells(dop) else NULL
  out <- list()
  for (s in unique(dop$seat)) {
    fp <- dop[dop$seat == s & dop$type == "fp"]
    cur <- .dop_tap(fp$votes, fp$class)
    tr <- dop[dop$seat == s & dop$type == "transfer"]
    for (st in sort(unique(tr$stage))) {
      z <- tr[tr$stage == st]; n <- sum(z$votes); ex <- z$excl_class[1]
      sv <- .dop_tap(z$votes, z$class); sv <- sv[sort(names(sv))]
      v <- if (merged) cl[[s]][[paste0(ex, "|", paste(names(sv), collapse = "+"))]] / 100 * n else sv
      cur[ex] <- cur[ex] - n
      for (k in names(v)) cur[k] <- (if (k %in% names(cur)) cur[[k]] else 0) + v[[k]]
    }
    fin <- dop[dop$seat == s & dop$type == "final"]; dec <- .dop_tap(fin$votes, fin$class)
    nm <- union(names(dec), names(cur)[abs(cur) > 0.5])
    r <- data.table::data.table(seat = s, class = nm, replayed = as.numeric(cur[nm]), declared = as.numeric(dec[nm]))
    r$replayed[is.na(r$replayed)] <- 0; r$declared[is.na(r$declared)] <- 0
    r$diff <- r$replayed - r$declared
    out[[s]] <- r
  }
  data.table::rbindlist(out)
}

#' Final-pair observations from distributions, in the format of [night_tcp_obs()]
#'
#' For a seat whose last count has two candidates of different classes: `a`, `b` (classes, alphabetical), `flow` (share of
#' the other classes' first-preference votes that reached `a`, 0-1), `fp_a`, `fp_b` (class first preferences, percent),
#' `share_a`, `votes`. `flow_se` is the 0.005 floor: the count is the commission's own, not a sample.
#' @param dop Output of [dop_attach_party()].
#' @return data.table, one row per usable seat (none -> zero rows).
#' @export
night_dop_obs <- function(dop) {
  dop <- data.table::as.data.table(dop); out <- list()
  for (s in unique(dop$seat)) {
    fin <- dop[dop$seat == s & dop$type == "final"]
    if (nrow(fin) != 2L || anyDuplicated(fin$class)) next
    fp <- dop[dop$seat == s & dop$type == "fp"]; tot <- sum(fp$votes)
    fcl <- .dop_tap(fp$votes, fp$class)
    cl <- sort(fin$class); a <- cl[1]; b <- cl[2]
    rest <- tot - fcl[[a]] - fcl[[b]]
    if (!is.finite(rest) || rest <= 0) next
    fa <- fin$votes[fin$class == a]
    out[[s]] <- data.table::data.table(seat = s, a = a, b = b, flow = (fa - fcl[[a]]) / rest, flow_se = 0.005,
                                       fp_a = 100 * fcl[[a]] / tot, fp_b = 100 * fcl[[b]] / tot, share_a = fa / sum(fin$votes),
                                       raw_share_a = fa / sum(fin$votes), votes = sum(fin$votes))
  }
  data.table::rbindlist(out)
}

#' Replace a seat's preference cells with the published exact ones
#'
#' @param ov Per-seat cell list (`st$htv_ov`, or one of the how-to-vote mixes), named by seat.
#' @param cells Output of [dop_cells()].
#' @return `ov` with each listed key of each listed seat replaced (other keys of that seat are left as they were: an
#'   elimination order the count did not take has no published cell); attribute `dop`: data.table `seat, replaced, added`.
#' @export
night_dop_apply <- function(ov, cells) {
  if (is.null(ov) || is.null(cells) || !length(cells)) return(ov)
  det <- list(); at <- attributes(ov)
  for (s in intersect(names(cells), names(ov))) {
    cur <- ov[[s]]; if (is.null(cur)) cur <- list()
    ks <- names(cells[[s]]); had <- ks %in% names(cur)
    for (k in ks) cur[[k]] <- cells[[s]][[k]]
    ov[[s]] <- cur
    det[[length(det) + 1L]] <- data.table::data.table(seat = s, replaced = sum(had), added = sum(!had))
  }
  at$dop <- if (length(det)) data.table::rbindlist(det) else NULL
  attributes(ov) <- at[!vapply(at, is.null, NA)]
  ov
}

#' The distribution file the night run reads: a tidy CSV written by [dop_write()] (columns of [dop_attach_party()])
#' @param dop Tidy table.
#' @param path File to write.
#' @return `path`, invisibly.
#' @export
dop_write <- function(dop, path) { data.table::fwrite(dop, path); invisible(path) }

#' @rdname dop_write
#' @export
dop_read_csv <- function(path) {
  d <- data.table::fread(path, encoding = "UTF-8")
  need <- c("seat", "type", "stage", "excluded", "cand", "votes", "party", "class", "excl_class")
  if (!all(need %in% names(d))) stop("DOP15! ", path, " lacks columns: ", paste(setdiff(need, names(d)), collapse = ", "), call. = FALSE)
  d
}
