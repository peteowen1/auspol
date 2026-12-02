# The VEC's three-candidate counts by voting centre, for the site (2 Dec 2026, Pete).
#   Rscript scripts/night_side/build_3cp_booths_json.R <workbook dir> <out json>
# Reads every <seat>-3cp-by-centre.xlsx that scripts/night_side/fetch_3cp_booth.py keeps current (retired seats are not in
# the folder), writes <out json> via a temp file and rename. Never uploads: the upload is a separate, reviewed command.
a <- commandArgs(trailingOnly = TRUE)
if (length(a) != 2L) stop("T3J0! usage: build_3cp_booths_json.R <workbook dir> <out json>")
suppressMessages({ library(data.table); devtools::load_all(".", quiet = TRUE) })
fs <- list.files(a[1], pattern = "-3cp-by-centre[.]xlsx$", full.names = TRUE)
st <- file.path(a[1], "fetch-status.json")
fetched <- NULL
if (file.exists(st)) {   # fetch time per workbook from the fetcher's own record
  s <- jsonlite::fromJSON(st, simplifyVector = FALSE)
  ok <- vapply(s$seats, function(z) isTRUE(z$used), logical(1))   # a failed fetch kept the older file: its own mtime then
  if (any(ok)) fetched <- stats::setNames(rep(s$run_at, sum(ok)), file.path(a[1], paste0(names(s$seats)[ok], "-3cp-by-centre.xlsx")))
}
doc <- night_3cp_booths_doc(fs, fetched)
tmp <- paste0(a[2], ".tmp-", Sys.getpid())
writeLines(jsonlite::toJSON(doc, auto_unbox = TRUE, null = "null", digits = NA), tmp)
back <- jsonlite::fromJSON(tmp, simplifyVector = FALSE)
if (length(back$seats) != length(doc$seats)) { unlink(tmp); stop("T3J2! ", a[2], " did not read back; nothing written") }
if (!isTRUE(file.rename(tmp, a[2]))) { unlink(tmp); stop("T3J3! could not rename ", tmp) }
cat(sprintf("T3J0 %s: %d seat(s): %s\n", a[2], length(doc$seats),
            paste(vapply(names(doc$seats), function(k) sprintf("%s %s votes in %d units", k, format(doc$seats[[k]]$votes, big.mark = ","), length(doc$seats[[k]]$units)), ""), collapse = "; ")))
