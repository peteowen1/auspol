# Names people recognise for the model's classes, per seat (Pete, 30 Nov 2026: "even if the model uses other - the
# website should say vic socialists right for the consumer"). The model pools small parties into OTH / OTH_RIGHT and
# independents into IND; on a page, each class in a seat is named after its LARGEST candidate there on the count so
# far, with "+N" when the class holds more than one candidate. Display only: no number changes.

.NIGHT_MAJOR_NAMES <- c(ALP = "Labor", LNP = "Coalition", GRN = "Greens", ONP = "One Nation")

#' Display name for each class in each seat
#'
#' @param live Booth table with `district`, `candidate`, `party` (the registered party name, "" for an independent),
#'   `votes`.
#' @param split `NULL`, or the night class split's detail (columns `seat`, `cls`; [night_run_update()]'s `class_split`):
#'   in those seats that class's second-largest candidate runs SEPARATELY in the count (R/night_class_split.R), so the
#'   class's label counts one candidate fewer (Brunswick 30 Nov: Victorian Socialists and Animal Justice are split, so
#'   the Socialists' bar is the Socialists, not "Victorian Socialists +1").
#' @return Named list by seat of named character vectors (class -> label).
#' @export
night_class_labels <- function(live, split = NULL) {
  spl <- if (!is.null(split) && nrow(split) && all(c("seat", "cls") %in% names(split))) paste(split$seat, split$cls, sep = "\r") else character()
  if (is.null(live) || !nrow(live) || !all(c("district", "candidate", "party", "votes") %in% names(live))) return(list())
  L <- data.table::as.data.table(live)[, list(votes = sum(as.numeric(votes), na.rm = TRUE)), by = c("district", "candidate", "party")]
  L <- L[!is.na(L$candidate) & nzchar(L$candidate)]
  L[, kls := classify_party(party)]
  out <- list()
  for (s in unique(L$district)) {
    x <- L[L$district == s]; x <- x[order(-x$votes)]
    lab <- character()
    for (k in unique(x$kls)) {
      y <- x[x$kls == k]
      nm <- if (k %in% names(.NIGHT_MAJOR_NAMES)) .NIGHT_MAJOR_NAMES[[k]] else {
        top <- y[1]; pn <- trimws(as.character(top$party))
        if (!nzchar(pn) || identical(k, "IND")) {
          sur <- sub(",.*$", "", top$candidate); sur <- paste0(substr(sur, 1, 1), tolower(substring(sur, 2)))
          paste0("Independent (", sur, ")")
        } else pn
      }
      extra <- nrow(y) - 1L - (paste(s, k, sep = "\r") %in% spl)   # the split-off junior is not in this bar
      if (!k %in% names(.NIGHT_MAJOR_NAMES) && extra > 0L) nm <- paste0(nm, " +", extra)
      lab[[k]] <- nm
    }
    out[[s]] <- lab
  }
  out
}
