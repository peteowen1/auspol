# The RAW count at every saved VEC fetch, for the timeline video "without our forecast" (ITG for Pete, 29 Nov 2026).
#   Rscript scripts/night_side/what_swung/raw_timeline.R        (resumable: one small file per fetch, skipped if present)
# For each finished snapshot under C:/night28/web: first-preference votes counted by seat and party class, all vote
# types, written to C:/night28/swung/rawtl/<stamp>.csv (district, kls, votes). Only the first-preference pages are
# parsed (the by-booth two-candidate pages froze at 7:48pm on election night; the two-candidate leader per fetch comes
# from the archived night files instead, in raw_timeline_merge.py). Nothing is modelled here.
options(auspol.root = normalizePath(".")); suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
out <- "C:/night28/swung/rawtl"; dir.create(out, showWarnings = FALSE, recursive = TRUE)
snaps <- sort(dirname(Sys.glob("C:/night28/web/*/DONE"))); cat("RT0 snapshots", length(snaps), "\n")
places <- fread("external/reference/vec/2026/voting-locations/places-2026.csv")
cl <- fread("external/reference/vec/2026/vec-candidates-2026.csv", encoding = "UTF-8"); nk <- function(x) gsub("[^a-z]", "", tolower(x))
done <- 0L; t0 <- proc.time()[["elapsed"]]
for (sn in snaps) {
  st <- basename(sn); f <- file.path(out, paste0(st, ".csv")); if (file.exists(f)) next
  r <- tryCatch({
    m <- fread(file.path(sn, "manifest.csv"), showProgress = FALSE)
    fp <- rbindlist(lapply(seq_len(nrow(m)), function(i) vec_web_parse(file.path(sn, m$fp[i]), m$district[i])))
    sp <- fp$party == "__SPLIT__"                     # a hyphenated surname the page split: party from the candidate list
    if (any(sp)) { hit <- match(paste(nk(fp$district[sp]), nk(fp$candidate[sp])), paste(nk(cl$district), nk(cl$name))); pm <- cl$registered_name[hit]; pm[is.na(pm)] <- ""; fp[sp, party := pm] }
    L <- as.data.table(vec_web_booth_table(fp, NULL, places = places)$live); L[is.na(votes), votes := 0L]; L[, kls := classify_party(party)]
    S <- L[, .(votes = sum(votes)), by = .(district, kls)]; S[, stamp := st]; fwrite(S, paste0(f, ".tmp")); file.rename(paste0(f, ".tmp"), f); sum(S$votes) },
    error = function(e) { cat("RT1!", st, "failed:", conditionMessage(e), "\n"); NA })
  done <- done + 1L
  if (done %% 10L == 0L || done == 1L) cat(sprintf("RT2 %s: %s votes | %d parsed this run, %.1f s each\n", st, format(r, big.mark = ","), done, (proc.time()[["elapsed"]] - t0) / done))
}
cat("RT3 finished: files", length(list.files(out, pattern = "[.]csv$")), "of", length(snaps), "snapshots\n")
