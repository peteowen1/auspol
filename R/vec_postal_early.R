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
