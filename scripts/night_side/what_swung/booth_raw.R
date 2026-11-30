# Raw votes per candidate per booth from the newest VEC fetch, for checking odd facts on real counts (not rounded shares).
#   Rscript scripts/night_side/what_swung/booth_raw.R   -> C:/night28/swung/booth-raw-vic2026.csv
options(auspol.root = normalizePath(".")); suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
snap <- night_web_latest("C:/night28/web"); w <- night_web_read(snap)
conv <- vec_web_booth_table(w$fp, w$tcp, places = fread("external/reference/vec/2026/voting-locations/places-2026.csv"))
L <- as.data.table(conv$live); L[is.na(votes), votes := 0L]; L[, kls := classify_party(party)]
cat("BR1 snapshot", basename(snap), "| rows", nrow(L), "| columns:", paste(names(L), collapse = ", "), "\n")
cat("BR1 districts", uniqueN(L$district), "| votes", format(sum(L$votes), big.mark = ","), "\n")
L[, snapshot := basename(snap)]
fwrite(L, "C:/night28/swung/booth-raw-vic2026.csv")
