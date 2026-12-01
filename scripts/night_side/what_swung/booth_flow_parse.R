# BOOTH-LEVEL FLOW PROJECTION TEST, step 1 of 2 (2 Dec 2026, docs/plans/prereg-booth-flow-projection-2026-12-02.md).
# Parse a schedule of saved VEC website snapshots ONCE into flat first-preference and two-candidate tables by counting
# unit, so the scorer (booth_flow_score.R) runs on plain CSVs. Every vote type is kept (include_late = TRUE): the final
# count holds absent and provisional votes too.
#   Rscript scripts/night_side/what_swung/booth_flow_parse.R <out_dir> [web_dir=C:/night28/web] [places csv]
#   -> <out_dir>/fp-<stamp>.csv, tcp-<stamp>.csv (resumable: a stamp already written is skipped). Codes BFP0-BFP3.
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); pkgload::load_all(".", compile = FALSE, quiet = TRUE) })
a <- commandArgs(trailingOnly = TRUE)
out <- a[1]; web <- if (length(a) >= 2) a[2] else "C:/night28/web"
places_f <- if (length(a) >= 3) a[3] else "C:/dev/auspol/external/reference/vec/2026/voting-locations/places-2026.csv"
dir.create(out, showWarnings = FALSE, recursive = TRUE)
snaps <- sort(basename(dirname(Sys.glob(file.path(web, "*", "DONE")))))
# the schedule: the snapshot nearest each target time (28 Nov evening added for the early counted-% bins), plus the latest
targets <- c("20261128_203000", "20261128_213000", "20261128_230000", "20261129_080000", "20261129_200000", "20261130_080000",
             "20261130_200000", "20261201_080000", "20261201_200000")
tnum <- function(x) as.numeric(as.POSIXct(x, format = "%Y%m%d_%H%M%S", tz = "Australia/Sydney"))
pick <- unique(c(vapply(targets, function(t) snaps[which.min(abs(tnum(snaps) - tnum(t)))], ""), tail(snaps, 1)))
cat("BFP0 snapshots:", paste(pick, collapse = ", "), "\n")
places <- fread(places_f)
for (st in pick) {
  f1 <- file.path(out, paste0("fp-", st, ".csv")); f2 <- file.path(out, paste0("tcp-", st, ".csv"))
  if (file.exists(f1) && file.exists(f2)) next
  t0 <- proc.time()[["elapsed"]]
  w <- suppressMessages(night_web_read(file.path(web, st)))
  conv <- suppressMessages(vec_web_booth_table(w$fp, w$tcp, places = places, include_late = TRUE))
  L <- as.data.table(conv$live); L[is.na(votes), votes := 0L]; L[, cls := classify_party(party)]
  Tc <- as.data.table(conv$tcp); Tc[is.na(votes), votes := 0L]; Tc[, cls := classify_party(party_raw)]
  L[, stamp := st]; Tc[, stamp := st]
  fwrite(L, f1); fwrite(Tc, f2)
  cat(sprintf("BFP1 %s: fp rows %d (%s votes), tcp rows %d (%s votes), %.0f s\n", st, nrow(L), format(sum(L$votes), big.mark = ","),
              nrow(Tc), format(sum(Tc$votes), big.mark = ","), proc.time()[["elapsed"]] - t0))
}
cat("BFP3 done\n")
