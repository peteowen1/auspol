# THE VEC'S POSTAL AND EARLY VOTING SUMMARY (2 Dec 2026; docs/plans/vec-everything-live-2026-12-02.md item 2). One
# spreadsheet on the election downloads page ("Postal and early voting summary report", /-/media/<id>.xls): for every
# day of the voting period, a block of rows by district with postal vote applications processed and cancelled, postal
# votes returned and early votes taken, each on the day and as a progressive total. Read here into a tidy table; the
# night model uses it for each seat's expected early and postal votes (night_expected_votes_pe()).

#' Read the VEC's postal and early voting summary
#' @param path The .xls (or .xlsx) file.
#' @return data.table `district, date` (Date), `pva_day, pva_total, pva_cancel_day, pva_cancel_total, postal_day,
#'   postal_total, early_day, early_total`; attribute `as_at` (the report's "As at" text) and `statewide` (the date rows'
#'   own totals, same columns). Stops (VPE1-VPE3) on a layout it does not recognise.
#' @export
vec_postal_early_read <- function(path) {
  if (!requireNamespace("readxl", quietly = TRUE)) stop("VPE0! the readxl package is needed to read ", path, call. = FALSE)
  x <- suppressMessages(readxl::read_excel(path, sheet = 1, col_names = FALSE, .name_repair = "minimal", col_types = "text"))
  vec_postal_early_parse(as.matrix(x))
}

#' @rdname vec_postal_early_read
#' @param x Character matrix of the sheet's cells (no header).
#' @export
vec_postal_early_parse <- function(x) {
  x <- as.matrix(x)
  if (ncol(x) < 9L) stop("VPE1! expected 9 columns, found ", ncol(x), call. = FALSE)
  lab <- trimws(as.character(x[, 1]))
  hdr <- which(lab == "Date")[1]
  if (is.na(hdr) || !grepl("Postal Vote Applications", paste(x[hdr - 1L, ], collapse = " ")) ||
      !grepl("Early Votes", paste(x[hdr - 1L, ], collapse = " ")))
    stop("VPE2! no 'Date' header under 'Postal Vote Applications ... Early Votes'", call. = FALSE)
  as_at <- grep("^As at", lab, value = TRUE)[1]
  num <- function(i) { v <- suppressWarnings(as.numeric(gsub("[, ]", "", x[i, 2:9]))); v }
  nm <- c("pva_day", "pva_total", "pva_cancel_day", "pva_cancel_total", "postal_day", "postal_total", "early_day", "early_total")
  rows <- list(); st <- list(); d <- NA
  for (i in seq.int(hdr + 1L, nrow(x))) {
    l <- lab[i]; if (is.na(l) || !nzchar(l)) next
    v <- num(i)
    if (grepl("^[0-9]{2}/[0-9]{2}/[0-9]{4}$", l)) {
      d <- as.Date(l, format = "%d/%m/%Y")
      if (all(is.finite(v))) st[[length(st) + 1L]] <- c(list(date = d), as.list(stats::setNames(v, nm)))
      next
    }
    if (is.na(d) || !all(is.finite(v)) || grepl("^total", tolower(l))) next   # notes, blank or text rows, the day's Total row
    rows[[length(rows) + 1L]] <- c(list(district = l, date = d), as.list(stats::setNames(v, nm)))
  }
  if (!length(rows)) stop("VPE3! no district rows read", call. = FALSE)
  out <- data.table::rbindlist(rows)
  stw <- data.table::rbindlist(st)
  # each day's district rows must add up to that day's statewide row (a mis-read column would show here)
  if (nrow(stw)) {
    chk <- out[, lapply(.SD, sum), by = "date", .SDcols = c("pva_day", "postal_day", "early_day")]
    chk <- merge(chk, stw[, c("date", "pva_day", "postal_day", "early_day")], by = "date", suffixes = c("", "_state"))
    bad <- chk[abs(chk$pva_day - chk$pva_day_state) > 0.5 | abs(chk$postal_day - chk$postal_day_state) > 0.5 | abs(chk$early_day - chk$early_day_state) > 0.5]
    if (nrow(bad)) message("VPE4~ ", nrow(bad), " day(s) whose district rows do not add up to the statewide row (first ", format(bad$date[1]), ")")
  }
  attr(out, "as_at") <- as_at; attr(out, "statewide") <- stw
  out[]
}

#' Each seat's early and postal votes: counted so far, expected from last time, and the VEC's own totals
#'
#' For ITG's page (3 Dec 2026): the field sits in each seat's `count_cover$by_type`. Three figures per vote type, all labelled,
#' because they differ and which to trust is the reader's call. `counted`: formal votes counted so far in that vote type.
#' `expected_prev`: that vote type's total at the previous election (`ref`), a floor not a forecast (on 3 Dec the count had
#' already passed it, early 1.10 times and postal 1.22 times). `vec_taken` / `vec_returned`: the VEC's "Postal and early voting
#' summary" total on its last day (early votes taken, postal votes returned), ballots issued rather than counted: it ran 1.15
#' times the counted early votes on 3 Dec, and postal returns keep arriving until the cut-off.
#' @param live [night_booth_table()]'s `live` table (`district, booth_type, votes`).
#' @param ref The previous election's booth table (`district, booth_type, votes`).
#' @param sheet [vec_postal_early_read()] output, or NULL (the VEC figures are then left out).
#' @return Named list by seat: `list(early = list(counted, expected_prev, vec_taken), postal = list(counted, expected_prev,
#'   vec_returned), vec_as_at = text)`; a missing figure is NULL, not 0. NULL when `live` is empty.
#' @export
night_votes_by_type <- function(live, ref, sheet = NULL) {
  if (is.null(live) || !nrow(live)) return(NULL)
  L <- data.table::as.data.table(live); L[is.na(votes), votes := 0]
  cnt <- L[L$booth_type %in% c("early", "postal"), list(v = sum(votes)), by = c("district", "booth_type")]
  prv <- if (is.null(ref) || !nrow(ref)) NULL else { R <- .night_ref_latest(ref); R[is.na(votes), votes := 0]
    R[R$booth_type %in% c("early", "postal"), list(v = sum(votes)), by = c("district", "booth_type")] }
  vs <- NULL; as_at <- NULL
  if (!is.null(sheet) && nrow(sheet)) { vs <- sheet[sheet$date == max(sheet$date)]; as_at <- attr(sheet, "as_at") }
  pick <- function(tb, d, ty) { if (is.null(tb)) return(NULL); x <- tb$v[tb$district == d & tb$booth_type == ty]; if (length(x) == 1L && is.finite(x) && x > 0) round(x) else NULL }
  vpick <- function(d, col) { if (is.null(vs)) return(NULL); x <- vs[[col]][vs$district == d]; if (length(x) == 1L && is.finite(x)) round(x) else NULL }
  out <- list()
  for (d in sort(unique(L$district))) {
    out[[d]] <- list(early = list(counted = pick(cnt, d, "early"), expected_prev = pick(prv, d, "early"), vec_taken = vpick(d, "early_total")),
                     postal = list(counted = pick(cnt, d, "postal"), expected_prev = pick(prv, d, "postal"), vec_returned = vpick(d, "postal_total")),
                     vec_as_at = if (is.null(vs)) NULL else as_at)
  }
  out
}
