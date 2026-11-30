# Votes by type per district, 2026 (newest fetch) and 2022 (final, VEC by-voting-centre pages), first preferences and,
# for 2022, two-candidate counts by type. For What Swung's "how each kind of vote went" and Draw the Vote (Pete, 30 Nov 2026).
#   Rscript C:/night28/swung/vote_types.R  ->  C:/night28/swung/vote-types-vic2026.csv
options(auspol.root = normalizePath(".")); suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
one <- function(dir, year) {
  w <- night_web_read(dir); conv <- vec_web_booth_table(w$fp, w$tcp, places = fread("external/reference/vec/2026/voting-locations/places-2026.csv"))
  L <- as.data.table(conv$live); L[is.na(votes), votes := 0L]; L[, kls := classify_party(party)]
  fp <- L[, list(votes = sum(votes)), by = list(district, type = booth_type, kls)][, year := year]
  tc <- if (!is.null(conv$tcp) && nrow(conv$tcp)) { T <- as.data.table(conv$tcp); cat("VT2", year, "tcp columns:", paste(names(T), collapse = ", "), "\n"); T } else NULL
  cat(sprintf("VT1 %s %s | districts %d | formal %s | by type: %s\n", year, basename(dir), uniqueN(fp$district), format(sum(fp$votes), big.mark = ","),
              paste(fp[, list(v = sum(votes)), by = type][, sprintf("%s %s", type, format(v, big.mark = ","))], collapse = "; ")))
  list(fp = fp, tcp = tc)
}
a <- one(night_web_latest("C:/night28/web"), 2026); b <- one("C:/night28/swung/vec2022-pages", 2022)
fp <- rbind(a$fp, b$fp); fp[, share := 100 * votes / sum(votes), by = list(district, type, year)]
fwrite(fp, "C:/night28/swung/vote-types-vic2026.csv")
if (!is.null(b$tcp)) fwrite(b$tcp, "C:/night28/swung/vote-types-tcp-vic2022.csv")
s <- dcast(fp[, list(votes = sum(votes)), by = list(year, type, kls)], type + kls ~ year, value.var = "votes", fill = 0)
s[, `:=`(sh26 = round(100 * `2026` / sum(`2026`), 1), sh22 = round(100 * `2022` / sum(`2022`), 1)), by = type]; s[, swing := sh26 - sh22]
print(s[kls %in% c("ALP", "LNP", "GRN", "ONP")][order(type, kls)])
